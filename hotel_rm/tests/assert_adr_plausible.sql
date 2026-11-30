{{ config(severity = 'warn') }}

select booking_id, hotel, avg_nightly_rate, reservation_status
from {{ ref('stg_bookings') }}
where avg_nightly_rate < 0 or avg_nightly_rate > 1000