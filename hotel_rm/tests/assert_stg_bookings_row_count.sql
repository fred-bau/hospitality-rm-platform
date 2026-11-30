select count(*) as row_count
from {{ ref('stg_bookings') }}
having count(*) != 119390