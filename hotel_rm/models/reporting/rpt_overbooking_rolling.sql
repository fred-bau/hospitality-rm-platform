{{ config(materialized='table') }}

-- Challenger to rpt_overbooking (decision 043): overbooking level re-learned every month
-- from the most recent window of nights that had already happened, choosing the cautious
-- end of the value plateau. Proposed after seeing the 2017 backtest.

with

shrinkage as (
    select
        hotel,
        stay_date,
        cast(round(shrink_rate * assumed_rooms) as int64) as shrink_at_full
    from {{ ref('fct_night_shrinkage') }}
    where is_complete_night
      and otb_share_at_lead >= {{ var('overbooking_min_otb') }}
),

-- One decision month per hotel in the test period
months as (
    select distinct
        hotel,
        date_trunc(stay_date, month) as decision_month
    from {{ ref('fct_night_shrinkage') }}
    where stay_date >= date '{{ var("recommendation_test_start") }}'
      and is_complete_night
),

-- Learning window: ends before the earliest decision for that month, 6 months long
windows as (
    select
        hotel,
        decision_month,
        date_sub(decision_month, interval {{ var('overbooking_lead_days') + 1 }} day) as window_end,
        date_sub(
            date_sub(decision_month, interval {{ var('overbooking_lead_days') + 1 }} day),
            interval {{ var('overbooking_window_months') }} month
        ) as window_start
    from months
),

levels as (
    select k
    from unnest(generate_array(0, {{ var('overbooking_max_level') }})) as k
),

by_level as (
    select
        w.hotel,
        w.decision_month,
        v.k                                           as overbook_rooms,
        any_value(w.window_start)                     as window_start,
        any_value(w.window_end)                       as window_end,
        count(*)                                      as nights_learned,
        avg(if(s.shrink_at_full < v.k, 1, 0))         as p_walk_last_room,
        avg(greatest(0, v.k - s.shrink_at_full))      as expected_walks,
        avg(least(v.k, s.shrink_at_full))             as expected_rooms_filled,
        max(s.stay_date)                              as last_stay_date_used
    from windows as w
    inner join shrinkage as s
        on s.hotel = w.hotel
       and s.stay_date between w.window_start and w.window_end
    cross join levels as v
    group by w.hotel, w.decision_month, v.k
),

valued as (
    select
        *,
        expected_rooms_filled - {{ var('walk_cost_multiplier') }} * expected_walks as net_value_room_rates
    from by_level
),

best as (
    select hotel, decision_month, max(net_value_room_rates) as best_net_value
    from valued
    group by hotel, decision_month
)

select
    concat(v.hotel, '-', format_date('%Y-%m', v.decision_month))      as rolling_id,
    v.hotel,
    v.decision_month,
    any_value(v.window_start)                                          as window_start,
    any_value(v.window_end)                                            as window_end,
    any_value(v.nights_learned)                                        as nights_learned,
    max(v.last_stay_date_used)                                         as last_stay_date_used,
    -- Cornell rule: highest level with P(walk) below R / (R + D)
    max(if(v.p_walk_last_room < 1 / (1 + {{ var('walk_cost_multiplier') }}), v.overbook_rooms, null)) as rule_level,
    -- cautious end: lowest level within the tolerance of the best net value
    min(if(v.net_value_room_rates >= b.best_net_value - {{ var('overbooking_plateau_tolerance') }},
           v.overbook_rooms, null))                                     as cautious_level,
    -- what the hotel would use: cautious level, or none without enough evidence
    if(any_value(v.nights_learned) >= {{ var('overbooking_min_nights') }},
       min(if(v.net_value_room_rates >= b.best_net_value - {{ var('overbooking_plateau_tolerance') }},
              v.overbook_rooms, null)),
       0)                                                               as chosen_level
from valued as v
inner join best as b
    on b.hotel = v.hotel
   and b.decision_month = v.decision_month
group by v.hotel, v.decision_month