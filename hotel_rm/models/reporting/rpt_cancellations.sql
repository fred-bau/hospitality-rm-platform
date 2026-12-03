with

bookings as (
    select
        *,
        date_trunc(arrival_date, month) as arrival_month
    from {{ ref('fct_bookings') }}
)

select
    concat(
        hotel, '|', cast(arrival_month as string), '|',
        market_segment, '|', distribution_channel, '|', deposit_type, '|', lead_time_band
    )                                                                      as report_row_id,
    hotel,
    arrival_month,
    market_segment,
    distribution_channel,
    deposit_type,
    lead_time_band,

    -- what happened to the bookings (these five add up to all bookings)
    count(*)                                                               as bookings,
    countif(reservation_status = 'Check-Out')                              as stays,
    countif(reservation_status = 'No-Show')                                as no_shows,
    countif(is_guest_cancellation)                                         as guest_cancellations,
    countif(is_block_release)                                              as block_releases,
    countif(is_released_hold)                                              as released_holds,

    -- how late guests cancelled
    countif(is_guest_cancellation
            and date_diff(arrival_date, cancellation_date, day) <= 7)      as guest_cancellations_last_7_days,

    -- what was lost through guest cancellations
    sum(case when is_guest_cancellation then total_nights end)             as cancelled_room_nights,
    sum(case when is_guest_cancellation then booked_room_revenue end)      as cancelled_room_revenue

from bookings
group by hotel, arrival_month, market_segment, distribution_channel, deposit_type, lead_time_band