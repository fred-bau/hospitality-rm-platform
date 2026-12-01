select booking_id, booking_date, cancellation_date
from {{ ref('int_bookings_enriched') }}
where cancellation_date < booking_date