select
    sum(bookings)                                                                   as total_bookings,
    sum(stays + no_shows + guest_cancellations + block_releases + released_holds)   as total_outcomes
from {{ ref('rpt_cancellations') }}
having sum(bookings) != 119390
    or sum(bookings) != sum(stays + no_shows + guest_cancellations + block_releases + released_holds)