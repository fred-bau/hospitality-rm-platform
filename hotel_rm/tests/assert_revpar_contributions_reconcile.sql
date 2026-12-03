with

from_segments as (
    select hotel, stay_month, sum(revpar_contribution) as revpar
    from {{ ref('rpt_netrevpar_by_channel') }}
    group by hotel, stay_month
),

from_daily as (
    select
        hotel,
        date_trunc(stay_date, month)                     as stay_month,
        safe_divide(sum(room_revenue), sum(rooms_available)) as revpar
    from {{ ref('fct_room_nights') }}
    group by hotel, stay_month
)

select s.hotel, s.stay_month, s.revpar as revpar_segments, d.revpar as revpar_daily
from from_segments as s
inner join from_daily as d
    on s.hotel = d.hotel
   and s.stay_month = d.stay_month
where abs(s.revpar - d.revpar) > 0.01