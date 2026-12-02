with

hotels as (
    select * from {{ ref('hotels') }}
),

nightly_occupied as (
    select
        hotel,
        stay_date,
        count(*) as rooms_occupied
    from {{ ref('int_room_nights') }}
    where reservation_status = 'Check-Out'
    group by hotel, stay_date
),

capacity as (
    select
        hotel,
        max(rooms_occupied) as assumed_rooms
    from nightly_occupied
    group by hotel
)

select
    h.hotel,
    h.hotel_name,
    h.hotel_type,
    h.country,
    h.source_file,
    c.assumed_rooms,
    'Busiest night (rooms occupied by stays that took place): a lower bound, as the dataset has no room count' as capacity_method
from hotels as h
left join capacity as c
    on h.hotel = c.hotel