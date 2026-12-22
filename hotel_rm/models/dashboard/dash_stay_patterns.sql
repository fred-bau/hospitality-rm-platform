-- Page 7: stay patterns. Two row types so one data source serves the whole page:
--   row_type = 'night': one row per hotel and complete night (capacity, rooms sold, revenue),
--     from rpt_daily_performance, so figures match the performance page
--   row_type = 'mix': room nights of stays by night, segment, customer type, room types and
--     length-of-stay band, with arrival-based measures (length of stay, room moves)
-- Upgrades: room types are ranked by their average nightly rate per hotel (proxy, the dataset
-- does not say which room type is better). Stays only; rate outliers left out of revenue.

with daily as (

    select
        hotel,
        stay_date,
        weekday_name,
        is_weekend_night,
        season,
        mod(extract(dayofweek from stay_date) + 5, 7) + 1 as weekday_number,  -- Monday = 1
        rooms_available,
        rooms_sold,
        room_revenue
    from {{ ref('rpt_daily_performance') }}
    where is_complete_night

),

nights as (

    select
        r.hotel,
        r.stay_date,
        r.arrival_date,
        r.market_segment,
        r.customer_type,
        r.reserved_room_type,
        r.assigned_room_type,
        coalesce(r.is_rate_outlier, false) as is_rate_outlier,
        r.night_rate,
        b.total_nights,
        b.length_of_stay_band
    from {{ ref('int_room_nights') }} as r
    inner join {{ ref('fct_bookings') }} as b
        on b.booking_id = r.booking_id
    inner join daily as d
        on d.hotel = r.hotel
       and d.stay_date = r.stay_date
    where r.reservation_status = 'Check-Out'

),

room_type_rank as (

    select
        hotel,
        reserved_room_type as room_type,
        rank() over (partition by hotel order by avg(night_rate)) as room_type_rank
    from nights
    where not is_rate_outlier
    group by hotel, reserved_room_type

),

ranked as (

    select
        n.*,
        rr.room_type_rank as reserved_rank,
        ra.room_type_rank as assigned_rank
    from nights as n
    left join room_type_rank as rr
        on rr.hotel = n.hotel
       and rr.room_type = n.reserved_room_type
    left join room_type_rank as ra
        on ra.hotel = n.hotel
       and ra.room_type = n.assigned_room_type

),

mix_rows as (

    select
        'mix' as row_type,
        r.hotel,
        r.stay_date,
        d.weekday_number,
        d.weekday_name,
        d.is_weekend_night,
        d.season,
        r.market_segment,
        r.customer_type,
        r.reserved_room_type,
        r.assigned_room_type,
        r.length_of_stay_band,
        cast(null as int64) as rooms_available,
        count(*) as room_nights,
        cast(sum(if(not r.is_rate_outlier, r.night_rate, 0)) as float64) as room_revenue,
        cast(null as int64) as weekday_room_nights,
        cast(null as int64) as weekend_room_nights,
        cast(null as int64) as weekday_rooms_available,
        cast(null as int64) as weekend_rooms_available,
        cast(null as float64) as weekday_room_revenue,
        cast(null as float64) as weekend_room_revenue,
        countif(r.stay_date = r.arrival_date) as arrivals,
        sum(if(r.stay_date = r.arrival_date, r.total_nights, 0)) as arrival_stay_nights,
        countif(r.stay_date = r.arrival_date
                and r.reserved_room_type != r.assigned_room_type) as arrivals_moved,
        countif(r.stay_date = r.arrival_date
                and r.assigned_rank > r.reserved_rank) as arrivals_upgraded,
        countif(r.stay_date = r.arrival_date
                and r.assigned_rank < r.reserved_rank) as arrivals_downgraded,
        cast(null as int64) as estimated_rooms

    from ranked as r
    inner join daily as d
        on d.hotel = r.hotel
       and d.stay_date = r.stay_date
    group by
        r.hotel, r.stay_date, d.weekday_number, d.weekday_name, d.is_weekend_night, d.season,
        r.market_segment, r.customer_type, r.reserved_room_type, r.assigned_room_type,
        r.length_of_stay_band

),

type_nightly as (

    select hotel, stay_date, assigned_room_type, count(*) as rooms
    from nights
    group by hotel, stay_date, assigned_room_type

),

type_inventory as (

    -- estimated rooms per type: the most rooms of that type occupied on any night (decision 055)
    select hotel, assigned_room_type, max(rooms) as estimated_rooms
    from type_nightly
    group by hotel, assigned_room_type

),

season_nights as (

    select hotel, season, count(*) as nights
    from daily
    group by hotel, season

),

type_season as (

    select
        n.hotel,
        d.season,
        n.assigned_room_type,
        count(*) as room_nights,
        cast(sum(if(not n.is_rate_outlier, n.night_rate, 0)) as float64) as room_revenue
    from nights as n
    inner join daily as d
        on d.hotel = n.hotel
       and d.stay_date = n.stay_date
    group by n.hotel, d.season, n.assigned_room_type

),

room_type_rows as (

    select
        'room_type' as row_type,
        t.hotel,
        cast(null as date) as stay_date,
        cast(null as int64) as weekday_number,
        cast(null as string) as weekday_name,
        cast(null as bool) as is_weekend_night,
        t.season,
        cast(null as string) as market_segment,
        cast(null as string) as customer_type,
        cast(null as string) as reserved_room_type,
        t.assigned_room_type,
        cast(null as string) as length_of_stay_band,
        i.estimated_rooms * s.nights as rooms_available,
        t.room_nights,
        t.room_revenue,
        cast(null as int64) as weekday_room_nights,
        cast(null as int64) as weekend_room_nights,
        cast(null as int64) as weekday_rooms_available,
        cast(null as int64) as weekend_rooms_available,
        cast(null as float64) as weekday_room_revenue,
        cast(null as float64) as weekend_room_revenue,
        cast(null as int64) as arrivals,
        cast(null as int64) as arrival_stay_nights,
        cast(null as int64) as arrivals_moved,
        cast(null as int64) as arrivals_upgraded,
        cast(null as int64) as arrivals_downgraded,
        i.estimated_rooms
    from type_season as t
    inner join type_inventory as i
        on i.hotel = t.hotel
       and i.assigned_room_type = t.assigned_room_type
    inner join season_nights as s
        on s.hotel = t.hotel
       and s.season = t.season

),

night_rows as (

    select
        'night' as row_type,
        hotel,
        stay_date,
        weekday_number,
        weekday_name,
        is_weekend_night,
        season,
        cast(null as string) as market_segment,
        cast(null as string) as customer_type,
        cast(null as string) as reserved_room_type,
        cast(null as string) as assigned_room_type,
        cast(null as string) as length_of_stay_band,
        rooms_available,
        rooms_sold as room_nights,
        cast(room_revenue as float64) as room_revenue,
        if(not is_weekend_night, rooms_sold, 0) as weekday_room_nights,
        if(is_weekend_night, rooms_sold, 0) as weekend_room_nights,
        if(not is_weekend_night, rooms_available, 0) as weekday_rooms_available,
        if(is_weekend_night, rooms_available, 0) as weekend_rooms_available,
        cast(if(not is_weekend_night, room_revenue, 0) as float64) as weekday_room_revenue,
        cast(if(is_weekend_night, room_revenue, 0) as float64) as weekend_room_revenue,
        cast(null as int64) as arrivals,
        cast(null as int64) as arrival_stay_nights,
        cast(null as int64) as arrivals_moved,
        cast(null as int64) as arrivals_upgraded,
        cast(null as int64) as arrivals_downgraded,
        cast(null as int64) as estimated_rooms
    from daily

)

select
    concat(
        row_type, '|', hotel, '|',
        coalesce(cast(stay_date as string), season), '|',
        coalesce(market_segment, '-'), '|', coalesce(customer_type, '-'), '|',
        coalesce(reserved_room_type, '-'), '|', coalesce(assigned_room_type, '-'), '|',
        coalesce(length_of_stay_band, '-')
    ) as stay_pattern_row_id,
    concat(cast(weekday_number as string), ') ', weekday_name) as weekday_label,
    *
from (
    select * from night_rows
    union all
    select * from mix_rows
    union all
    select * from room_type_rows
)