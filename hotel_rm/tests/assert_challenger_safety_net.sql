-- Fails if the safety net was ignored, or if the challenger changed anything without it.
select *
from {{ ref('rpt_price_recommendation_challenger') }}
where
    (safety_net_triggered and challenger_change_pct < {{ var('safety_net_min_raise') }} - 0.0001)
    or (not safety_net_triggered and challenger_change_pct != champion_change_pct)