with

expected as (
    select sum(total_nights) as expected_nights
    from {{ ref('int_bookings_enriched') }}
),

actual as (
    select count(*) as actual_nights
    from {{ ref('int_room_nights') }}
)

select *
from expected, actual
where expected_nights != actual_nights