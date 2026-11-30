{{ config(severity = 'warn') }}

select booking_id, hotel, adults, children, babies
from {{ ref('stg_bookings') }}
where coalesce(adults, 0) + coalesce(children, 0) + coalesce(babies, 0) = 0