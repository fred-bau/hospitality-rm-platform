-- Page 3: cancellations. One row per hotel x arrival month x market segment
-- x lead-time band x cancellation-timing band, with counts per outcome.
-- Outcomes are kept apart: guest cancellations, block releases, released holds,
-- no-shows and stays (decision 048). Rate outliers are left out of revenue.
-- Outcome definitions match rpt_cancellations; adds cancellation timing for the dashboard.

with bookings as (

    select
        hotel,
        date_trunc(arrival_date, month) as arrival_month,
        coalesce(market_segment, 'Undefined') as market_segment,
        lead_time_band,
        reservation_status,
        is_guest_cancellation,
        is_block_release,
        is_released_hold,
        total_nights,
        coalesce(is_rate_outlier, false) as is_rate_outlier,
        booked_room_revenue,
        date_diff(arrival_date, cancellation_date, day) as days_before_arrival_at_cancellation
    from {{ ref('fct_bookings') }}

),

banded as (

    select
        *,
        case
            when days_before_arrival_at_cancellation is null then '0) Not cancelled'
            when days_before_arrival_at_cancellation <= 7 then '1) 0-7 days'
            when days_before_arrival_at_cancellation <= 30 then '2) 8-30 days'
            when days_before_arrival_at_cancellation <= 90 then '3) 31-90 days'
            when days_before_arrival_at_cancellation <= 180 then '4) 91-180 days'
            else '5) 181+ days'
        end as cancellation_timing_band
    from bookings

)

select
    concat(
        hotel, '|', format_date('%Y-%m', arrival_month), '|', market_segment, '|',
        lead_time_band, '|', cancellation_timing_band
    ) as cancellation_row_id,
    hotel,
    arrival_month,
    market_segment,
    lead_time_band,
    cancellation_timing_band,

    count(*) as bookings,
    countif(reservation_status = 'Check-Out') as stayed_bookings,
    countif(is_guest_cancellation) as guest_cancellations,
    countif(is_block_release) as block_releases,
    countif(is_released_hold) as released_holds,
    countif(reservation_status = 'No-Show') as no_shows,

    countif(is_guest_cancellation and days_before_arrival_at_cancellation <= 7) as late_guest_cancellations,

    sum(total_nights) as room_nights_booked,
    sum(if(is_guest_cancellation, total_nights, 0)) as guest_cancelled_room_nights,

    sum(if(not is_rate_outlier, booked_room_revenue, 0)) as room_revenue_booked,
    sum(if(is_guest_cancellation and not is_rate_outlier, booked_room_revenue, 0)) as guest_cancelled_revenue

from banded
group by hotel, arrival_month, market_segment, lead_time_band, cancellation_timing_band