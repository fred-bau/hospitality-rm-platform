-- Fails if any month learned from a night that had not happened by its earliest decision date.
select *
from {{ ref('rpt_overbooking_rolling') }}
where last_stay_date_used > window_end
   or window_end >= date_sub(decision_month, interval {{ var('overbooking_lead_days') }} day)