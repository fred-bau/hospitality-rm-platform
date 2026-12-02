{{ config(
    partition_by = {'field': 'arrival_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'distribution_channel']
) }}

with

bookings as (
    select * from {{ ref('int_bookings_enriched') }}
)

select
    booking_id,
    hotel,

    -- dates (keys to dim_date)
    booking_date,
    arrival_date,
    departure_date,
    cancellation_date,

    -- status
    reservation_status,
    is_canceled,
    reservation_status = 'Canceled'
        and not is_block_release
        and not is_released_hold                                as is_guest_cancellation,
    is_block_release,
    is_released_hold,

    -- commercial
    market_segment,
    distribution_channel,
    customer_type,
    deposit_type,
    agent_id,
    company_id,

    -- booking window and stay
    lead_time_days,
    case
        when lead_time_days <= 7   then '1) 0-7 days'
        when lead_time_days <= 30  then '2) 8-30 days'
        when lead_time_days <= 90  then '3) 31-90 days'
        when lead_time_days <= 180 then '4) 91-180 days'
        else '5) 181+ days'
    end                                                         as lead_time_band,
    total_nights,
    case
        when total_nights = 0  then '0) day use'
        when total_nights <= 3 then '1) 1-3 nights'
        when total_nights <= 6 then '2) 4-6 nights'
        when total_nights <= 27 then '3) 7-27 nights'
        else '4) 28+ nights'
    end                                                         as length_of_stay_band,

    -- guests and room
    adults,
    children,
    babies,
    total_guests,
    is_repeated_guest,
    meal,
    reserved_room_type,
    assigned_room_type,
    reserved_room_type != assigned_room_type                    as is_room_changed,
    booking_changes,

    -- money
    avg_nightly_rate,
    is_rate_outlier,
    case
        when not is_rate_outlier then avg_nightly_rate * total_nights
    end                                                         as booked_room_revenue

from bookings