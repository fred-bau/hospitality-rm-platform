-- Page 5: forecast and pricing. One row per hotel x stay night x "as of" day,
-- test-period stays only (from forecast_test_start). Forecast from rpt_pickup_forecast;
-- price recommendations and grades from rpt_recommendation_backtest (decisions from
-- recommendation_test_start; earlier rows have no recommendation).
-- _cmp columns cover only nights with a last-year value, so forecast and last-year
-- errors are compared on the same nights.

with forecast as (

    select
        hotel,
        stay_date,
        date_sub(stay_date, interval days_before_arrival day) as as_of_date,
        days_before_arrival,
        rooms_otb,
        forecast_rooms,
        actual_rooms,
        stly_final_rooms,
        forecast_error
    from {{ ref('rpt_pickup_forecast') }}
    where stay_date >= '{{ var("forecast_test_start") }}'

),

backtest as (

    select
        hotel,
        stay_date,
        as_of_date,
        distance_band,
        demand_band,
        p_compression,
        price_action,
        price_change_pct,
        rule_applied,
        close_discounted_rates,
        min_stay_nights,
        naive_action,
        challenger_action,
        decision_grade,
        naive_grade,
        challenger_grade,
        close_discounts_grade,
        min_stay_grade
    from {{ ref('rpt_recommendation_backtest') }}

)

select
    concat(f.hotel, '|', cast(f.stay_date as string), '|', cast(f.as_of_date as string)) as forecast_pricing_id,
    f.hotel,
    f.stay_date,
    f.as_of_date,
    format_date('%Y-%m-%d (%a)', f.as_of_date) as as_of_label,
    extract(dayofweek from f.as_of_date) = 2 as is_monday,
    f.days_before_arrival,
    h.assumed_rooms as rooms_available,

    f.rooms_otb,
    f.forecast_rooms,
    f.actual_rooms,
    f.forecast_error,
    abs(f.forecast_error) as abs_forecast_error,

    -- matched nights only: both errors measured on the same nights
    if(f.stly_final_rooms is not null, f.actual_rooms, null) as actual_rooms_cmp,
    if(f.stly_final_rooms is not null, abs(f.forecast_error), null) as abs_forecast_error_cmp,
    if(f.stly_final_rooms is not null, abs(f.stly_final_rooms - f.actual_rooms), null) as abs_stly_error_cmp,

    b.distance_band,
    b.demand_band,
    b.p_compression,
    b.price_action,
    b.price_change_pct,
    b.rule_applied,
    b.close_discounted_rates,
    b.min_stay_nights,
    b.naive_action,
    b.challenger_action,
    b.decision_grade,
    b.naive_grade,
    b.challenger_grade,
    b.close_discounts_grade,
    b.min_stay_grade

from forecast as f
inner join {{ ref('dim_hotel') }} as h
    on h.hotel = f.hotel
left join backtest as b
    on b.hotel = f.hotel
   and b.stay_date = f.stay_date
   and b.as_of_date = f.as_of_date