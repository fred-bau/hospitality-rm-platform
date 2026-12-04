-- Fails if a market segment in the bookings has no row in the market_segments seed.
select distinct b.market_segment
from {{ ref('stg_bookings') }} as b
left join {{ ref('market_segments') }} as s
    on b.market_segment = s.market_segment
where s.market_segment is null