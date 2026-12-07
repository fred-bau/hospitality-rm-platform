-- Fails if a probability is invalid, or if overbooking more ever made a walk less likely.
select *
from (
    select
        hotel,
        overbook_rooms,
        p_walk_last_room,
        lag(p_walk_last_room) over (partition by hotel order by overbook_rooms) as prev_p
    from {{ ref('rpt_overbooking') }}
)
where p_walk_last_room < 0
   or p_walk_last_room > 1
   or p_walk_last_room < prev_p