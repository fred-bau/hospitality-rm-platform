select forecast_id, stay_date
from {{ ref('rpt_pickup_forecast') }}
where stay_date < date '{{ var("forecast_test_start") }}'