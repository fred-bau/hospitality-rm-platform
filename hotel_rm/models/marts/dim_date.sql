with

bounds as (
    select
        min(booking_date)   as first_date,
        max(departure_date) as last_date,
        min(arrival_date)   as first_arrival_date,
        max(arrival_date)   as last_arrival_date
    from {{ ref('int_bookings_enriched') }}
),

dates as (
    select date_day
    from bounds,
        unnest(generate_date_array(first_date, last_date)) as date_day
),

holidays as (
    select holiday_date, holiday_name
    from {{ ref('public_holidays') }}
    where country = 'PT'
)

select
    d.date_day,
    extract(year from d.date_day)                          as year,
    extract(month from d.date_day)                         as month,
    format_date('%B', d.date_day)                          as month_name,
    extract(isoweek from d.date_day)                       as iso_week,
    format_date('%A', d.date_day)                          as weekday_name,
    extract(dayofweek from d.date_day) in (1, 7)           as is_weekend_night,
    case
        when extract(month from d.date_day) in (12, 1, 2) then 'winter'
        when extract(month from d.date_day) in (3, 4, 5)  then 'spring'
        when extract(month from d.date_day) in (6, 7, 8)  then 'summer'
        else 'autumn'
    end                                                    as season,
    date_sub(d.date_day, interval 364 day)                 as stly_date,
    h.holiday_name is not null                             as is_public_holiday,
    h.holiday_name,
    d.date_day between b.first_arrival_date
                   and b.last_arrival_date                 as is_complete_night
from dates as d
cross join bounds as b
left join holidays as h
    on d.date_day = h.holiday_date