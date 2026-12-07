-- Page 1: performance overview. Complete nights only; last year's figures only where reliable.
-- Additive columns only (rooms, revenue): ratios are calculated in Data Studio as sums first, then divide.
-- *_cmp = this year's figures on the same nights that have a reliable last year (fair year-on-year comparison).
-- Columns (22): hotel_day_id, hotel, hotel_name, stay_date, year, month, month_name, weekday_name,
--   is_weekend_night, season, is_public_holiday, holiday_name, rooms_available, rooms_sold, room_revenue,
--   is_stly_reliable, rooms_available_stly, rooms_sold_stly, room_revenue_stly, rooms_sold_cmp, room_revenue_cmp

select
    hotel_day_id,
    hotel,
    hotel_name,
    stay_date,
    year,
    month,
    month_name,
    weekday_name,
    is_weekend_night,
    season,
    is_public_holiday,
    holiday_name,

    rooms_available,
    rooms_sold,
    room_revenue,

    is_stly_reliable,
    if(is_stly_reliable, rooms_available, null)     as rooms_available_stly,
    if(is_stly_reliable, rooms_sold_stly, null)     as rooms_sold_stly,
    if(is_stly_reliable, room_revenue_stly, null)   as room_revenue_stly,
    if(is_stly_reliable, rooms_sold, null)          as rooms_sold_cmp,
    if(is_stly_reliable, room_revenue, null)        as room_revenue_cmp
from {{ ref('rpt_daily_performance') }}
where is_complete_night