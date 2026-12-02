with

per_night as (
    select
        hotel,
        stay_date,
        sum(pickup_1d) as total_daily_pickup,
        max(case when days_before_arrival = 0 then rooms_otb end)
          - max(case when days_before_arrival = {{ var('otb_horizon_days') }} then rooms_otb end) as total_change
    from {{ ref('rpt_pickup') }}
    group by hotel, stay_date
)

select *
from per_night
where total_daily_pickup != total_change