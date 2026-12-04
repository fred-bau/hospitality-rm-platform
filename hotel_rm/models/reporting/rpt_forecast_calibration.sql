{{ config(materialized='table') }}

with

errors as (
    select
        hotel,
        days_before_arrival,
        stay_date,
        actual_rooms - forecast_rooms as error_rooms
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
    max(stay_date)                                   as last_stay_date_used
from errors
group by hotel, days_before_arrival