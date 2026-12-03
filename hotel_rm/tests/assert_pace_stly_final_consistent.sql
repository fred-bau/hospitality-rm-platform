select otb_id, rooms_otb_stly, rooms_final_stly
from {{ ref('rpt_pace_vs_stly') }}
where days_before_arrival = 0
  and rooms_otb_stly != rooms_final_stly