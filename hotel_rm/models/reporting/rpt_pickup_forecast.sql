with

otb as (
    select
        o.hotel,
        o.stay_date,
        o.days_before_arrival,
        o.rooms_otb,
        extract(dayofweek from o.stay_date) as weekday_num
    from {{ ref('fct_otb_daily') }} as o
    inner join {{ ref('dim_date') }} as dt
        on o.stay_date = dt.date_day
    where o.days_before_arrival <= 90
      and dt.is_complete_night
),

final as (
    select hotel, stay_date, rooms_otb as final_rooms
    from {{ ref('fct_otb_daily') }}
    where days_before_arrival = 0
),

with_final as (
    select
        o.*,
        f.final_rooms,
        f.final_rooms - o.rooms_otb as remaining_pickup
    from otb as o
    inner join final as f
        on o.hotel = f.hotel
       and o.stay_date = f.stay_date
),

training as (
    select
        hotel,
        weekday_num,
        days_before_arrival,
        avg(remaining_pickup) as avg_remaining_pickup
    from with_final
    where stay_date < date '{{ var("forecast_test_start") }}'
    group by hotel, weekday_num, days_before_arrival
),

forecasts as (
    select
        w.hotel,
        w.stay_date,
        w.days_before_arrival,
        w.rooms_otb,
        t.avg_remaining_pickup,
        least(h.assumed_rooms, w.rooms_otb + cast(round(t.avg_remaining_pickup) as int64)) as forecast_rooms,
        ly.final_rooms as stly_final_rooms,
        w.final_rooms as actual_rooms
    from with_final as w
    inner join training as t
        on w.hotel = t.hotel
       and w.weekday_num = t.weekday_num
       and w.days_before_arrival = t.days_before_arrival
    inner join {{ ref('dim_hotel') }} as h
        on w.hotel = h.hotel
    left join final as ly
        on ly.hotel = w.hotel
       and ly.stay_date = date_sub(w.stay_date, interval 364 day)
    where w.stay_date >= date '{{ var("forecast_test_start") }}'
)

select
    concat(hotel, '-', cast(stay_date as string), '-', cast(days_before_arrival as string)) as forecast_id,
    *,
    actual_rooms - forecast_rooms as forecast_error,
    safe_divide(abs(forecast_rooms - actual_rooms), actual_rooms) as abs_pct_error,
    safe_divide(abs(stly_final_rooms - actual_rooms), actual_rooms) as abs_pct_error_stly
from forecasts