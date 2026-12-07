-- Fails if the overbooking model learned from test-period nights (leakage).
select *
from {{ ref('rpt_overbooking') }}
where last_stay_date_used >= date '{{ var("recommendation_test_start") }}'