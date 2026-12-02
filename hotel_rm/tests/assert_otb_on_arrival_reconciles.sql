with

expected as (
    select count(*) as expected_rooms
    from {{ ref('int_room_nights') }}
    where reservation_status in ('Check-Out', 'No-Show')
),

actual as (
    select sum(rooms_otb) as actual_rooms
    from {{ ref('fct_otb_daily') }}
    where days_before_arrival = 0
)

select *
from expected, actual
where expected_rooms != actual_rooms