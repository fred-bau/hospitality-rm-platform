{{ config(materialized='table') }}

with

errors as (
    select
        hotel,
        days_before_arrival,
        stay_date,
        -- error of the capped forecast (sellable rooms)
        actual_rooms - forecast_rooms                         as error_rooms,
        -- error of the uncapped forecast (demand), for the sell-out probability
        actual_rooms - (rooms_otb + avg_remaining_pickup)     as error_unconstrained_rooms
    from {{ ref('rpt_pickup_forecast') }}
    where stay_date < date '{{ var("recommendation_test_start") }}'
)

select
    concat(hotel, '-', cast(days_before_arrival as string)) as profile_id,
    hotel,
    days_before_arrival,
    count(*)                                         as nights,
    avg(error_rooms)                                 as bias_rooms,
    stddev_samp(error_rooms)                         as sigma_rooms,
    approx_quantiles(error_rooms, 10)[offset(1)]     as p10_error_rooms,
    approx_quantiles(error_rooms, 10)[offset(5)]     as p50_error_rooms,
    approx_quantiles(error_rooms, 10)[offset(9)]     as p90_error_rooms,
    avg(error_unconstrained_rooms)                   as bias_unconstrained_rooms,
    stddev_samp(error_unconstrained_rooms)           as sigma_unconstrained_rooms,
    max(stay_date)                                   as last_stay_date_used
from errors
group by hotel, days_before_arrival