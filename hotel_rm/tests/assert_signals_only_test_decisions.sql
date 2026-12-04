-- Fails if any signal belongs to a decision made before the test period (leakage).
select *
from {{ ref('rpt_price_signals') }}
where as_of_date < date '{{ var("recommendation_test_start") }}'
