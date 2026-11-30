{{ config(severity = 'warn') }}

select booking_id, hotel, reservation_status, stays_weekend_nights, stays_week_nights
from {{ ref('stg_bookings') }}
where reservation_status = 'Check-Out'
  and stays_weekend_nights + stays_week_nights = 0