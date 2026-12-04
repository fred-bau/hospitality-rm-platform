with

daily as (
    select * from {{ ref('fct_room_nights') }}
),

dates as (
    select * from {{ ref('dim_date') }}
),

hotels as (
    select hotel, hotel_name from {{ ref('dim_hotel') }}
),

quality_flags as (
    select hotel, month_start from {{ ref('data_quality_periods') }}
)

select
    d.hotel_day_id,
    d.hotel,
    h.hotel_name,
    d.stay_date,

    -- calendar context
    dt.year,
    dt.month,
    dt.month_name,
    dt.weekday_name,
    dt.is_weekend_night,
    dt.season,
    dt.is_public_holiday,
    dt.holiday_name,
    dt.is_complete_night,

    -- this year
    d.rooms_available,
    d.rooms_sold,
    d.room_revenue,
    d.occupancy,
    d.adr,
    d.revpar,

    -- same time last year (same weekday, 364 days earlier)
    dt.stly_date,
    ly.rooms_sold                                         as rooms_sold_stly,
    ly.room_revenue                                       as room_revenue_stly,
    ly.occupancy                                          as occupancy_stly,
    ly.adr                                                as adr_stly,
    ly.revpar                                             as revpar_stly,
    coalesce(ly_dt.is_complete_night, false)
        and q.hotel is null                               as is_stly_reliable,

    -- change vs. last year
    d.occupancy - ly.occupancy                            as occupancy_change_pts,
    safe_divide(d.adr - ly.adr, ly.adr)                   as adr_change_pct,
    safe_divide(d.revpar - ly.revpar, ly.revpar)          as revpar_change_pct

from daily as d
inner join dates as dt
    on d.stay_date = dt.date_day
inner join hotels as h
    on d.hotel = h.hotel
left join daily as ly
    on ly.hotel = d.hotel
   and ly.stay_date = dt.stly_date
left join dates as ly_dt
    on ly_dt.date_day = dt.stly_date
left join quality_flags as q
    on q.hotel = d.hotel
   and q.month_start = date_trunc(dt.stly_date, month)