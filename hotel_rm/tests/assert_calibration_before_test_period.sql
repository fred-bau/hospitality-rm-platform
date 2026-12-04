-- Fails if the calibration used any night from the test period (leakage).
select *
from {{ ref('rpt_forecast_calibration') }}
where last_stay_date_used >= date '{{ var("recommendation_test_start") }}'