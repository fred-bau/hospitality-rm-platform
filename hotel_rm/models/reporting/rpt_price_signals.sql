{{ config(
    materialized = 'table',
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'days_before_arrival']
) }}

with

-- Test decisions only: made on or after recommendation_test_start (decision 028)
forecasts as (
    select
        hotel,
        stay_date,
        days_before_arrival,
        date_sub(stay_date, interval days_before_arrival day) as as_of_date,
        rooms_otb,
        avg_remaining_pickup,
        forecast_rooms
    from {{ ref('rpt_pickup_forecast') }}
    where date_sub(stay_date, interval days_before_arrival day)
          >= date '{{ var("recommendation_test_start") }}'
),

hotels as (
    select
        hotel,
        assumed_rooms,
        assumed_rooms * {{ var('compression_occupancy') }} as compression_rooms
    from {{ ref('dim_hotel') }}
),

calibration as (
    select hotel, days_before_arrival, bias_rooms, sigma_rooms
    from {{ ref('rpt_forecast_calibration') }}
),

-- Every single calibration error (Jul-Dec 2016), for the measured probability
calibration_errors as (
    select
        hotel,
        days_before_arrival,
        actual_rooms - forecast_rooms as error_rooms
    from {{ ref('rpt_pickup_forecast') }}
    where stay_date < date '{{ var("recommendation_test_start") }}'
),

-- More than 30 days out: share of calibration errors that would have pushed
-- this forecast to compression (no bell-curve assumption, decision 029)
measured_probability as (
    select
        f.hotel,
        f.stay_date,
        f.days_before_arrival,
        avg(if(f.forecast_rooms + e.error_rooms >= h.compression_rooms, 1, 0)) as p_compression_measured
    from forecasts as f
    inner join hotels as h
        on f.hotel = h.hotel
    inner join calibration_errors as e
        on e.hotel = f.hotel
       and e.days_before_arrival = f.days_before_arrival
    where f.days_before_arrival > 30
    group by f.hotel, f.stay_date, f.days_before_arrival
),

-- Normal monthly occupancy, from complete, reliable nights before the test period
norms as (
    select
        r.hotel,
        extract(month from r.stay_date) as month,
        avg(r.occupancy)                as norm_occupancy
    from {{ ref('fct_room_nights') }} as r
    inner join {{ ref('dim_date') }} as d
        on r.stay_date = d.date_day
    left join {{ ref('data_quality_periods') }} as q
        on q.hotel = r.hotel
       and q.month_start = date_trunc(r.stay_date, month)
    where r.stay_date < date '{{ var("recommendation_test_start") }}'
      and d.is_complete_night
      and q.hotel is null
    group by r.hotel, month
),

combined as (
    select
        f.*,
        h.assumed_rooms,
        h.compression_rooms,
        c.bias_rooms,
        c.sigma_rooms,
        least(h.assumed_rooms, f.forecast_rooms + c.bias_rooms) as corrected_forecast_rooms,
        m.p_compression_measured,
        p.pickup_7d,
        prev.avg_remaining_pickup - f.avg_remaining_pickup     as expected_pickup_7d,
        n.norm_occupancy
    from forecasts as f
    inner join hotels as h
        on f.hotel = h.hotel
    inner join calibration as c
        on c.hotel = f.hotel
       and c.days_before_arrival = f.days_before_arrival
    left join measured_probability as m
        on m.hotel = f.hotel
       and m.stay_date = f.stay_date
       and m.days_before_arrival = f.days_before_arrival
    left join {{ ref('rpt_pickup') }} as p
        on p.hotel = f.hotel
       and p.stay_date = f.stay_date
       and p.as_of_date = f.as_of_date
    left join {{ ref('rpt_pickup_forecast') }} as prev
        on prev.hotel = f.hotel
       and prev.stay_date = f.stay_date
       and prev.days_before_arrival = f.days_before_arrival + 7
    left join norms as n
        on n.hotel = f.hotel
       and n.month = extract(month from f.stay_date)
),

signals as (
    select
        *,
        safe_divide(corrected_forecast_rooms, assumed_rooms) as corrected_occupancy,

        -- Probability that the night ends at compression_occupancy or above
        case
            when days_before_arrival > 30 then p_compression_measured
            when sigma_rooms > 0 then
                -- 1 - NORMDIST(compression_rooms, corrected_forecast, sigma), logistic approximation
                1 / (1 + exp(1.702 * (compression_rooms - corrected_forecast_rooms) / sigma_rooms))
            else if(corrected_forecast_rooms >= compression_rooms, 1, 0)
        end as p_compression,
        if(days_before_arrival > 30, 'measured', 'normal') as p_method,

        -- Selling faster or slower than this weekday and distance normally do
        case
            when pickup_7d is null or expected_pickup_7d is null then 'normal'
            when pickup_7d - expected_pickup_7d
                 >= greatest({{ var('momentum_min_rooms') }}, {{ var('momentum_min_share') }} * abs(expected_pickup_7d))
                then 'faster'
            when expected_pickup_7d - pickup_7d
                 >= greatest({{ var('momentum_min_rooms') }}, {{ var('momentum_min_share') }} * abs(expected_pickup_7d))
                then 'slower'
            else 'normal'
        end as momentum
    from combined
)

select
    concat(hotel, '-', cast(stay_date as string), '-', cast(days_before_arrival as string)) as signal_id,
    hotel,
    stay_date,
    as_of_date,
    days_before_arrival,
    rooms_otb,
    forecast_rooms,
    bias_rooms,
    corrected_forecast_rooms,
    corrected_occupancy,
    sigma_rooms,
    assumed_rooms,
    compression_rooms,
    p_compression,
    p_method,
    pickup_7d,
    expected_pickup_7d,
    momentum,
    norm_occupancy,

    -- Demand band (decision 031): compression by probability for both hotels;
    -- resort judged against its monthly norm, city (and resort without a norm) on fixed thresholds
    case
        when p_compression >= {{ var('compression_probability') }} then 'compression'
        when hotel = 'resort' and norm_occupancy is not null then
            case
                when corrected_occupancy >= norm_occupancy + {{ var('resort_band_width') }} then 'strong'
                when corrected_occupancy <= norm_occupancy - {{ var('resort_band_width') }} then 'soft'
                else 'normal'
            end
        when corrected_occupancy >= {{ var('fixed_strong_occupancy') }} then 'strong'
        when corrected_occupancy <  {{ var('fixed_soft_occupancy') }}   then 'soft'
        else 'normal'
    end as demand_band,
    if(hotel = 'resort' and norm_occupancy is not null, 'seasonal', 'fixed') as band_method
from signals