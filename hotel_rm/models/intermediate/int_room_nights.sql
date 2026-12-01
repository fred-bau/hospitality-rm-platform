{{ config(materialized = 'table') }}

with

bookings as (
    select * from {{ ref('int_bookings_enriched') }}
    where total_nights > 0
),

nights as (
    select
        b.booking_id,
        b.hotel,
        stay_date,
        b.arrival_date,
        b.departure_date,
        b.booking_date,
        b.cancellation_date,
        b.reservation_status,
        b.is_canceled,
        b.is_block_release,
        b.is_released_hold,
        b.is_rate_outlier,
        b.market_segment,
        b.distribution_channel,
        b.deposit_type,
        b.customer_type,
        b.reserved_room_type,
        b.assigned_room_type,
        b.avg_nightly_rate                                   as night_rate
    from bookings as b,
        unnest(generate_date_array(b.arrival_date, date_sub(b.departure_date, interval 1 day))) as stay_date
)

select
    concat(booking_id, '-', format_date('%Y%m%d', stay_date)) as room_night_id,
    *
from nights