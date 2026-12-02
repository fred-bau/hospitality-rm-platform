{{ config(
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'as_of_date']
) }}

with

otb as (
    select * from {{ ref('fct_otb_daily') }}
)

select
    otb_id,
    hotel,
    stay_date,
    as_of_date,
    days_before_arrival,
    rooms_otb,
    revenue_otb,
    rooms_otb - lag(rooms_otb, 1) over w                 as pickup_1d,
    rooms_otb - lag(rooms_otb, 7) over w                 as pickup_7d,
    rooms_otb - lag(rooms_otb, 30) over w                as pickup_30d,
    revenue_otb - lag(revenue_otb, 7) over w             as revenue_pickup_7d
from otb
window w as (partition by hotel, stay_date order by as_of_date)