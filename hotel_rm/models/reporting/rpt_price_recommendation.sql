{{ config(
    materialized = 'table',
    partition_by = {'field': 'stay_date', 'data_type': 'date'},
    cluster_by = ['hotel', 'as_of_date']
) }}

with

signals as (
    select * from {{ ref('rpt_price_signals') }}
),

dates as (
    select
        date_day,
        weekday_name,
        is_public_holiday,
        holiday_name,
        extract(dayofweek from date_day) as weekday_num
    from {{ ref('dim_date') }}
),

segments as (
    select market_segment, rate_tier, price_sensitivity
    from {{ ref('market_segments') }}
),

-- Share of late demand (booked 30 days or less before arrival) that is price-inelastic,
-- per hotel and arrival weekday, from stays before the test period (decision 032)
late_mix as (
    select
        b.hotel,
        extract(dayofweek from b.arrival_date) as weekday_num,
        safe_divide(
            sum(if(sg.price_sensitivity = 'inelastic', b.total_nights, 0)),
            sum(b.total_nights)
        ) as inelastic_late_share
    from {{ ref('int_bookings_enriched') }} as b
    inner join segments as sg
        on b.market_segment = sg.market_segment
    where b.reservation_status = 'Check-Out'
      and date_diff(b.arrival_date, b.booking_date, day) <= 30
      and b.arrival_date < date '{{ var("recommendation_test_start") }}'
    group by b.hotel, weekday_num
),

-- Reference rates per hotel and month, from stays before the test period
rates as (
    select
        r.hotel,
        extract(month from r.stay_date) as month,
        avg(if(sg.rate_tier = 'full', cast(r.night_rate as float64), null))       as full_rate,
        avg(if(sg.rate_tier = 'discounted', cast(r.night_rate as float64), null)) as discount_rate,
        approx_quantiles(if(sg.rate_tier = 'full', cast(r.night_rate as float64), null), 10 ignore nulls)[offset(1)] as floor_rate,
        approx_quantiles(if(sg.rate_tier = 'full', cast(r.night_rate as float64), null), 10 ignore nulls)[offset(5)] as base_rate,
        approx_quantiles(if(sg.rate_tier = 'full', cast(r.night_rate as float64), null), 10 ignore nulls)[offset(9)] as ceiling_rate
    from {{ ref('int_room_nights') }} as r
    inner join segments as sg
        on r.market_segment = sg.market_segment
    where r.reservation_status = 'Check-Out'
      and not r.is_rate_outlier
      and r.night_rate > 0
      and r.stay_date < date '{{ var("recommendation_test_start") }}'
    group by r.hotel, month
),

-- Layer 1: decision matrix (demand band x momentum), raises scaled by probability
base as (
    select
        s.*,
        d.weekday_name,
        d.is_public_holiday,
        d.holiday_name,
        coalesce(m.inelastic_late_share, 0) as inelastic_late_share,
        r.full_rate,
        r.discount_rate,
        r.floor_rate,
        r.base_rate,
        r.ceiling_rate,
        prev.demand_band as prev_night_band,
        nxt.demand_band  as next_night_band,
        case
            when s.demand_band = 'compression'
             and s.p_compression >= {{ var('high_compression_probability') }} then
                case s.momentum when 'faster' then 0.15 when 'normal' then 0.10 else 0.05 end
            when s.demand_band = 'compression' then
                case s.momentum when 'faster' then 0.10 when 'normal' then 0.05 else 0.0 end
            when s.demand_band = 'strong' then
                case s.momentum when 'faster' then 0.10 when 'normal' then 0.05 else 0.0 end
            when s.demand_band = 'normal' then
                case s.momentum when 'faster' then 0.05 when 'normal' then 0.0 else -0.05 end
            else
                case s.momentum when 'faster' then 0.0 when 'normal' then -0.05 else -0.10 end
        end as matrix_change_pct
    from signals as s
    inner join dates as d
        on d.date_day = s.stay_date
    left join late_mix as m
        on m.hotel = s.hotel
       and m.weekday_num = d.weekday_num
    left join rates as r
        on r.hotel = s.hotel
       and r.month = extract(month from s.stay_date)
    -- neighbouring nights, as seen on the same decision date
    left join signals as prev
        on prev.hotel = s.hotel
       and prev.as_of_date = s.as_of_date
       and prev.stay_date = date_sub(s.stay_date, interval 1 day)
    left join signals as nxt
        on nxt.hotel = s.hotel
       and nxt.as_of_date = s.as_of_date
       and nxt.stay_date = date_add(s.stay_date, interval 1 day)
),

-- Layer 2: far out, keep moves small
capped as (
    select
        *,
        case
            when days_before_arrival > {{ var('far_out_days') }}
                then greatest(-{{ var('far_out_max_change') }}, least({{ var('far_out_max_change') }}, matrix_change_pct))
            else matrix_change_pct
        end as capped_change_pct
    from base
),

-- Layer 3: guards against cuts; Layer 4: restrictions
guarded as (
    select
        *,
        case
            when capped_change_pct >= 0 then capped_change_pct
            when hotel = 'city' and days_before_arrival > {{ var('far_out_days') }} then 0
            when is_public_holiday then 0
            when inelastic_late_share >= {{ var('inelastic_share_no_cut') }} then 0
            else capped_change_pct
        end as price_change_pct,
        case
            when capped_change_pct < 0 and hotel = 'city' and days_before_arrival > {{ var('far_out_days') }}
                then 'no early discounts (city)'
            when capped_change_pct < 0 and is_public_holiday
                then 'public holiday'
            when capped_change_pct < 0 and inelastic_late_share >= {{ var('inelastic_share_no_cut') }}
                then 'mostly business demand'
            when capped_change_pct <> matrix_change_pct
                then 'capped far out'
        end as rule_applied,
        coalesce(p_compression > safe_divide(discount_rate, full_rate), false) as close_discounted_rates,
        if(
            demand_band = 'compression'
            and (prev_night_band in ('soft', 'normal') or next_night_band in ('soft', 'normal')),
            2, 1
        ) as min_stay_nights
    from capped
)

select
    concat(hotel, '-', cast(stay_date as string), '-', cast(days_before_arrival as string)) as recommendation_id,
    hotel,
    stay_date,
    as_of_date,
    days_before_arrival,
    weekday_name,
    is_public_holiday,
    holiday_name,
    demand_band,
    p_compression,
    momentum,
    corrected_occupancy,
    inelastic_late_share,
    matrix_change_pct,
    price_change_pct,
    case
        when price_change_pct > 0 then 'raise'
        when price_change_pct < 0 then 'lower'
        else 'hold'
    end as price_action,
    rule_applied,
    close_discounted_rates,
    min_stay_nights,
    round(base_rate)    as base_rate,
    round(floor_rate)   as floor_rate,
    round(ceiling_rate) as ceiling_rate,
    round(least(ceiling_rate, greatest(floor_rate, base_rate * (1 + price_change_pct)))) as suggested_rate,
    concat(
        'Forecast ', cast(cast(round(corrected_occupancy * 100) as int64) as string), '% full, ',
        cast(cast(round(p_compression * 100) as int64) as string), '% chance of selling out, ',
        case momentum
            when 'faster' then 'selling faster than usual'
            when 'slower' then 'selling slower than usual'
            else 'selling at the usual pace'
        end,
        ', ', cast(days_before_arrival as string), ' days out: ',
        case
            when price_change_pct > 0 then concat('raise ', cast(cast(round(price_change_pct * 100) as int64) as string), '%')
            when price_change_pct < 0 then concat('lower ', cast(cast(round(-price_change_pct * 100) as int64) as string), '%')
            else 'hold'
        end,
        case rule_applied
            when 'capped far out'           then ' (kept small: the forecast is less certain this far out)'
            when 'no early discounts (city)' then ' (no early discount: city demand tends to arrive late)'
            when 'public holiday'           then ' (public holiday: no discount)'
            when 'mostly business demand'   then ' (late demand is mostly business travel, which does not react to price: target leisure and OTA promotions instead)'
            else ''
        end,
        if(close_discounted_rates, '; close discounted rates', ''),
        if(min_stay_nights = 2, '; 2-night minimum stay', '')
    ) as reason
from guarded