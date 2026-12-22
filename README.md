# Hospitality Revenue Management Platform

A revenue management system for a fictional Munich operator: a 45-room boutique hotel and 30 serviced apartments, run on Apaleo (PMS) and Channex (channel manager), with a BigQuery + dbt + Airflow pipeline for daily pickup, pace vs. same time last year, forecasts, rate-parity checks and a monthly owner report.

**Status:** work in progress (phase 2 of 6: historical analysis).

## For hoteliers
*Coming soon: what this system answers, in plain language.*

## For technical readers
*Architecture diagram and setup instructions: coming soon.*

Stack: BigQuery · dbt · Airflow (Docker) · Python · Data Studio · Apaleo · Channex

### Prerequisites
Google Cloud CLI 594 (incl. `bq`) · Python 3.12 · dbt-core and dbt-bigquery (versions pinned in `requirements.txt`)

### Data model highlights
- **On-the-books history** (stay date × as-of date) as the core model: rebuilt from booking and cancellation dates for the historical data; captured nightly from Apaleo for the live demo. This is what pickup, pace vs. same time last year and forecasts are built on. Cancelled bookings leave the books on their cancellation date; no-shows stay on until arrival (the dataset's cancel flag covers both, so the reservation status is used instead). Only each booking's final version is available, so date changes are not visible.
- **Explainable pricing rules with a backtest** against 2015–2017: recommended vs. actual ADR.
- **Hotel and serviced apartments measured separately**: RevPAR for rooms, RevPAU and length-of-stay mix for apartments.
- **Cost-aware BigQuery**: fact tables partitioned by stay date and clustered by hotel and channel; per-query cost cap in dbt.

### Running costs
Airflow runs locally in Docker to show orchestration. For a real independent hotel, a leaner setup (BigQuery scheduled queries, or Cloud Run with Cloud Scheduler) would keep running costs close to zero; managed Airflow (Cloud Composer) would be oversized.

## Data

Hotel Booking Demand datasets: Antonio, N., de Almeida, A., & Nunes, L. (2019). *Data in Brief*, 22, 41–49. https://doi.org/10.1016/j.dib.2018.11.126

Real booking data from two single hotels in Portugal, one city hotel and one resort hotel (arrivals July 2015 – August 2017), used for analysis and to give the fictional Munich properties realistic booking patterns.

The source blocks automated downloads. To reproduce:
1. Download `mmc2.zip` (Appendix A) from https://pmc.ncbi.nlm.nih.gov/articles/PMC6297060/
2. Unzip `H1.csv` and `H2.csv` into `data/raw/`
3. Verify the files:

| File | Rows (excl. header) | SHA-256 |
| --- | --- | --- |
| H1.csv (resort hotel) | 40,060 | `6f38fda13794fd6cf6547d2432ffb79666200000eb45fd09e4b97fe49519a6ab` |
| H2.csv (city hotel) | 79,330 | `5107090ffdc5585a9e18299801e9d85c3b459c235542882183a502a73ef63c4d` |

Row counts reconciled against the publication (40,060 + 79,330 = 119,390), again after loading into BigQuery, and again by reservation status.

Verify with `shasum -a 256 -c data_checksums.sha256` (macOS), `sha256sum -c data_checksums.sha256` (Linux) or `Get-FileHash -Algorithm SHA256` (Windows).

## Findings so far

| Hotel | Bookings | Cancelled | No-shows |
| --- | --- | --- | --- |
| City hotel | 79,330 | 40.6% | 1.2% |
| Resort hotel | 40,060 | 27.0% | 0.7% |

The city hotel's cancellation rate matches the European average of its time: a D-Edge study of 680 European hotels reported 39.6% in 2018 (peak 41.3% in 2017), with direct website bookings at 18.2% ([source](https://www.phocuswire.com/Hotel-distribution-market-share-distribution-analysis)).

**Cancellations vs. no-shows.** The dataset's cancel flag covers both. Cancelled bookings leave the books on their cancellation date; no-shows stay until arrival. Same-day cancellations without a deposit (likely released non-guaranteed holds) are rare in this data and flagged separately.

**Non-refundable block releases.** 40% of the city hotel's cancellations are "non-refundable" bookings, almost all from groups and tour operators, released well before arrival. Guests forfeiting payment at this scale is implausible, so these are treated as planned block releases and flagged separately (resort: same pattern, 15% of cancellations).

**Data quality.** Text values in the source files are padded with invisible spaces to a fixed width (likely an export from fixed-length database columns), and missing values are written as the text "NULL". Both are cleaned in the staging layer and covered by tests.

**ADR.** Treated as room revenue, as defined by the source. Whether package rates (e.g. half board) were split into room and meal components cannot be verified; the gap between half-board and bed-and-breakfast stays (about 14 per night in the city hotel) does not suggest that full meal values are included.

**Limits of the data.** Each file covers a single hotel: consistent for describing that hotel, but not a basis for general statements about city vs. resort hotels. The project transfers methods to Munich, not rates. Rates are only reported where the underlying count is meaningful.

**Real guest cancellations by booking window.** With block releases and released holds separated, real guest cancellations are roughly 24% (city) and 22% (resort), against 40.6% and 27.0% in the raw data. Bookings made within a week of arrival rarely cancel (6.5% city, 2.9% resort); from 8 days onward the rate rises to 20–30%. The resort follows the industry pattern of more cancellations the earlier the booking; at the city hotel, the longest booking windows cancel slightly less (24% vs. 28%), possibly firmer corporate or contract business.

**Booking curve.** The resort fills earlier than the city hotel: 90 days before arrival, 64% of a night's final rooms are already on the books (city: 53%); six months out, 34% vs. 26%. Between 90 and 60 days out the resort gains only 7 points, likely because group and tour-operator blocks are released in that window. Both hotels still take about a fifth of their business in the last 30 days (82% and 81% on the books a month out), so pricing close to the date matters. Averages over all 2016 stay nights; seasons and weekdays differ.

**Seasonality (2016).** The resort earns its year in July and August: ADR rises from 51 in February to 181 in August, and August RevPAR (175) exceeds anything the city hotel reaches. In June and October the resort is almost as full as in August (93–96%) at half the rate or less, a clear pricing opportunity. The city hotel is 93–97% full from July to October with a steadier ADR (79–119 over the year). Occupancy levels depend on the room-count assumption (decision 024); ADR does not.

- **Room types:** relative to their size, standard room types are in highest demand, while premium types run at roughly 40–65% occupancy, yet still earn more per room per night. Empty premium rooms explain why so many guests are upgraded; selling those upgrades would turn a courtesy into revenue (decision 055).

### Overbooking: how many rooms to sell beyond capacity

Method (Cornell rule): keep accepting reservations beyond capacity while the chance of walking that extra guest stays below R ÷ (R + D), with walk cost D = 2.25 × the room rate, a threshold of about 0.31. "Shrinkage" is the number of rooms on the books 7 days before arrival that never became a stay (late cancellations, no-shows, released holds). Learned from nearly full nights (80%+ booked 7 days out).

Learned from Jul 2015 – Dec 2016: overbook the **city by 10 rooms**, the **resort by 2**. The answer barely changes for walk costs between 2.0× and 2.5×, and the rule agrees with the money calculation (rooms filled − 2.25 × walks).

Backtest on 2017's nearly full nights (city 181, resort 161), in units of one room rate:

| | City: net | City: walks | Resort: net | Resort: walks |
|---|---|---|---|---|
| Fixed level (learned once) | −176 | 611 | **+195** | 39 |
| Re-learned monthly, rule level | +473 | 263 | +177 | 63 |
| Re-learned monthly, cautious choice | **+612** | **127** | +143 | **24** |

What happened:
- **City late cancellations fell steadily**, from about 7–8% of rooms on the books in 2015–16 to 2–4% in 2017. A level learned once overbooked for a past that no longer existed: 611 walks on 142 nights. Planned block releases were not the cause (few were late, none after mid-2016); ordinary late guest cancellations fell.
- **Re-learning monthly from the previous 6 months** (only nights that had already happened) turned the city from −176 to +473; choosing the cautious end of the value plateau (lowest level within 0.5 room rates of the best) added +139 and halved walks again.
- **The resort's behaviour was stable**, so its fixed level was already right. Re-learning used fewer nights and added noise; caution gave up filled rooms that the 2.25× walk cost did not justify.
- **Lesson: how often to re-learn, and how cautious to be, depends on how stable the hotel's behaviour is.** Shifting behaviour calls for recent data and caution; stable behaviour for long history and the rule level.
- **Understated value:** guaranteed no-shows pay anyway, so a refilled room earns the night twice. Net values here count it once.
- **Caveat:** the monthly re-learning version was designed after seeing the 2017 result; its principles are general, its 2017 score is flattering.

### Price recommendations: backtest on 2017

Every recommendation made from 1 January 2017 (36,036 decisions: one per night and decision date, 0–90 days out) was graded against how the night actually ended, using the same demand bands as the decisions: a raise was right if the night ended strong or sold out, a cut was right if it ended soft, a hold was right if it ended normal. Three approaches were compared:

- **Model (champion):** forecast, sell-out probability, momentum and guardrails; frozen and tagged in Git before grading.
- **Challenger:** the same model plus one safety net: once rooms on the books reach what a normal night of that month ends at (at most 80%), raise at least 5% and never cut. Proposed after seeing the results, on a principle that holds for any hotel, so its 2017 score is flattering.
- **Naive rule:** what many small hotels do without a forecast: raise at 80% booked, cut when under 50% booked 14 days or less before arrival.

**Missed sold-out nights, 30 days out** (night sold out, but the recommendation was not to raise):

| | Model | Challenger | Naive |
|---|---|---|---|
| City (139 nights) | 16 | **5** | 21 |
| Resort (109 nights) | 41 | **11** | 17 |

**Timing on sold-out nights:** when did each approach first recommend a raise, and how many rooms were still to be sold after it?

| | First raise (days out) | Rooms sold after the first raise |
|---|---|---|
| City: model / challenger | 85 | **59** |
| City: naive | 67 | 30 |
| Resort: model / challenger | 83 | **34** |
| Resort: naive | 69 | 25 |

What this shows:
- **Forecast for timing, bookings on hand as a safety net.** The forecast raises 2–3 weeks earlier and covers about twice as many rooms in the city; the safety net catches the nights the forecast underestimates. From 8 days out, the challenger was right most often and missed least (city: 85% right, 6–7% missed).
- **The naive rule is reliable but late.** It is almost never wrong because it only acts once the outcome is nearly certain, and by then most rooms were sold at the old price. Close to arrival it stays strong (city 90% right in the last week).
- **"% right" alone would have misled.** On that measure the naive rule looked best; only the timing view shows what each approach is worth. Choosing the metric mattered as much as building the model.
- **Restrictions held up:** discounted rates were closed on nights that really filled 84–99% of the time; 2-night minimum stays were justified 72–100% of the time.
- **Stability:** 88% of city nights never switched between raise and cut, but only 44% of resort nights; some resort nights flip-flopped 5–9 times, which a real hotel could not follow.
- **Limits:** this grades the direction of decisions, not revenue: what would have sold at another price cannot be known from this data. As an order of magnitude only: at a €100 rate, +5% on 29 extra city rooms per sold-out night across 140 nights would be about €20,000 a year, if those rooms still sold at the higher price.

Improvements for Track B are listed in decision 042.

### Pricing signals: can the sell-out probabilities be trusted?

For every night and decision date in 2017, the model estimates the chance of ending at 95%+ occupancy: a bell curve up to 30 days out, measured calibration errors beyond, always on unconstrained demand (what is wanted, not what can be sold). Graded afterwards against what actually happened, final model:

| | Most confident bucket: predicted → actual |
|---|---|
| City, up to 30 days | 0.92 → 0.97 |
| City, 31–90 days | 0.93 → 0.90 |
| Resort, up to 30 days | 0.90 → 0.94 |
| Resort, 31–90 days | 0.89 → 0.86 |

- **Where the model is very sure, it is right** 86–97% of the time, for both hotels and both methods.
- **Higher probability always meant more nights sold out**, so the ranking that drives decisions works.
- **In the middle range it is cautious:** more nights sold out than predicted (e.g. city ~50% → 72%), because 2017 demand outgrew the history. Cautious is the safer side: discounted rates close slightly late rather than too early.
- **How it got there (three versions):**
  - v1 capped the forecast at capacity, so a sold-out night and a nearly full one both topped out at 85%.
  - v2 switched to unconstrained demand but added errors measured on the capped forecast, which made it overconfident far out.
  - v3 measures errors on the same quantity they are added to.
  - Both fixes were logic errors found in the results, not tuning; the model was then frozen before grading (decisions 038–040).
- **Known limitation:** the reason text shows capped forecast occupancy next to a demand-based probability, which can read as contradictory ("98% full, 56% chance of selling out"). To align in Track B.

### Forecast accuracy (pickup method vs. "same as last year")

The forecast predicts final rooms sold per night: rooms on the books + the average pickup still to come for the same hotel, weekday and days before arrival (capped at capacity). It learns from nights before 1 July 2016 and is tested only on later nights, up to the last arrival date in the data (31 Aug 2017), 427 nights per hotel.

Error measured as **WAPE** (total rooms wrong ÷ total rooms sold):

| Days before arrival | City: pickup | City: last year | Resort: pickup | Resort: last year |
|---|---|---|---|---|
| 90 | 12.1% | 24.6% | 9.0% | 11.5% |
| 60 | 10.6% | 24.6% | 8.9% | 11.5% |
| 30 | 5.7% | 24.6% | 7.3% | 11.5% |
| 14 | 3.5% | 24.6% | 5.5% | 11.5% |
| 7 | 2.6% | 24.6% | 3.9% | 11.5% |
| 1 | 1.0% | 24.6% | 1.6% | 11.5% |

What this means:
- **Good enough to price on:** one month out, the forecast is off by about 6–7% of rooms sold, and it gets better every week closer to arrival.
- **The resort is the fair comparison:** a clear win over "same as last year" at 30 days, a narrow one at 90 days. The city's benchmark is unfairly weak because its 2015 data is thin (July 2015 shows ~34 rooms a night vs. ~218 actually sold in July 2016).
- **Weakest in low season** (resort Jan–Feb around 22% error per night); in resort peak summer, "same as last year" is slightly better, because a full hotel tends to stay full.
- **Why WAPE and not MAPE:** MAPE averages percentage errors per night, so quiet nights with few rooms dominate (resort at 30 days: 21% MAPE vs. 7% WAPE). WAPE weights every room equally.

Data edges found on the way:
- The source stops at arrivals on 31 Aug 2017, so September 2017 nights only hold guests who were already in house (20–40 rooms instead of ~200). They are excluded from the test (decision 026).
- Known limitation: the training period uses nights up to 30 June 2016, some of which had not happened yet when an early-July forecast 90 days out would have been made. A rolling forecast would remove this (decision 025).
- **Data window and unreliable "last year":** nights after 31 Aug 2017 are flagged `is_complete_night = false`. Year-on-year comparisons are flagged `is_stly_reliable = false` where last year falls outside the data or in a month with clearly incomplete data (city Jul–Aug 2015, Nov 2015 – Jan 2016; resort Jan 2016). Reliable comparisons: 288 of 806 city nights, 411 of 806 resort nights. See decisions 034 and 035.

### Forecast bias and spread

Measured on the test period (Jul 2016 – Aug 2017), error = actual − forecast (positive = demand underestimated):

| Days out | City: bias | City: typical spread (RMSE) | City: 8 nights in 10 within | Resort: bias | Resort: spread | Resort: 8 in 10 within |
|---|---|---|---|---|---|---|
| 1 | −0.4 | 2.6 | −3 to +3 | −0.9 | 3.2 | −4 to +3 |
| 7 | +0.2 | 7.2 | −8 to +9 | −0.8 | 8.3 | −8 to +11 |
| 14 | −1.5 | 9.4 | −12 to +11 | +1.0 | 13.7 | −9 to +18 |
| 30 | +1.5 | 16.8 | −14 to +26 | +3.2 | 17.1 | −11 to +26 |
| 60 | +13.8 | 32.6 | −11 to +56 | +1.8 | 21.2 | −16 to +34 |
| 90 | +17.1 | 36.3 | −12 to +67 | +1.3 | 21.8 | −17 to +38 |

What this means:
- **Unbiased from 30 days in** for both hotels: misses go both ways and cancel out on average.
- **The city forecast runs about 15 rooms too low 60–90 days out.** It learned its pickup from the thin 2015 data. A price rule using it far out would cut prices on nights that end up full: the dilution risk. Hence no price cuts beyond 30 days for the city (decision 030).
- **Far-out errors are lopsided** (city at 90 days: −12 to +67). A normal bell curve (NORMDIST) assumes symmetric misses, so it is only used up to 30 days out; further out, probabilities come from the measured errors (decision 029).
- These figures come from the test period and are shown for transparency only. The pricing rules use the same measures taken from the calibration period (Jul–Dec 2016), so they never see the period they are graded on (decision 028).

## Methods from the Cornell Revenue Management certificate

How the course methods map onto this project:

| Method | Where it lives here | Status |
|---|---|---|
| Booking curves, average rooms on hand by days before arrival | `fct_otb_daily` (every day 0–90, so no "adjusted DBA" needed) | Built |
| Additive pickup forecast (FC = rooms on hand + average pickup, by weekday) | `rpt_pickup_forecast` | Built |
| Multiplicative (ratio) forecast | Considered; unstable with few rooms on hand far out (decision 025) | Later extension |
| Bias (actual − forecast) and accuracy (\|error\|) | `rpt_forecast_calibration`, forecast findings | Built / in progress |
| Probability of demand above a level (NORMDIST), Littlewood's rule | `rpt_price_recommendation`: chance of selling out, closing discounted rates | Next |
| Closed to arrival, minimum length of stay | `rpt_price_recommendation`: restriction suggestions | Next |
| Price sensitivity by segment (business travel inelastic) | Segment-aware actions: no cuts where remaining demand is mostly Corporate | Next |
| Overbooking: accept while P(walk) < R ÷ (R + D) | `rpt_overbooking`, D = 2.25 × R from front-desk experience | Next |
| Dilution, rate fences, non-refundable rates | Booking curves by segment (dashboard); finding: city "non-refundable" was 99.7% cancelled (block releases) | Partly built |
| Value of the last room, group displacement | Later extension | Planned |
| Fair share, MPI / ARI / RGI | Needs competitor data: Track B | Planned |
| Price elasticity, regression | Not measurable honestly here: prices were never varied as an experiment, and regression shows association, not causation | Limitation |

Walk cost used for overbooking: about 2–2.5 × the room rate (default 2.25). That covers the replacement room, often at the other hotel's BAR or above on a sold-out night, transport, a goodwill gesture, and the risk of losing a returning guest.

## What this project cannot measure

- **Competitors and the market.** No competitor rates or market data, so results are compared with last year and with simple rules, not with the market. A hotel can beat last year and still lose market share.
- **How guests react to price.** Only completed bookings are recorded, not guests who saw a price and did not book. The effect of a price change on demand (elasticity) can't be measured; the pricing rules are judged by a backtest instead.
- **Total revenue and profit.** Only room revenue is available. Groups, tour operators and corporate contracts are often sold at low rates or low commission in exchange for F&B and event spend, which this data does not contain. Their value here is understated.
- **Real commissions.** Distribution costs are assumptions (decision 050).
- **Room capacity and room categories.** The dataset gives neither the number of rooms nor room names. Capacity is the busiest night (decision 024); a check by room type suggests it could be up to ~11% higher, which would make absolute occupancy levels lower but leaves comparisons unchanged. Room types are anonymous codes, compared by an estimated demand index (decision 055).

Details: decision 053.
## Dashboard
Page 1/6: Performance overview, accessible via: 
https://datastudio.google.com/reporting/206e60f6-d845-4c41-b95b-36d94e99af87

## Decisions
See [DECISIONS.md](DECISIONS.md) for the main design choices and why they were made.