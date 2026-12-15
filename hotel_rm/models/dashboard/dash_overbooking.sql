-- Page 6: overbooking. Two kinds of rows, so one data source serves the whole page:
--   row_type = 'night': one row per hotel and complete night, with shrinkage and, for
--     nearly full test-period nights, the value of the fixed and rolling overbooking levels
--   row_type = 'level': the overbooking curve from rpt_overbooking (levels 0-30)
-- Value logic is the same as rpt_overbooking: rooms filled = least(k, shrinkage at full),
-- walks = greatest(0, k - shrinkage at full), value = filled - walk_cost_multiplier x walks.

with nights as (

    select
        hotel,
        stay_date,
        rooms_otb_at_lead,
        late_cancel_rooms,
        no_show_rooms,
        shrink_rooms,
        shrink_rate,
        otb_share_at_lead >= {{ var('overbooking_min_otb') }} as is_nearly_full,
        stay_date >= date '{{ var("recommendation_test_start") }}' as is_test_night,
        cast(round(shrink_rate * assumed_rooms) as int64) as shrink_at_full
    from {{ ref('fct_night_shrinkage') }}
    where is_complete_night

),

fixed_level as (

    -- Cornell rule: highest level whose chance of a walk stays below the threshold
    select
        hotel,
        max(if(p_walk_last_room < walk_threshold, overbook_rooms, null)) as fixed_level
    from {{ ref('rpt_overbooking') }}
    group by hotel

),

rolling as (

    select hotel, decision_month, rule_level, chosen_level
    from {{ ref('rpt_overbooking_rolling') }}

),

night_rows as (

    select
        'night' as row_type,
        n.hotel,
        n.stay_date,
        date_trunc(n.stay_date, month) as stay_month,
        cast(null as int64) as overbook_rooms,
        n.rooms_otb_at_lead,
        n.late_cancel_rooms,
        n.no_show_rooms,
        n.shrink_rooms,
        n.shrink_rate,
        n.is_nearly_full,
        n.is_test_night,
        f.fixed_level,
        r.rule_level as rolling_rule_level,
        r.chosen_level as rolling_chosen_level,
        if(n.is_nearly_full and n.is_test_night,
           least(f.fixed_level, n.shrink_at_full)
             - {{ var('walk_cost_multiplier') }} * greatest(0, f.fixed_level - n.shrink_at_full),
           null) as value_fixed,
        if(n.is_nearly_full and n.is_test_night,
           least(r.rule_level, n.shrink_at_full)
             - {{ var('walk_cost_multiplier') }} * greatest(0, r.rule_level - n.shrink_at_full),
           null) as value_rolling_rule,
        if(n.is_nearly_full and n.is_test_night,
           least(r.chosen_level, n.shrink_at_full)
             - {{ var('walk_cost_multiplier') }} * greatest(0, r.chosen_level - n.shrink_at_full),
           null) as value_rolling_cautious,
        cast(null as float64) as net_value_room_rates,
        cast(null as float64) as p_walk_last_room,
        cast(null as float64) as walk_threshold
    from nights as n
    inner join fixed_level as f
        on f.hotel = n.hotel
    left join rolling as r
        on r.hotel = n.hotel
       and r.decision_month = date_trunc(n.stay_date, month)

),

level_rows as (

    select
        'level' as row_type,
        hotel,
        cast(null as date) as stay_date,
        cast(null as date) as stay_month,
        overbook_rooms,
        cast(null as int64) as rooms_otb_at_lead,
        cast(null as int64) as late_cancel_rooms,
        cast(null as int64) as no_show_rooms,
        cast(null as int64) as shrink_rooms,
        cast(null as float64) as shrink_rate,
        cast(null as bool) as is_nearly_full,
        cast(null as bool) as is_test_night,
        cast(null as int64) as fixed_level,
        cast(null as int64) as rolling_rule_level,
        cast(null as int64) as rolling_chosen_level,
        cast(null as float64) as value_fixed,
        cast(null as float64) as value_rolling_rule,
        cast(null as float64) as value_rolling_cautious,
        net_value_room_rates,
        p_walk_last_room,
        walk_threshold
    from {{ ref('rpt_overbooking') }}

)

select
    concat(row_type, '|', hotel, '|',
           coalesce(cast(stay_date as string), cast(overbook_rooms as string))) as overbooking_row_id,
    *
from (
    select * from night_rows
    union all
    select * from level_rows
)