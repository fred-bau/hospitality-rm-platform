{{ config(materialized='table') }}

with

room_nights as (
    select
        rn.hotel,
        rn.stay_date,
        rn.booking_id,
        rn.booking_date,
        rn.cancellation_date,
        rn.reservation_status,
        b.arrival_date,
        b.total_nights,
        b.is_repeated_guest,
        date_sub(rn.stay_date, interval {{ var('overbooking_lead_days') }} day) as lead_date
    from {{ ref('int_room_nights') }} as rn
    inner join {{ ref('int_bookings_enriched') }} as b
        on rn.booking_id = b.booking_id
),

flagged as (
    select
        *,
        -- booked by the lead date and not yet cancelled by then
        booking_date <= lead_date
            and (cancellation_date is null or cancellation_date > lead_date)  as on_books_at_lead
    from room_nights
),

per_night as (
    select
        hotel,
        stay_date,
        countif(on_books_at_lead)                                                      as rooms_otb_at_lead,
        countif(on_books_at_lead and reservation_status = 'Canceled')                  as late_cancel_rooms,
        countif(on_books_at_lead and reservation_status = 'No-Show')                   as no_show_rooms,
        countif(on_books_at_lead and reservation_status in ('Canceled', 'No-Show'))    as shrink_rooms,
        -- guests a hotel would walk first: one night, first visit, arriving that night
        countif(reservation_status = 'Check-Out'
                and arrival_date = stay_date
                and total_nights = 1
                and not is_repeated_guest)                                             as walk_candidates
    from flagged
    group by hotel, stay_date
)

select
    concat(p.hotel, '-', cast(p.stay_date as string))   as night_id,
    p.*,
    h.assumed_rooms,
    safe_divide(p.rooms_otb_at_lead, h.assumed_rooms)    as otb_share_at_lead,
    safe_divide(p.shrink_rooms, p.rooms_otb_at_lead)     as shrink_rate,
    d.is_complete_night
from per_night as p
inner join {{ ref('dim_hotel') }} as h
    on p.hotel = h.hotel
inner join {{ ref('dim_date') }} as d
    on p.stay_date = d.date_day