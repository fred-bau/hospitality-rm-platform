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
)

select
    ty.otb_id,
    ty.hotel,
    ty.stay_date,
    ty.as_of_date,
    ty.days_before_arrival,

    -- this year
    ty.rooms_otb,
    ty.revenue_otb,

    -- same time last year: same weekday night, same days before arrival
    date_sub(ty.stay_date, interval 364 day)                 as stly_stay_date,
    ly.rooms_otb                                             as rooms_otb_stly,
    ly.revenue_otb                                           as revenue_otb_stly,
    f.rooms_final                                            as rooms_final_stly,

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