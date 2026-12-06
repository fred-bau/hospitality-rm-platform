{{ config(
    materialized = 'table',
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'as_of_date']
) }}

-- Challenger (decision 041): the frozen champion plus a safety net.
-- Proposed after seeing 2017 results, on a principle that holds for any hotel and year,
-- so its 2017 score is shown but is not a clean out-of-sample result.

with

champion as (
    select * from {{ ref('rpt_price_recommendation') }}
),

signals as (
    select signal_id, rooms_otb, assumed_rooms, norm_occupancy
    from {{ ref('rpt_price_signals') }}
),

with_threshold as (
    select
        c.*,
        s.rooms_otb,
        s.assumed_rooms,
        safe_divide(s.rooms_otb, s.assumed_rooms) as otb_occupancy,
        -- already at what a normal night of this month ends at, capped at the naive 80%
        least(
            {{ var('naive_raise_otb') }},
            coalesce(s.norm_occupancy, {{ var('naive_raise_otb') }})
        ) as safety_threshold
    from champion as c
    inner join signals as s
        on s.signal_id = c.recommendation_id
),

decided as (
    select
        *,
        otb_occupancy >= safety_threshold as safety_net_triggered,
        if(
            otb_occupancy >= safety_threshold,
            greatest(price_change_pct, {{ var('safety_net_min_raise') }}),
            price_change_pct
        ) as challenger_change_pct
    from with_threshold
)

select
    recommendation_id                                   as challenger_id,
    hotel,
    stay_date,
    as_of_date,
    days_before_arrival,
    price_action                                        as champion_action,
    price_change_pct                                    as champion_change_pct,
    otb_occupancy,
    safety_threshold,
    safety_net_triggered,
    challenger_change_pct,
    case
        when challenger_change_pct > 0 then 'raise'
        when challenger_change_pct < 0 then 'lower'
        else 'hold'
    end                                                 as challenger_action,
    round(least(ceiling_rate, greatest(floor_rate, base_rate * (1 + challenger_change_pct)))) as challenger_suggested_rate,
    case
        when safety_net_triggered and challenger_change_pct != price_change_pct then
            concat(
                'Safety net: already ', cast(cast(round(otb_occupancy * 100) as int64) as string),
                "% booked, at or above a normal night's final occupancy (",
                cast(cast(round(safety_threshold * 100) as int64) as string),
                '%): raise ', cast(cast(round(challenger_change_pct * 100) as int64) as string),
                '%. Model alone said: ', reason
            )
        else reason
    end                                                 as challenger_reason
from decided