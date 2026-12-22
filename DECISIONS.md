# Decisions

Each entry: what was decided, why, and what else was considered.

## 001 – Original source files instead of a pre-cleaned copy (2026-11-26)
**Decision:** Use the authors' original H1.csv and H2.csv (Data in Brief, 2019), not the TidyTuesday combined file.
**Why:** Primary source; combining, trimming and labelling the two hotels becomes visible work in dbt staging.
**Considered:** TidyTuesday `hotels.csv` (already combined and cleaned by third parties).

## 002 – Data not committed; manual download verified by checksums (2026-11-26)
**Decision:** `data/` is git-ignored. Files are downloaded manually and verified with SHA-256 (`data_checksums.sha256`) and row counts.
**Why:** PubMed blocks scripted downloads; data in Git bloats history; checksums prove every copy is identical.
**Considered:** Committing the CSVs; scripted download (blocked, returns HTML).

## 003 – BigQuery in the EU multi-region (2026-11-25)
**Decision:** All datasets in location `EU`.
**Why:** Location cannot be changed later and datasets in different locations cannot be joined; EU fits GDPR expectations of German hotels.
**Considered:** Single region `europe-west3`.

## 004 – Cost control: €5 budget alert, credits excluded (2026-11-25)
**Decision:** Monthly €5 budget, alerts at 50/90/100%, savings and credits unticked. Per-query limit to follow in dbt (`maximum_bytes_billed`).
**Why:** With credits included, the trial credit hides real usage and alerts never fire. Spend caps do not cover BigQuery.
**Considered:** Spend cap enforcement (not available for BigQuery).

## 005 – Fictional properties in Munich (2026-11-24)
**Decision:** One fictional operator with a 45-room boutique hotel and 30 serviced apartments in Munich; 4 + 3 room types.
**Why:** Event-driven demand (Oktoberfest, trade fairs); Inside Airbnb has Munich data for a comp set; few room types keep pricing, mapping and parity checks manageable.
**Considered:** Berlin, Frankfurt (no Inside Airbnb data).

## 006 – Channex staging with the official Apaleo Import Tool (2026-11-25)
**Decision:** Connect Apaleo to Channex staging via the Import Tool, using a dedicated integration user.
**Why:** Mirrors a real hotel setup; confirmed by Channex. API limit: 10 price/restriction + 10 availability calls per minute per property, so any own sync sends only changes and retries on HTTP 429.
**Considered:** Own Python sync as the main route (kept as optional extra).

## 007 – Own pricing engine instead of PriceLabs (2026-11-26)
**Decision:** Build PriceLabs-style rules (base, min/max, occupancy, lead time, day of week, events) and push rates to Apaleo via API.
**Why:** PriceLabs confirmed it only connects to Apaleo production accounts, not developer accounts.
**Considered:** PriceLabs trial (not connectable); PriceLabs demo kept for product knowledge.

## 008 – Data Studio as BI tool (2026-11-24)
**Decision:** Dashboards in Data Studio (formerly Looker Studio).
**Why:** Free for viewers, native BigQuery connector, scheduled email delivery for owner reports; adds a second BI tool next to Tableau (Project 1).
**Considered:** Tableau Public.

## 009 – Raw layer loaded as STRING, typed in staging (2026-11-26)
**Decision:** H1 and H2 are loaded into `raw.h1_bookings` and `raw.h2_bookings` with every column as STRING; trimming, NULL handling and type casts happen in dbt staging.
**Why:** The source pads values with spaces and writes NULL as text, so type autodetection is unreliable. Raw stays an exact copy of the source, loads never fail on odd values, and every conversion is visible SQL covered by tests (ELT pattern).
**Considered:** `--autodetect` (risk of wrong types); a hand-written schema file at load time (explicit, but duplicates the typing logic that belongs in staging).

## 010 – On-the-books: rebuilt in track A, snapshotted in track B (2026-11-27)
**Decision:** The on-the-books table (stay date × as-of date) is the core model. Track A rebuilds it with date logic (booking date = arrival − lead time; cancellation date = reservation status date). Track B captures live changes: a dbt snapshot of Apaleo rates (rate change log) and a nightly append of on-the-books per as-of date.
**Why:** Track A's data is frozen history, so a dbt snapshot would record nothing. Track B's data changes daily, which is exactly what snapshots are for.
**Considered:** dbt snapshots everywhere; no history table (no pickup or pace possible).

## 011 – Historical dates are not shifted (2026-11-27)
**Decision:** Track A keeps its real 2015–2017 dates. Track B provides the current-dated demo.
**Why:** Moving real historical data silently would be misleading, and holidays (e.g. Easter) would no longer line up.
**Considered:** Shifting all dates to the present (if ever needed: a labelled reporting column only, shifted by multiples of 364 days to keep weekdays).

## 012 – Partitioned and clustered fact tables, query cost cap (2026-11-27)
**Decision:** Fact tables are partitioned by `stay_date` and clustered by hotel and channel; dbt sets `maximum_bytes_billed`.
**Why:** Queries read only the dates and rows they need; a runaway query is refused before it costs money. The saving is small at this data size; the practice scales.
**Considered:** Unpartitioned tables.

## 013 – Explainable rule-based pricing with a backtest (2026-11-27)
**Decision:** Price recommendations come from transparent rules (pace vs. STLY, lead time, day of week, events, floor and ceiling) and are backtested against the 2015–2017 history: recommended vs. actual ADR and estimated revenue difference.
**Why:** Revenue managers trust rules they can explain to an owner; a backtest shows what the rules would have done.
**Considered:** A machine-learning price model (harder to explain, and the data shows only bookings, not lost demand).

## 014 – Separate KPIs for serviced apartments (2026-11-27)
**Decision:** Apartments are reported with RevPAU and length-of-stay mix, next to (not merged with) hotel KPIs.
**Why:** Longer stays and unit-based inventory make RevPAR alone misleading for apartments.
**Considered:** One combined KPI set for both properties.

## 015 – Airflow in Docker for the portfolio, lean hosting for production (2026-11-27)
**Decision:** The project runs Airflow locally in Docker; the README documents a lean production option.
**Why:** Airflow shows orchestration skills. For a real 45-room hotel, BigQuery scheduled queries or Cloud Run + Cloud Scheduler would cost almost nothing, while managed Airflow (Cloud Composer) would be too expensive.
**Considered:** Cloud Composer.

## 016 – On-the-books rule: cancellations leave, no-shows stay until arrival (2026-11-27)
**Decision:** A booking is on the books for as-of date *d* when it was made on or before *d* (booking date = arrival − lead time) and was not yet cancelled at the end of *d*. Only `ReservationStatus = 'Canceled'` removes a booking, on its `ReservationStatusDate`. No-shows stay on the books until arrival.
**Why:** In this dataset `IsCanceled = 1` covers both cancellations and no-shows. Using it would remove no-shows too early; ignoring cancellation dates would overstate pickup and pace, especially for the city hotel with its high cancellation rate.
**Tests:** cancellation date between booking date and arrival date; on-the-books at the arrival date reconciles with actual room nights plus no-shows.
**Limitation:** The data holds only each booking's final version, so date or length changes (`BookingChanges`) are not visible; earlier as-of dates use the final dates.
**Considered:** Using `IsCanceled` as the exit flag.

## 017 – Released holds treated separately from true cancellations (2026-11-27)
**Decision:** Same-day cancellations without a deposit are flagged as likely released holds (night-audit releases of non-guaranteed bookings); they count on the books until release but not in cancellation rates used for forecasting and overbooking.
**Why:** Night-audit practice (own front-desk experience): non-guaranteed holds are released at a policy cut-off (e.g. 11 PM); guaranteed no-shows are charged and kept as no-shows, and the room may be resold after a later cut-off (e.g. 1 AM).
**Result (city hotel):** only 555 of 19,344 no-deposit cancellations (2.9%) were same-day. Released holds are rare here, either because the hotel relies on advance bookings or because released holds were deleted in the PMS and never reached the data.
**Limitation:** The dataset has no guarantee field; deposit type, customer type and market segment are only proxies (a card guarantee is not a deposit). Track B models guarantees explicitly.
**Considered:** One cancellation category for all.

## 018 – Non-refundable block releases flagged in staging (2026-11-27)
**Decision:** Cancelled non-refundable bookings from Groups and Offline TA/TO are flagged (`is_block_release`) and analysed separately.
**Why:** 12,828 of the city hotel's 32,186 cancellations (40%) are non-refundable bookings, 99.9% of non-refundable group bookings cancelled, none on the arrival day. Guests forfeiting payment at this scale is implausible; planned releases of group and tour-operator blocks are the likely explanation. Resort: same pattern, 15% of its cancellations. Mixed with individual guests, they would distort pace, cancellation forecasts and the pricing backtest.
**Considered:** Treating them as ordinary cancellations; excluding them entirely (they were real inventory on the books until release).

## 019 – Trim all text columns and standardise NULLs in staging (2026-11-28)
**Decision:** Every text column is trimmed in staging; the text value `NULL` becomes a real NULL (`NULLIF(TRIM(col), 'NULL')`); a dbt test checks that no leading or trailing spaces remain.
**Why:** The source pads values to a fixed width (e.g. every `Meal` value is 9 characters: `HB` + 7 spaces), most likely from fixed-length `CHAR` columns in the PMS export. The spaces are invisible in tables but break filters, grouping and type casts. Trimming is harmless on clean values, so it is applied to all text columns, not only the ones known to be padded.
**Considered:** Trimming only columns found to be padded (misses future padding).

## 020 – ADR treated as room revenue, stored as NUMERIC (2026-11-28)
**Decision:** ADR is treated as room revenue as defined by the source and cast to `NUMERIC` in staging. Meal codes are kept as a separate attribute.
**Why:** ADR is room revenue by definition; food and beverage belong in total revenue (TRevPAR). Whether package rates were split into room and meal parts cannot be verified: in the city hotel, half-board stays average 119.21 vs. 105.59 for bed and breakfast, too small a gap to suggest full meal values inside ADR, but room type, season and segment also differ. `NUMERIC` stores decimals exactly, which suits money better than `FLOAT64`.
**Considered:** Adjusting ADR by an assumed meal value (no basis in the data).

## 021 – Booking rate renamed and outliers flagged, not corrected (2026-11-29)
**Decision:** The source column ADR is renamed `avg_nightly_rate` (a booking's average rate per night). Rates below 0 or above 1000 are flagged (`is_rate_outlier`): kept for on-the-books and room nights, excluded from rate and revenue KPIs. A warning test lists them on every build.
**Why:** The hotel KPI ADR is room revenue ÷ rooms sold for a period; the source value is per booking, so the original name invites confusion. Two outliers exist: 5,400 on a cancelled city-hotel tour-operator booking (next-highest rate: 510, so likely a misplaced decimal) and −6.38 on a resort group stay (likely a correction posting). Correcting them would be a guess presented as fact.
**Considered:** Changing 5,400 to 540 (unverifiable); deleting the rows (they were real bookings on the books).

## 022 – Known data quirks kept as warnings, not removed (2026-11-30)
**Decision:** Three warning tests document quirks in `stg_bookings` instead of deleting rows: 2 rate outliers (flagged, excluded from rate KPIs), 680 completed stays with 0 nights, 180 bookings with 0 guests. The plausible-rate maximum is a project variable (`max_plausible_nightly_rate`, 1,000 for this data).
**Why:** The rows are real bookings and matter for counts and on-the-books. Zero-night stays (likely day use) produce no room nights, so occupancy and ADR are unaffected; zero-guest bookings only affect per-guest metrics. Warnings keep the quirks visible on every build and would reveal new ones.
**Considered:** Deleting the rows (loses real bookings); failing the build (blocks work on known, harmless quirks).

## 023 – Booking-level business logic in one intermediate model (2026-11-30)
**Decision:** `int_bookings_enriched` adds derived dates (booking, departure, cancellation), nights, guests and the block-release and released-hold flags to each booking. All later models read these from there.
**Why:** The same derived values are needed by `int_room_nights`, `fct_bookings` and on-the-books. Defining them once keeps the rules consistent and changes in one place (DRY).
**Considered:** Calculating them in each downstream model (three copies of the same logic).

## 024 – Room capacity from the busiest night (2026-12-01)
**Decision:** Each hotel's assumed room count is the most rooms occupied on any night by stays that took place: resort 187, city 226. Calculated in `dim_hotel`, not typed in.
**Why:** The dataset has no room count. The busiest night is a lower bound, and it sits only 2–4 rooms above the 95th percentile (183 and 224), a ceiling that suggests full hotels. Implied average occupancy (about 80% resort, 75% city) is plausible.
**Considered:** A fixed number typed into the seed (no basis in the data); a buffer above the busiest night (arbitrary).
**Check (2026-12-21):** Summing each room type's peak night gives 252 (city) and 210 (resort), about 11% above the assumed capacity. That would imply more rooms, but no night ever exceeds 226 / 187, and the busiest nights cluster just below those values, which looks like a hotel that is full. The type peaks are more likely inflated: the dataset gives one assigned room type per booking (moves during a stay count under one type) and room-type codes may not map to fixed physical rooms. The capacity in this decision is kept; if it were too low, absolute occupancy would be overstated by up to ~11%, while comparisons over time and between hotels are unaffected.

## 025 – Pickup forecast: method, test split and accuracy measure (2026-12-03)

**Decision:** Forecast final rooms per night with the additive pickup method: rooms on the books + the average remaining pickup for the same hotel, weekday and days before arrival, capped at assumed capacity. Learn from nights before 1 July 2016 (`forecast_test_start`), test only on later nights. Benchmark: "same as last year" (final rooms 364 days earlier). Headline measure: WAPE, with MAPE alongside.

**Why:** The pickup method is what most hotels and RMS tools start from (and the additive method taught in the Cornell RM programme), and it can be explained to a hotelier in one sentence. Splitting by time keeps the test honest: no night is used both to learn and to grade (leakage), enforced by `assert_no_leakage_in_forecast`. WAPE weights every room equally; MAPE overstates error on quiet low-season nights with small room counts (resort at 30 days: 21% MAPE vs. 7% WAPE).

**Considered:** Multiplicative pickup (unstable when few rooms are on the books far out); statistical or ML models (harder to explain, little gain at this scale, kept for later); a rolling forecast that only learns from nights already finished on the forecast date (strictest; removes a small boundary leakage of up to 90 days, documented as a known limitation).

## 026 – Only test on nights with complete data (2026-12-03)

**Decision:** Exclude stay dates after the last arrival date in the source (31 August 2017) from the forecast test. The cut-off is derived from the data, not typed in, and checked by `assert_forecast_within_data_window`.

**Why:** The source stops at arrivals on 31 August 2017. September 2017 nights only contain guests who arrived earlier and stayed on, so they show 20–40 rooms sold instead of about 200. Left in, they produced errors of 368% to 2,712% (MAPE) for that month and distorted every average.

**Considered:** Hard-coding '2017-08-31' (would break silently if the data changed); keeping the nights in the test (pollutes the averages). Since then centralised

## 027 – Forecast error as actual − forecast, bias tracked next to accuracy (2026-12-04)

**Decision:** Errors are measured as actual − forecast (positive = demand underestimated), the convention taught in the Cornell RM programme. Every accuracy figure is reported together with bias.

**Why:** One convention across code, README and interviews. Accuracy (WAPE, |error|) shows how big the misses are; bias shows whether they lean one way. A forecast can be accurate on average and still be systematically low far out, as the city's is.

**Considered:** Keeping forecast − actual (the original column): works, but contradicts the industry convention and invites sign mistakes.

## 028 – Three-way time split: learn, calibrate, test (2026-12-04)

**Decision:** Pickup averages are learned from Jul 2015 – Jun 2016; bias and spread are measured on Jul – Dec 2016; price recommendations are tested only on decisions made on or after 1 Jan 2017 (`recommendation_test_start`). Enforced by `assert_calibration_before_test_period`.

**Why:** Using error statistics from the test period to make decisions in that same period is leakage: the rules would know how wrong the forecast was going to be. With decision dates from 1 Jan 2017, every calibration night had already happened when the decision was made.

**Considered:** Measuring errors on the full test period (leaks); a rolling calibration (strictest, more complex, kept for later).

## 029 – Sell-out probability: bell curve close in, measured errors far out (2026-12-04)

**Decision:** The chance that a night ends at 95%+ occupancy is computed with a normal distribution (the NORMDIST approach) up to 30 days out, and from the measured calibration errors beyond 30 days.

**Why:** Close in, errors are roughly symmetric, so the bell curve is a fair approximation and matches the Cornell method. Far out they are lopsided (city at 90 days: −12 to +67 rooms), and a bell curve would give wrong probabilities. Larger uncertainty far out automatically produces smaller price moves.

**Considered:** A fixed forecast threshold (ignores uncertainty); a bell curve at every distance (wrong far out); measured errors at every distance (valid, but loses the link to the Cornell method where it fits).

## 030 – No price cuts for the city beyond 30 days (2026-12-04)

**Decision:** The city hotel's recommendations can raise or hold, but not lower prices, more than 30 days before arrival.

**Why:** The city forecast underestimates by about 14–17 rooms at 60–90 days out. Cuts based on it would discount nights that end up full: the dilution the Cornell material warns about (early discounts going to guests who would have paid more).

**Considered:** Correcting the bias and allowing cuts (the correction itself is uncertain at that distance); applying the rule to the resort too (its forecast is unbiased far out).

## 031 – Demand bands: compression absolute, resort relative to season (2026-12-04)

**Decision:** Compression = forecast final occupancy of 95%+ for both hotels. For the resort, "strong" and "soft" are judged against that month's normal occupancy (learned before the test period); the city uses fixed thresholds.

**Why:** Running out of rooms is physical, whatever the season. But 70% is a strong night for the resort in January and a weak one in August. The city's 2015 data is too thin to learn monthly norms from, so fixed thresholds are the honest choice there (a known limitation).

**Considered:** One set of thresholds for both (tells the resort to cut all summer and never raise in winter); seasonal norms for the city (built on unreliable data).

## 032 – Segment-aware actions and Cornell restrictions (2026-12-04)

**Decision:** Price cuts are suppressed where the remaining pickup for that weekday is mostly inelastic (Corporate, Aviation); the reason then points to leisure and OTA demand instead. Recommendations can also include closing discounted rates (Littlewood: when P(sell out) > discounted rate ÷ full rate) and a 2-night minimum stay on a compression night next to a soft night.

**Why:** Business travellers barely react to price, so cutting for them only loses revenue. Real revenue managers use restrictions as much as price; showing both makes the output closer to what a hotel actually does.

**Considered:** Price only (simpler, less realistic); full nesting with EMSR across all segments (more than this data supports).

## 033 – Overbooking with walk cost at 2.25 × room rate (2026-12-04)

**Decision:** Overbook while the probability of walking a guest stays below R ÷ (R + D), with D = 2.25 × R, giving a threshold of about 0.31. A sensitivity check is shown at 2.0 and 2.5.

**Why:** From front-desk experience, a walk typically costs 2–2.5 × the lost room revenue: the replacement room (often at the other hotel's BAR or above on a sold-out night), transport, a goodwill gesture, and the risk of losing a returning guest. This matches the ratio used in the Cornell example. Hotels also choose whom to walk (one-night, first-time guests, never regulars), so the model reports how many such candidates exist.

**Considered:** A fixed euro amount (ignores that walks cost more on expensive nights); a higher multiplier for returning guests (they are not the ones walked in practice).

## 034 – One central flag for complete nights (2026-12-04)

**Decision:** `dim_date.is_complete_night` marks nights between the first and last arrival date in the source (1 Jul 2015 – 31 Aug 2017). Every model that needs the data window uses this flag instead of its own rule.

**Why:** The source stops at arrivals on 31 Aug 2017, so later nights only hold guests already in house (see 026). Defining the window once avoids different models drawing the line differently. `assert_forecast_within_data_window` still checks it independently of the flag.

**Considered:** Repeating the rule in each model (drifts over time); deleting the nights (the dashboard should show them, labelled). Known minor edge: the first days of July 2015 miss guests who arrived in June and stayed on; accepted, as it affects only a few nights.

## 035 – "Same time last year" flagged where last year's data is incomplete (2026-12-04)

**Decision:** Year-on-year comparisons carry `is_stly_reliable`. It is false when last year's night lies outside the data window, or falls in a month listed in the seed `data_quality_periods` (city Jul–Aug 2015, Nov 2015 – Jan 2016; resort Jan 2016). Months are listed when their volume was under 75% of the same month a year later.

**Why:** In those months, last year's volume is far below the following year (city July 2015: 15%), which points to incomplete source data rather than real demand. Comparisons against them would show growth of 50–500% that never happened. A written list with the evidence states plainly what is known and why.

**Considered:** A formula applied automatically (would also flag real demand drops, which a pace report must show); dropping these comparisons (hides the issue instead of documenting it). Real growth and missing data cannot be fully separated here; the list is a documented judgment.


## 036 – Market segments: rate tier and price sensitivity (2026-12-04)

**Decision:** The seed `market_segments` labels each segment. Online TA and Direct are full (public) rates; Offline TA/TO and Groups are discounted rates that can be closed when demand is high; Corporate and Aviation are negotiated contract rates and inelastic; Complementary and Undefined take no rate decisions. A test fails if any segment in the data is missing from the seed.

**Why:** The price recommendation needs to know which rates Littlewood's rule can close and which guests do not respond to price. Business travellers and airline crews travel regardless of price, so cutting rates for them only loses revenue. Groups stay price-sensitive: hotels often accept lower group rates to win F&B and ancillary revenue.

**Considered:** Treating Groups as negotiated. In practice there is overlap: recurring groups such as touring orchestras at a 3-star hotel travel on multi-year contracts (not closable at short notice), but are budget-driven and price-sensitive at renegotiation. The data cannot separate them, so Groups stay discounted and elastic; contract renegotiation is the use case for the planned group displacement analysis.


## 037 – Sell-out probabilities reported as measured, not re-tuned on the test period (2026-12-04)

**Decision:** The probabilities in `rpt_price_signals` are used as computed from the calibration period. Their accuracy on 2017 is reported, not corrected. Raise sizes in the recommendation scale with the probability instead of treating all compression nights alike. All thresholds are dbt vars (`compression_occupancy`, `compression_probability`, band and momentum settings).

**Why:** Adjusting the probabilities with 2017 outcomes and then grading on 2017 would be leakage. The check shows the ranking is reliable everywhere and close-in resort probabilities are well calibrated; city probabilities run low because 2017 demand outgrew the history. The existing safeguards already fit this: far-out moves capped, no early cuts for the city.

**Considered:** Re-calibrating on 2017 (leakage); a longer calibration window (not available in this dataset; possible in Track B).


## 038 – Sell-out probability from unconstrained demand (2026-12-04)

**Decision:** The chance of a compression night is computed from unconstrained demand (rooms on the books + expected pickup, not capped at capacity), with bias, spread and measured errors taken on that same quantity. On arrival day it is simply whether the rooms on the books reach the threshold. The capped forecast is kept for occupancy and demand bands.

**Why:** A hotel can sell at most its capacity, but demand can exceed it. With the capped forecast, a sold-out night and a nearly full one looked identical (probabilities stuck at 85%). Errors must be measured on the quantity they are added to: mixing capped errors with uncapped demand made far-out probabilities overconfident (0.94 predicted, 0.68 actual). On arrival day nothing is left to forecast, and the spread calculation becomes numerically unstable.

**Considered:** Keeping the capped forecast (hides demand at the top); unconstrained demand with the existing capped errors (tested, overconfident).

## 039 – Momentum judged against what was possible (2026-12-04)

**Decision:** "Selling faster/slower than usual" compares the last 7 days' pickup with the usual pickup for that weekday and distance, capped at the rooms that were still free 7 days earlier.

**Why:** A nearly full hotel cannot pick up 20 rooms in a week with 5 left. Without the cap, momentum marked exactly the strongest nights as "slower", shrinking raises where they matter most. Remaining "slower" labels on full nights reflect bookings arriving earlier in 2017; the matrix still raises on them, by a smaller step.

**Considered:** Dropping momentum on compression nights (loses a real signal when a full night stops selling).

## 040 – Model frozen before the backtest (2026-12-04)

**Decision:** The pricing model (calibration, signals, recommendation) is frozen and tagged in Git (`model-freeze-backtest`) before the 2017 backtest is run. Backtest results are reported as they come out; further improvements go to Track B, tested on data the model has never seen.

**Why:** Every look at the test period followed by a change turns that period into training data (test-set overfitting, a quieter form of leakage). Two changes were made after looking at 2017 results, both to fix logic errors (capacity cap hiding demand; mismatched error definition), not to improve scores. Freezing and tagging proves no further tuning happened.

**Considered:** Continuing to refine on 2017 (results would no longer be trustworthy). Known limitation left in place: the reason text pairs capped occupancy with a demand-based probability.

**Correction (2026-12-06):** The tag `model-freeze-backtest` was created before the final model files were committed and points to an earlier commit (dd48880). The final frozen model is in commit 24570ae, made before the backtest was run, and is tagged `model-freeze-backtest-final`. The three model files have not changed since (verified with `git diff` against that tag). The original tag is kept, not moved, because it was already published.


## 041 – Challenger: forecast plus a bookings-on-hand safety net (2026-12-06)

**Decision:** Alongside the frozen model (champion), a challenger is graded on the same 2017 decisions. It changes one thing: once rooms on the books reach what a normal night of that month ends at (capped at 80%; 80% where no reliable norm exists), the recommendation becomes at least +5% and can no longer be a cut. Otherwise it is identical to the champion.

**Why:** The champion missed sold-out resort nights in peak season, where its seasonal bands left no room for "strong". The principle behind the safety net holds for any hotel and year: once you have secured what a normal night achieves, you have little to lose by raising. +5% keeps it modest when the reason for strong demand is unknown. Results: missed sold-out nights 30 days out fell from 41 to 11 (resort) and 16 to 5 (city), while the forecast's early first raise was kept.

**Considered:** Changing the frozen model (would break the freeze, decision 040); the naive rule alone (reliable but late, covering about half the rooms); larger safety-net raises (greedy when the cause of extra demand is unknown). Caveat: proposed after seeing 2017 results, so its 2017 score is not a clean out-of-sample test; validation belongs to Track B.

## 042 – Improvements carried into Track B (2026-12-06)

**Decision:** The following are not applied to the frozen Track A model; they become the starting design for Track B, tested on data no model has seen:
1. **Safety net built in:** the champion and challenger merge into one design.
2. **Hysteresis:** a price direction only reverses when the new signal is clear or has held for several days, to stop flip-flopping (44% of resort nights stable vs. 88% for the city).
3. **Peak-season bands:** absolute thresholds when a month's normal occupancy is near full, since a relative "+10 points" band cannot occur there.
4. **Consistent reason text:** show demand-based occupancy next to the demand-based sell-out probability, to avoid statements like "98% full, 56% chance of selling out".
5. **Close-in cuts at the resort:** check why the naive rule did better in the last week (likely its cut rule for nights under 50% booked).
6. **Longer horizon:** decisions beyond 90 days, since first raises clustered near the 90-day limit.
7. **Competitor rates:** a comp-set rate feed (simulated in Track B, licensed data for real clients) as an input to recommendations.

**Why:** Each item comes from the 2017 backtest. Fixing them on 2017 and grading on 2017 again would be test-set overfitting; Track B gives a clean test.

**Considered:** Iterating on Track A until all issues are gone (results would no longer be trustworthy).


## 043 – Overbooking re-learned monthly, cautious end of the plateau (2026-12-07)

**Decision:** Alongside the fixed overbooking level (decision 033), a challenger re-learns the level each month from the previous 6 months of nearly full nights that had already happened (window ending 8 days before the month), and picks the lowest level within 0.5 room rates of the best net value. With fewer than 20 nights to learn from, it does not overbook. Enforced by `assert_rolling_window_before_decisions`.

**Why:** The fixed city level failed out of sample (−176 room rates, 611 walks) because late cancellations fell steadily from 2015–16 to 2017. Diagnostics ruled out block releases as the cause. Re-learning monthly accounted for about 80% of the city's recovery (to +612); the cautious choice for the rest, halving walks again. On a flat value curve, choosing fewer walks protects costs the 2.25× does not fully capture (reviews, regulars) and the uncertainty of where the peak really is.

**Considered:** Keeping the fixed level (failed for the city); rule level with re-learning (better, but more walks); a longer window (slower to react). For the resort, whose behaviour was stable, both changes cost value (+195 fixed vs +143), showing the right setting depends on the hotel. Caveat: designed after seeing 2017 results.

## 044 – Overbooking improvements carried into Track B (2026-12-07)

**Decision:** Not applied to Track A; the starting design for Track B:
1. **Measure stability, then choose the setting:** compare recent shrinkage with the longer history; stable hotels get a long window and the rule level, shifting ones a short window and the cautious choice.
2. **Forecast shrinkage from the bookings on hand:** refundable vs non-refundable, channel, segment and lead time, instead of a night-level average, so the level reacts to what is actually booked.
3. **Treat planned releases separately:** group blocks with known cutoff dates are not random shrinkage.
4. **Per weekday and season** where the data supports it.
5. **Value guaranteed no-shows correctly:** their revenue is kept, so refilling their room earns twice.

**Why:** Each comes from the 2017 overbooking backtest; fixing them on 2017 and grading on 2017 again would be test-set overfitting.

**Considered:** Further iterations on Track A (results no longer trustworthy).


## 045 – Dashboard architecture: dashboard layer, prod target, live connection (2026-12-07)

**Decision:** Data Studio (formerly Looker Studio) reads only from `prod_dashboard`: one small `dash_` table per dashboard page, built by dbt with `--target prod` into separate `prod_` datasets. Development stays in `dbt_dev_*` and can never affect what viewers see. Each page uses a live BigQuery data source with owner's credentials and Data Studio's 12-hour cache. Dashboard tables hold only additive columns (rooms, revenue); ratios (occupancy, ADR, RevPAR) are calculated in Data Studio as sums first, then divide.

**Why:** All logic stays in dbt, where it is tested; the BI tool only displays. Small tables keep page loads fast and cheap: a few MB per load against BigQuery's free monthly terabyte. Storing ratios would invite averaging them across rows, which gives wrong results.

**Considered:** Data Studio extracts (no BigQuery queries per view, but a second data source to maintain per page and fields that do not carry over; rejected as complexity without real benefit at these table sizes); a hard BigQuery daily query quota (not adjustable for this account; the €5 budget alert, caching and small tables remain the safeguards); connecting reports to reporting or marts tables directly (logic and filters would move into the BI tool).

## 046 – Year-on-year comparisons on matched nights only (2026-12-07)

**Decision:** `dash_performance` carries this year's rooms and revenue twice: all complete nights (headline KPIs) and `_cmp` columns limited to nights with a reliable last year (decision 035). "vs last year" KPIs compare `_cmp` with `_stly`, so both sides cover exactly the same nights, using the same-weekday night 364 days earlier. Data Studio's built-in period comparison is not used.

**Why:** Summed over a period, all of this year's nights against only last year's reliable nights compares different sets of nights. The effect is large for the city: 154 of its 429 otherwise comparable nights (36%) fall on flagged months; 7% for the resort. Comparable nights: city 61 in 2016 (30 Aug – 29 Oct) and 214 in 2017 (30 Jan – 31 Aug); resort 184 and 214. The built-in comparison uses calendar dates (365 days, mismatched weekdays) and ignores reliability flags.

**Considered:** Comparing per night and averaging the changes (wrong for any period longer than a night); filtering the whole dashboard to comparable nights (headline KPIs would lose the nights without a last year).

## 047 – Pickup and pace page: weekly Monday snapshots (2026-12-13)

**Decision:** The dashboard's pickup and pace page shows the hotel as it looked on a chosen Monday ("as of" date), for the 90 nights ahead. Only Mondays are offered. The default is 5 June 2017, the latest Monday with an almost complete 90-night view (87 nights; the data ends 31 August 2017).

**Why:** A weekly snapshot is how revenue meetings usually work, and it keeps the table small (about 20,600 rows instead of one row per day). Pickup is measured over the 7 days before each Monday, so "picked up since last Monday" lines up with the snapshot.

**Details:**
- The four summary figures cover the next 30 nights only (the decision window); the charts cover all 90.
- Last year's figures are shown only for reliable nights (decision 035); missing nights appear as gaps, not zeros.
- Line charts use a zero baseline for room counts so differences are not exaggerated.

## 048 – Cancellations page: guest cancellations kept apart from releases (2026-12-13)

**Decision:** The cancellations page separates five outcomes: stays, guest cancellations, block releases, released holds and no-shows. The headline cancellation rate counts guest cancellations only.

**Why:** In this dataset about a third of "cancelled" bookings are rooms that groups or tour operators handed back unsold. Counting them as guest cancellations would raise the city hotel's rate from 24% to about 41%. Releases are a contract and allotment question; guest cancellations are what overbooking has to absorb (page 6).

**Details:** Cancellation timing uses the same bands as lead time. Late guest cancellations are those made 7 days or less before arrival, matching the overbooking model. Rate outliers (2 bookings) are left out of revenue. A test checks that every booking appears exactly once and that the outcomes add up.

## 049 – Channels page: net revenue by stay month, capacity grid (2026-12-13)

**Decision:** The channels page is built on rpt_netrevpar_by_channel: revenue by stay month (the night it is earned), stays only, commission from the assumed rates in channel_commissions. dash_channels gives every segment a row in every complete month, each carrying the hotel's full monthly capacity, and RevPAR is calculated as revenue / (capacity / number of segments).

**Why:** Capacity belongs to the hotel and month, not to a segment. Adding it up across segment rows would divide RevPAR several times over. With the grid, one formula is correct for the whole hotel, for a single segment and for any month. Check: city gross RevPAR from this table is about €80, matching the performance page.

**Note:** Commission rates are assumptions (the dataset has none). Net figures show the direction of the difference between sources, not exact contract values.

## 050 – Direct and Corporate no longer at 0% distribution cost (2026-12-14)

**Decision:** The channel_commissions seed now charges 3% for Direct and 3% for Corporate (both previously 0%). This revises the original seed values, which were set when channel_commissions was created and not recorded as a decision until now. Full list of assumed rates: Online TA 17%, Offline TA/TO 15%, Groups 5%, Direct 3%, Corporate 3%, Aviation, Complementary and Undefined 0%.

**Why:** Neither source is free. Direct bookings carry booking-engine and card fees, typically a few euros per booking, roughly 1.5–3% of a stay's value. Corporate bookings usually come through travel management companies and the GDS, which charge a fee per booking; negotiated corporate rates are often non-commissionable, so no 10% agent commission is added. A percentage keeps the model simple; a flat fee per booking would need booking counts per segment in rpt_netrevpar_by_channel.

**Effect:** Net ADR for Direct falls by about €4 (city €120 → about €116), still clearly above Online TA (€97). The ranking of segments does not change. All rates remain assumptions; the dataset holds no commission data.

## 051 – Forecast and pricing page: one "as of" Monday on top, whole test period below (2026-12-15)

**Decision:** The top half shows one Monday (Mondays from 2 Jan 2017, when price recommendations start): forecast vs actual and the recommended price change for the 90 nights ahead. The bottom half shows the whole test period: forecast error by days before arrival (stays from 1 Jul 2016) and missed raises by distance for model, naive rule and challenger (daily decisions from 1 Jan 2017). The "as of" drop-down is grouped with the top half only, so it does not filter the bottom charts.

**Why:** One Monday shows how the tools behave on a real decision day; the whole period shows how good they are. Forecast and last-year errors are compared on the same nights only (nights with a reliable last-year figure). Missed raises are shown as shares of decisions, not counts, because each night is re-decided every day before arrival.

## 052 – Overbooking page: one table with night and level rows (2026-12-15)

**Decision:** dash_overbooking holds two row types: 'night' (shrinkage per complete night, and for nearly full 2017 nights the value of the fixed, rolling rule and rolling cautious levels) and 'level' (the overbooking curve, levels 0–30). Each chart filters on row_type.

**Why:** One data source lets the hotel selector filter every chart on the page. The value per night uses the same logic as rpt_overbooking (rooms filled minus 2.25 × walks, in room rates). Check: the table reproduces the earlier results exactly (city −176 / +473 / +612, resort +195 / +177 / +143).

## 053 – What this dataset cannot answer (2026-12-16)

**Decision:** Three questions central to revenue management are left out of the analysis and named as limits rather than estimated: competitor and market context, price elasticity, and total revenue and profit.

**Why:**
- **Competitor and market context.** The data holds two hotels and nothing about their competitors: no rate shops, no market occupancy, no STR-style indices (MPI, ARI, RGI). A rising RevPAR can therefore not be told apart from a rising market. Every "better than last year" on the dashboard is an internal comparison only.
- **Price elasticity and lost demand.** The data records bookings that were made, not guests who saw a price and left (no denials, regrets or website searches). The effect of a price change on demand cannot be measured, so the pricing rules use demand bands and forecast signals rather than an estimated price-response curve. Their quality is judged by the backtest, not by elasticity.
- **Total revenue and profit.** Only room revenue is recorded: no food and beverage, spa, parking or meeting-room spend, and no costs. This matters most for business that looks weak on rooms alone. Groups, tour operators and corporate or MICE contracts are often accepted at low room rates or with little or no commission because the hotel expects F&B and event spend in return. In this project such segments can look unprofitable (low net ADR, high releases) when their total contribution may be positive. The meal-plan field shows whether meals were booked, not what was spent. TRevPAR, GOPPAR and a full displacement analysis including ancillary spend are therefore out of reach.

**Consequence:** Segment and group conclusions are stated in room-revenue terms only. Track B (Apaleo demo properties) is the place to add rate shopping and ancillary revenue where the systems provide them.

## 054 – Stay patterns page: room-night mix, upgrade proxy (2026-12-19)

**Decision:** dash_stay_patterns holds 'night' rows (from rpt_daily_performance) and 'mix' rows (stayed room nights by segment, customer type, room types and length-of-stay band). Weekend means Friday and Saturday nights, as on the performance page. Length of stay and room moves are counted per arrival, not per night. An upgrade is a move to a room type with a higher average nightly rate at that hotel.

**Why:** The dataset labels room types with letters and does not say which is better, so the average rate is used as a proxy for category. It may rank a larger room above a better one. Check: room nights and ADR in the two row types match exactly (city 134,899 at €106.5, resort 119,375 at €96.5).

## 055 – Room-type demand index from estimated inventory (2026-12-21)

**Decision:** Room types are compared by a demand index: each type's share of stayed room nights divided by its share of rooms. Rooms per type are estimated as the most rooms of that type occupied on any single night (assigned room type, complete nights).

**Why:** A type's share of room nights mostly reflects how many rooms it has, so raw shares favour the largest category. The dataset has no inventory per type. The busiest night per type is a lower bound for its room count; the hotel's single fullest night is not used, because types that were not full that night would be undercounted.

**Limits:** Room types are anonymous codes, and booked and assigned codes differ. The estimated inventories add up to more than the assumed capacity (see the check under decision 024), so they may be inflated; the index shows the direction of demand by type, not exact values.

**Result:** In both hotels the main room types sell above their size (city D and A, index about 1.1; resort D, A and E, 1.05–1.11), while premium and special types sell well below it (index 0.4–0.9; assigned-only types city K and resort I about 0.23). Premium types still earn more per room despite lower occupancy (e.g. resort C and G about €110 per room per night vs about €60 for A, a rough estimate). Spare premium inventory explains the high upgrade rates and is a candidate for paid upgrades.