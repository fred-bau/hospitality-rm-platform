{{ config(materialized='table') }}

-- Cornell overbooking rule (decision 033): accept the k-th extra reservation while
-- P(it gets walked) < R / (R + D), with D = walk_cost_multiplier x R.
-- Learned from nearly full nights before the test period.

with

learning as (
    select
        hotel,
        stay_date,
        -- shrinkage scaled to a full hotel, in rooms
        cast(round(shrink_rate * assumed_rooms) as int64) as shrink_at_full
    from {{ ref('fct_night_shrinkage') }}
    where stay_date < date '{{ var("recommendation_test_start") }}'
      and is_complete_night
      and otb_share_at_lead >= {{ var('overbooking_min_otb') }}
),

levels as (
    select k
    from unnest(generate_array(0, {{ var('overbooking_max_level') }})) as k
),

by_level as (
    select
        l.hotel,
        v.k                                           as overbook_rooms,
        count(*)                                      as nights_learned,
        -- the k-th extra guest is walked if fewer than k rooms disappeared
        avg(if(l.shrink_at_full < v.k, 1, 0))         as p_walk_last_room,
        avg(greatest(0, v.k - l.shrink_at_full))      as expected_walks,
        avg(least(v.k, l.shrink_at_full))             as expected_rooms_filled,
        max(l.stay_date)                              as last_stay_date_used
    from learning as l
    cross join levels as v
    group by l.hotel, v.k
)

select
    concat(hotel, '-', cast(overbook_rooms as string))                         as overbooking_id,
    *,
    -- value in units of one room rate: rooms filled minus the cost of walks
    expected_rooms_filled - {{ var('walk_cost_multiplier') }} * expected_walks  as net_value_room_rates,
    1 / (1 + {{ var('walk_cost_multiplier') }})                                 as walk_threshold
from by_level