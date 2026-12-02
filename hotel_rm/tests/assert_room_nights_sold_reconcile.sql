with

expected as (
    select count(*) as expected_nights
    from {{ ref('int_room_nights') }}
    where reservation_status = 'Check-Out'
),

actual as (
    select sum(rooms_sold) as actual_nights
    from {{ ref('fct_room_nights') }}
)

select *
from expected, actual
where expected_nights != actual_nights