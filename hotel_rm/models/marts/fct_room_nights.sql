{{ config(
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel']
) }}

with

stayed_nights as (
    select * from {{ ref('int_room_nights') }}
    where reservation_status = 'Check-Out'
),

hotels as (
    select hotel, assumed_rooms from {{ ref('dim_hotel') }}
),

stay_range as (
    select min(stay_date) as first_date, max(stay_date) as last_date
    from stayed_nights
),

calendar as (
    select
        h.hotel,
        h.assumed_rooms,
        d.date_day as stay_date
    from hotels as h
    cross join {{ ref('dim_date') }} as d
    cross join stay_range as r
    where d.date_day between r.first_date and r.last_date
),

daily as (
    select
        hotel,
        stay_date,
        count(*)                                                 as rooms_sold,
        countif(not is_rate_outlier)                             as rooms_sold_with_rate,
        sum(case when not is_rate_outlier then night_rate end)   as room_revenue
    from stayed_nights
    group by hotel, stay_date
)

select
    concat(c.hotel, '-', cast(c.stay_date as string))            as hotel_day_id,
    c.hotel,
    c.stay_date,
    c.assumed_rooms                                              as rooms_available,
    coalesce(d.rooms_sold, 0)                                    as rooms_sold,
    coalesce(d.room_revenue, 0)                                  as room_revenue,
    safe_divide(coalesce(d.rooms_sold, 0), c.assumed_rooms)      as occupancy,
    safe_divide(d.room_revenue, d.rooms_sold_with_rate)          as adr,
    safe_divide(coalesce(d.room_revenue, 0), c.assumed_rooms)    as revpar
from calendar as c
left join daily as d
    on c.hotel = d.hotel
   and c.stay_date = d.stay_date