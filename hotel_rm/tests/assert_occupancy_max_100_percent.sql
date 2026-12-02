select hotel_day_id, rooms_sold, rooms_available, occupancy
from {{ ref('fct_room_nights') }}
where occupancy > 1