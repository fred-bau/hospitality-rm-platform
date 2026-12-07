-- Fails if more rooms disappeared than were on the books.
select *
from {{ ref('fct_night_shrinkage') }}
where shrink_rooms > rooms_otb_at_lead