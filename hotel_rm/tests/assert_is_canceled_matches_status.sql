select booking_id, is_canceled, reservation_status
from {{ ref('stg_bookings') }}
where is_canceled != (reservation_status in ('Canceled', 'No-Show'))