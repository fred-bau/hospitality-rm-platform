{{ config(
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'days_before_arrival']
) }}

with

room_nights as (
    select
        hotel,
        stay_date,
        booking_date,
        cancellation_date,
        is_rate_outlier,
        night_rate
    from {{ ref('int_room_nights') }}
),

on_books as (
    select
        rn.hotel,
        rn.stay_date,
        as_of_date,
        rn.is_rate_outlier,
        rn.night_rate
    from room_nights as rn,
        unnest(generate_date_array(
            greatest(rn.booking_date, date_sub(rn.stay_date, interval {{ var('otb_horizon_days') }} day)),
            least(rn.stay_date, coalesce(date_sub(rn.cancellation_date, interval 1 day), rn.stay_date))
        )) as as_of_date
),

daily_otb as (
    select
        hotel,
        stay_date,
        as_of_date,
        count(*)                                                 as rooms_otb,
        sum(case when not is_rate_outlier then night_rate end)   as revenue_otb
    from on_books
    group by hotel, stay_date, as_of_date
),

stay_range as (
    select min(stay_date) as first_date, max(stay_date) as last_date
    from room_nights
),

grid as (
    select
        h.hotel,
        d.date_day                                               as stay_date,
        days_before                                              as days_before_arrival,
        date_sub(d.date_day, interval days_before day)           as as_of_date
    from {{ ref('dim_hotel') }} as h
    cross join {{ ref('dim_date') }} as d
    cross join stay_range as r
    cross join unnest(generate_array(0, {{ var('otb_horizon_days') }})) as days_before
    where d.date_day between r.first_date and r.last_date
)

select
    concat(g.hotel, '-', cast(g.stay_date as string), '-', cast(g.as_of_date as string)) as otb_id,
    g.hotel,
    g.stay_date,
    g.as_of_date,
    g.days_before_arrival,
    coalesce(o.rooms_otb, 0)                                     as rooms_otb,
    coalesce(o.revenue_otb, 0)                                   as revenue_otb
from grid as g
left join daily_otb as o
    on g.hotel = o.hotel
   and g.stay_date = o.stay_date
   and g.as_of_date = o.as_of_date