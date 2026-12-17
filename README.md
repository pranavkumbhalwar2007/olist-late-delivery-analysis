# Olist E-Commerce: Late Delivery and Customer Reviews

> Independent analysis of the public Olist dataset (Kaggle). Not affiliated with Olist.

**Tools:** MySQL 8 (CTEs, window functions) · Excel (pivot tables, SUMIFS/COUNTIFS) · Power BI (DAX, 3-page report)

## Business question
How much does late delivery hurt customer reviews, where does the delay come from, and what should the platform change?

## Key findings
| # | Finding | Numbers |
|---|---------|---------|
| 1 | Late delivery hurts reviews badly | Avg review 4.29 (on-time) vs 2.27 (late), and 1.70 when 7+ days late |
| 2 | Most late orders get a 1-star review | 1-star: 53.8% of late orders vs 6.6% of on-time orders |
| 3 | Delay is system-wide, not a few bad sellers | 6.8% of orders are late (6,534 of 96,470). Top 20 sellers account for only 24.6% of late orders |
| 4 | Delay happens mostly in carrier transit | Late orders lose about 3 extra days at the seller and about 20 extra days in transit (about 87% of the extra delay) |
| 5 | The delivery promise is too short in 9 states | AL, SE, CE, MA, RJ, BA, PB, PA, RN have an estimate shorter than their p90 delivery time. These states account for 38.75% of all late orders |

## Recommendation
Extend the delivery estimate by about 2-3 days in **RJ, BA and CE first** (largest order volumes with a positive gap: RJ 12,350 orders, +2.0 days; BA 3,256, +1.9; CE 1,279, +3.0). AL, SE and MA have larger gaps but much smaller volumes. Do not shorten the estimate in other states without checking the effect on conversion.

## Dashboard
| Overview | Delivery & Reviews | State Performance |
|---|---|---|
| ![Overview](page1_overview.png) | ![Delivery](page2_delivery.png) | ![State](page3_state.png) |

## Method
- **Late** = `DATEDIFF(delivered, estimated) > 0`, in whole days.
- **Scope:** delivered orders that have a delivery date (96,470 orders). There are 96,478 delivered orders in total; 8 of them have no delivery date and are excluded.
- **Revenue** = sum of item price in Brazilian real (R$). Freight is excluded.
- **Order Status chart** on the Overview page counts all 99,441 orders (delivered, shipped, canceled, unavailable, other). All other pages use only the 96,470 delivered orders with a delivery date.
- **Seller IDs** are anonymised in the dataset, so no seller names are shown.
- **Reviews:** where an order has more than one review, the latest one is used in the Power BI report.
- **p90 gap** = 90th percentile of actual delivery days minus the average promised days, per state (states with 100+ orders). MySQL has no percentile function, so it is computed with `ROW_NUMBER()` and `COUNT() OVER`.
- **Cross-check:** SQL results were checked in Excel (pivot table and COUNTIFS). Example: SP has 40,494 orders, 1,820 late, 4.49% late rate, in both.

## Data model and DAX
Power BI imports the views from `queries.sql` (Part 9). The main fact view `v_sales_items` has one row per order item, so measures count distinct orders to avoid double counting.
- `Late %` = late distinct orders / all distinct orders; `On-Time %` = 1 - `Late %`.
- `Avg Review Score` uses `AVERAGEX` over distinct orders, so multi-item orders are counted once.
- `Review On-time` / `Review Late` = `Avg Review Score` filtered with `CALCULATE` on the late flag.
- `Late % (100+)` returns a value only for groups with 100+ orders. It is used with Top N filters so small states do not reach the top by chance.
- `Promise Group` (calculated column) splits states into "Promise too short (9 states)" and "Other states", based on the p90 gap view. The state list is hard-coded.
- The p90 delivery time is calculated in SQL (`v_state_p90_gap`), not in DAX.

## Limitations
- **The p90 recommendation is rough.** Even at p90, 10% of orders would still be late. The average promise is compared against p90, so small gaps (for example RN at +0.1 days) are not reliable.
- **No conversion data.** The dataset cannot show whether a longer estimate would reduce orders.
- **Delay is not the only cause of bad reviews.** About 63% of all 1-star reviews come from on-time orders.
- **Payment type** is the order's first payment only (`payment_sequential = 1`).
- **Monthly late % trend** excludes months with fewer than 100 orders, and the Nov 2017 and Mar 2018 peaks are not explained by this data.
- **Last months of the data** show lower delivery times partly because orders that took long were not yet delivered when the data ends. This is not evidence of improvement.
- **Slicers on the State Performance page** filter the order-level visuals only. The p90 gap visuals come from a separate view and do not respond to slicers.
- Most-late-orders states are not necessarily the worst states: SP has the most late orders (1,820) but a below-average late rate (4.5%).

## Repository
```
├── queries.sql          # table setup, 8 analysis queries, views used by Power BI
├── olist_excel_analysis.xlsx   # order-level data, COUNTIFS cross-check, pivot by state (download to open)
├── page1_overview.png   # dashboard screenshots
├── page2_delivery.png
└── page3_state.png
```

## How to run
1. Download the dataset from Kaggle (Olist Brazilian E-Commerce, 8 CSV files; the geolocation file is not used).
2. In MySQL run `SET GLOBAL local_infile = 1;`, change the file paths in `queries.sql` (Part 0), and run it top to bottom. The CSV dates are in DD-MM-YYYY format, so they are loaded as text first and converted with `STR_TO_DATE`.
3. In Power BI Desktop, connect to your `olist_project` MySQL database and import the views from Part 9 of `queries.sql`.

## Author
Pranav Kumbhalwar · [LinkedIn](https://www.linkedin.com/in/pranav-kumbhalwar-937aaa3b1) · [GitHub](https://github.com/pranavkumbhalwar2007)
