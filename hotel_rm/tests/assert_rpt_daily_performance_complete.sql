with

expected as (
    select count(*) as expected_rows from {{ ref('fct_room_nights') }}
),

actual as (
    select count(*) as actual_rows from {{ ref('rpt_daily_performance') }}
)

select *
from expected, actual
where expected_rows != actual_rows