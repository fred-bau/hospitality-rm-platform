{{ config(
    materialized = 'table',
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'days_before_arrival']
) }}

-- Grading only: joins frozen decisions (champion), the challenger and a naive rule
-- to actual outcomes (decisions 040, 041). Nothing in the pricing models reads from this table.

with

recs as (
    select * from {{ ref('rpt_price_recommendation') }}
),

signals as (
    select signal_id, rooms_otb, assumed_rooms, compression_rooms, norm_occupancy
    from {{ ref('rpt_price_signals') }}
),

challenger as (
    select challenger_id, challenger_action, safety_net_triggered
    from {{ ref('rpt_price_recommendation_challenger') }}
),

finals as (
    select hotel, stay_date, rooms_otb as final_rooms
    from {{ ref('fct_otb_daily') }}
    where days_before_arrival = 0
),

joined as (
    select
        r.*,
        s.rooms_otb,
        s.assumed_rooms,
        s.compression_rooms,
        s.norm_occupancy,
        ch.challenger_action,
        ch.safety_net_triggered,
        f.final_rooms,
        safe_divide(f.final_rooms, s.assumed_rooms) as final_occupancy
    from recs as r
    inner join signals as s
        on s.signal_id = r.recommendation_id
    inner join challenger as ch
        on ch.challenger_id = r.recommendation_id
    inner join finals as f
        on f.hotel = r.hotel
       and f.stay_date = r.stay_date
),

outcomes as (
    select
        *,
        -- How the night actually ended, with the same band rules as the decisions
        case
            when final_rooms >= compression_rooms then 'compression'
            when hotel = 'resort' and norm_occupancy is not null then
                case
                    when final_occupancy >= norm_occupancy + {{ var('resort_band_width') }} then 'strong'
                    when final_occupancy <= norm_occupancy - {{ var('resort_band_width') }} then 'soft'
                    else 'normal'
                end
            when final_occupancy >= {{ var('fixed_strong_occupancy') }} then 'strong'
            when final_occupancy <  {{ var('fixed_soft_occupancy') }}   then 'soft'
            else 'normal'
        end as outcome_band,

        case
            when days_before_arrival <= 7  then '1) 0-7'
            when days_before_arrival <= 30 then '2) 8-30'
            else '3) 31-90'
        end as distance_band,

        -- Benchmark: what a hotel without a forecast might do (defined before seeing results)
        case
            when rooms_otb >= {{ var('naive_raise_otb') }} * assumed_rooms then 'raise'
            when days_before_arrival <= {{ var('naive_lower_days') }}
             and rooms_otb < {{ var('naive_lower_otb') }} * assumed_rooms then 'lower'
            else 'hold'
        end as naive_action
    from joined
),

-- Direction changes per night: raise -> lower or lower -> raise (holds ignored)
flips as (
    select
        hotel,
        stay_date,
        countif(price_action != prev_action) as night_direction_flips
    from (
        select
            hotel,
            stay_date,
            price_action,
            lag(price_action) over (partition by hotel, stay_date order by as_of_date) as prev_action
        from recs
        where price_action != 'hold'
    )
    group by hotel, stay_date
)

select
    o.recommendation_id as backtest_id,
    o.hotel,
    o.stay_date,
    o.as_of_date,
    o.days_before_arrival,
    o.distance_band,
    o.demand_band,
    o.p_compression,
    o.price_action,
    o.price_change_pct,
    o.rule_applied,
    o.close_discounted_rates,
    o.min_stay_nights,
    o.naive_action,
    o.challenger_action,
    o.safety_net_triggered,
    o.final_rooms,
    o.final_occupancy,
    o.outcome_band,
    {{ grade_action('o.price_action', 'o.outcome_band') }}      as decision_grade,
    {{ grade_action('o.naive_action', 'o.outcome_band') }}      as naive_grade,
    {{ grade_action('o.challenger_action', 'o.outcome_band') }} as challenger_grade,
    case
        when o.close_discounted_rates then if(o.outcome_band = 'compression', 'right', 'too early')
    end as close_discounts_grade,
    case
        when o.min_stay_nights = 2 then if(o.outcome_band = 'compression', 'right', 'unnecessary')
    end as min_stay_grade,
    coalesce(fl.night_direction_flips, 0) as night_direction_flips
from outcomes as o
left join flips as fl
    on fl.hotel = o.hotel
   and fl.stay_date = o.stay_date