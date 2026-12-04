{{ config(
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'as_of_date']
) }}

with

otb as (
    select * from {{ ref('fct_otb_daily') }}
),

final_ly as (
    select
        hotel,
        stay_date,
        rooms_otb as rooms_final
    from otb
    where days_before_arrival = 0
),

dates as (
    select date_day, is_complete_night from {{ ref('dim_date') }}
),

quality_flags as (
    select hotel, month_start from {{ ref('data_quality_periods') }}
)

select
    ty.otb_id,
    ty.hotel,
    ty.stay_date,
    ty.as_of_date,
    ty.days_before_arrival,
    ty_dt.is_complete_night,

    -- this year
    ty.rooms_otb,
    ty.revenue_otb,

    -- same time last year: same weekday night, same days before arrival
    date_sub(ty.stay_date, interval 364 day)                 as stly_stay_date,
    ly.rooms_otb                                             as rooms_otb_stly,
    ly.revenue_otb                                           as revenue_otb_stly,
    f.rooms_final                                            as rooms_final_stly,
    coalesce(ly_dt.is_complete_night, false)
        and q.hotel is null                                  as is_stly_reliable,

    -- pace
    ty.rooms_otb - ly.rooms_otb                              as pace_rooms,
    safe_divide(ty.rooms_otb - ly.rooms_otb, ly.rooms_otb)   as pace_pct,
    ty.revenue_otb - ly.revenue_otb                          as pace_revenue

from otb as ty
left join otb as ly
    on ly.hotel = ty.hotel
   and ly.stay_date = date_sub(ty.stay_date, interval 364 day)
   and ly.days_before_arrival = ty.days_before_arrival
left join final_ly as f
    on f.hotel = ty.hotel
   and f.stay_date = date_sub(ty.stay_date, interval 364 day)
left join dates as ty_dt
    on ty_dt.date_day = ty.stay_date
left join dates as ly_dt
    on ly_dt.date_day = date_sub(ty.stay_date, interval 364 day)
left join quality_flags as q
    on q.hotel = ty.hotel
   and q.month_start = date_trunc(date_sub(ty.stay_date, interval 364 day), month)