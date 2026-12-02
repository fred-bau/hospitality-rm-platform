select count(*) as row_count
from {{ ref('fct_bookings') }}
having count(*) != 119390