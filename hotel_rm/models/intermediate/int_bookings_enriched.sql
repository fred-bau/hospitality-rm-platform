with

bookings as (
    select * from {{ ref('stg_bookings') }}
),

enriched as (
    select
        *,
        stays_weekend_nights + stays_week_nights                              as total_nights,
        date_sub(arrival_date, interval lead_time_days day)                   as booking_date,
        date_add(arrival_date, interval stays_weekend_nights + stays_week_nights day) as departure_date,
        case
            when reservation_status = 'Canceled' then reservation_status_date
        end                                                                   as cancellation_date,
        coalesce(adults, 0) + coalesce(children, 0) + coalesce(babies, 0)     as total_guests
    from bookings
),

flagged as (
    select
        *,
        reservation_status = 'Canceled'
            and deposit_type = 'Non Refund'
            and market_segment in ('Groups', 'Offline TA/TO')                 as is_block_release,
        reservation_status = 'Canceled'
            and deposit_type = 'No Deposit'
            and cancellation_date = arrival_date                              as is_released_hold
    from enriched
)

select * from flagged