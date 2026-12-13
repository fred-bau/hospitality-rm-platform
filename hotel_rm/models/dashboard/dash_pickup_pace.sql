-- Page 2: pickup and pace. For each "as of" date (1st of each month), the next 90 nights:
-- rooms on the books, pickup in the last 7 days, and the same position last year.
-- Additive columns only; ratios are calculated in Data Studio.
-- *_stly / *_cmp: last year's figures and this year's matched figures, only where last year is reliable.
-- Columns (13): pace_id, hotel, stay_date, as_of_date, as_of_label, days_before_arrival, rooms_available,
--   rooms_otb, pickup_7d, is_stly_reliable, rooms_otb_stly, rooms_otb_cmp, rooms_available_stly

select
    p.otb_id                                                   as pace_id,
    p.hotel,
    p.stay_date,
    p.as_of_date,
    format_date('%Y-%m-%d (%a)', p.as_of_date)                 as as_of_label,
    p.days_before_arrival,
    h.assumed_rooms                                            as rooms_available,

    p.rooms_otb,
    pk.pickup_7d,

    p.is_stly_reliable,
    if(p.is_stly_reliable, p.rooms_otb_stly, null)             as rooms_otb_stly,
    if(p.is_stly_reliable, p.rooms_otb, null)                  as rooms_otb_cmp,
    if(p.is_stly_reliable, h.assumed_rooms, null)              as rooms_available_stly
from {{ ref('rpt_pace_vs_stly') }} as p
inner join {{ ref('rpt_pickup') }} as pk
    on pk.otb_id = p.otb_id
inner join {{ ref('dim_hotel') }} as h
    on h.hotel = p.hotel
inner join {{ ref('dim_date') }} as as_of_day
    on as_of_day.date_day = p.as_of_date
where p.days_before_arrival between 0 and 90
  and extract(dayofweek from p.as_of_date) = 2  -- every Monday (BigQuery: Sunday = 1, Monday = 2)
  and p.is_complete_night                     -- nights with complete data only
  and as_of_day.is_complete_night             -- "as of" dates inside the data window