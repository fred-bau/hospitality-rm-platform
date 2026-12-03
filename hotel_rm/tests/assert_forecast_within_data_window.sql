-- Fails if the forecast is tested on nights after the last arrival in the data
-- (those nights are incomplete: later arrivals are missing from the source).
select *
from {{ ref('rpt_pickup_forecast') }}
where stay_date > (select max(arrival_date) from {{ ref('int_bookings_enriched') }})