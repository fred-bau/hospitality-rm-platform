select booking_id, arrival_date, reservation_status_date
from {{ ref('stg_bookings') }}
where reservation_status = 'Canceled'
  and reservation_status_date > arrival_date