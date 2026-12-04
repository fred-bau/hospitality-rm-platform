-- Fails if any recommendation breaks a pricing rule.
select *
from {{ ref('rpt_price_recommendation') }}
where
    -- no early discounts for the city (decision 030)
    (hotel = 'city' and days_before_arrival > {{ var('far_out_days') }} and price_change_pct < 0)
    -- no discounts on public holidays
    or (is_public_holiday and price_change_pct < 0)
    -- small moves only, far out
    or (days_before_arrival > {{ var('far_out_days') }} and abs(price_change_pct) > {{ var('far_out_max_change') }} + 0.0001)
    -- suggested rate within floor and ceiling (1 unit tolerance for rounding)
    or suggested_rate < floor_rate - 1
    or suggested_rate > ceiling_rate + 1