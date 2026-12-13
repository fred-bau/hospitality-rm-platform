-- Fails if dash_cancellations loses or double-counts bookings,
-- or if the five outcomes do not add up to all bookings.
with dash as (
    select
        sum(bookings) as bookings,
        sum(stayed_bookings + guest_cancellations + block_releases + released_holds + no_shows) as outcomes
    from {{ ref('dash_cancellations') }}
),

source as (
    select count(*) as bookings
    from {{ ref('fct_bookings') }}
)

select *
from dash
cross join source
where dash.bookings != source.bookings
   or dash.outcomes != dash.bookings