-- Fails if any recommendation is missing from the backtest (or rows were duplicated).
select *
from (
    select
        (select count(*) from {{ ref('rpt_price_recommendation') }})    as recommendations,
        (select count(*) from {{ ref('rpt_recommendation_backtest') }}) as graded
)
where recommendations != graded