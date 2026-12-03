with

nights as (
    select
        hotel,
        date_trunc(stay_date, month) as stay_month,
        market_segment,
        night_rate,
        is_rate_outlier
    from {{ ref('int_room_nights') }}
    where reservation_status = 'Check-Out'
),

by_segment as (
    select
        hotel,
        stay_month,
        market_segment,
        count(*)                                                 as rooms_sold,
        sum(case when not is_rate_outlier then night_rate end)   as room_revenue
    from nights
    group by hotel, stay_month, market_segment
),

capacity as (
    select
        hotel,
        date_trunc(stay_date, month)                             as stay_month,
        sum(rooms_available)                                     as rooms_available
    from {{ ref('fct_room_nights') }}
    group by hotel, stay_month
),

commissions as (
    select market_segment, commission_rate
    from {{ ref('channel_commissions') }}
)

select
    concat(s.hotel, '|', cast(s.stay_month as string), '|', s.market_segment) as report_row_id,
    s.hotel,
    s.stay_month,
    s.market_segment,
    s.rooms_sold,
    coalesce(s.room_revenue, 0)                                                as room_revenue,
    coalesce(c.commission_rate, 0)                                             as commission_rate,
    coalesce(s.room_revenue, 0) * coalesce(c.commission_rate, 0)               as commission,
    coalesce(s.room_revenue, 0) * (1 - coalesce(c.commission_rate, 0))         as net_room_revenue,
    safe_divide(coalesce(s.room_revenue, 0), cap.rooms_available)              as revpar_contribution,
    safe_divide(coalesce(s.room_revenue, 0) * (1 - coalesce(c.commission_rate, 0)), cap.rooms_available) as net_revpar_contribution
from by_segment as s
inner join capacity as cap
    on s.hotel = cap.hotel
   and s.stay_month = cap.stay_month
left join commissions as c
    on s.market_segment = c.market_segment