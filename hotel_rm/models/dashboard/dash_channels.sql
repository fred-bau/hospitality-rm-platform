-- Page 4: channels and net revenue, by stay month (the night the revenue is earned).
-- Built on rpt_netrevpar_by_channel; commission rates are the ASSUMED rates in the
-- channel_commissions seed. Every segment gets a row for every month (zeros where it
-- sold nothing), each carrying the full monthly capacity, so Data Studio can compute
-- RevPAR as revenue / (capacity / number of segments) at any level.

with report as (

    select * from {{ ref('rpt_netrevpar_by_channel') }}

),

complete_months as (

    select distinct date_trunc(date_day, month) as stay_month
    from {{ ref('dim_date') }}
    where is_complete_night

),

capacity as (

    select
        hotel,
        date_trunc(stay_date, month) as stay_month,
        sum(rooms_available) as rooms_available
    from {{ ref('fct_room_nights') }}
    group by hotel, stay_month

),

segments as (

    select distinct hotel, market_segment from report

),

grid as (

    select
        cap.hotel,
        cap.stay_month,
        seg.market_segment,
        cap.rooms_available
    from capacity as cap
    inner join complete_months as m
        on m.stay_month = cap.stay_month
    inner join segments as seg
        on seg.hotel = cap.hotel

)

select
    concat(g.hotel, '|', format_date('%Y-%m', g.stay_month), '|', g.market_segment) as channel_row_id,
    g.hotel,
    g.stay_month,
    g.market_segment,
    g.rooms_available,
    coalesce(c.commission_rate, 0) as commission_rate,
    coalesce(r.rooms_sold, 0) as rooms_sold,
    coalesce(r.room_revenue, 0) as room_revenue,
    coalesce(r.commission, 0) as commission,
    coalesce(r.net_room_revenue, 0) as net_room_revenue
from grid as g
left join report as r
    on r.hotel = g.hotel
   and r.stay_month = g.stay_month
   and r.market_segment = g.market_segment
left join {{ ref('channel_commissions') }} as c
    on c.market_segment = g.market_segment