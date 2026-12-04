-- Fails if a probability falls outside 0-1.
select *
from {{ ref('rpt_price_signals') }}
where p_compression < 0 or p_compression > 1