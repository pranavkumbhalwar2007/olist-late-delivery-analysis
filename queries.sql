-- ============================================================
-- Olist E-commerce: Delivery Delay Analysis
-- Business question: How much does late delivery hurt review scores,
-- where does the delay come from, and what should Olist change?
-- Database: MySQL | Schema: olist_project
-- ============================================================


-- ============================================================
-- PART 0: SETUP (tables + data load)
-- Replace the file path with your own folder. Use / not \ in the path.
-- Run once:  SET GLOBAL local_infile = 1;
-- ============================================================

CREATE DATABASE IF NOT EXISTS olist_project;
USE olist_project;

-- orders: loaded into a text staging table first, then converted.
-- Source CSV dates are DD-MM-YYYY HH:MM, so STR_TO_DATE is needed.
CREATE TABLE orders_raw (
  order_id VARCHAR(50),
  customer_id VARCHAR(50),
  order_status VARCHAR(20),
  order_purchase_timestamp VARCHAR(30),
  order_approved_at VARCHAR(30),
  order_delivered_carrier_date VARCHAR(30),
  order_delivered_customer_date VARCHAR(30),
  order_estimated_delivery_date VARCHAR(30)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_orders_dataset.csv'
INTO TABLE orders_raw
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

CREATE TABLE orders (
  order_id VARCHAR(50) PRIMARY KEY,
  customer_id VARCHAR(50),
  order_status VARCHAR(20),
  order_purchase_timestamp DATETIME NULL,
  order_approved_at DATETIME NULL,
  order_delivered_carrier_date DATETIME NULL,
  order_delivered_customer_date DATETIME NULL,
  order_estimated_delivery_date DATETIME NULL
);

INSERT INTO orders
SELECT order_id, customer_id, order_status,
  STR_TO_DATE(NULLIF(TRIM(order_purchase_timestamp), ''), '%d-%m-%Y %H:%i'),
  STR_TO_DATE(NULLIF(TRIM(order_approved_at), ''), '%d-%m-%Y %H:%i'),
  STR_TO_DATE(NULLIF(TRIM(order_delivered_carrier_date), ''), '%d-%m-%Y %H:%i'),
  STR_TO_DATE(NULLIF(TRIM(order_delivered_customer_date), ''), '%d-%m-%Y %H:%i'),
  STR_TO_DATE(NULLIF(TRIM(order_estimated_delivery_date), ''), '%d-%m-%Y %H:%i')
FROM orders_raw;

-- order_reviews (review comment columns skipped)
CREATE TABLE reviews_raw (
  review_id VARCHAR(50),
  order_id VARCHAR(50),
  review_score VARCHAR(10),
  review_creation_date VARCHAR(30),
  review_answer_timestamp VARCHAR(30)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_order_reviews_dataset.csv'
INTO TABLE reviews_raw
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(review_id, order_id, review_score, @skip_title, @skip_message,
 review_creation_date, review_answer_timestamp);

CREATE TABLE order_reviews (
  review_id VARCHAR(50),
  order_id VARCHAR(50),
  review_score INT,
  review_creation_date DATETIME NULL,
  review_answer_timestamp DATETIME NULL
);

INSERT INTO order_reviews
SELECT review_id, order_id, CAST(review_score AS UNSIGNED),
  STR_TO_DATE(NULLIF(TRIM(review_creation_date), ''), '%d-%m-%Y %H:%i'),
  STR_TO_DATE(NULLIF(TRIM(review_answer_timestamp), ''), '%d-%m-%Y %H:%i')
FROM reviews_raw
WHERE review_score REGEXP '^[1-5]$';

-- order_items (shipping_limit_date skipped, not needed)
CREATE TABLE order_items (
  order_id VARCHAR(50),
  order_item_id INT,
  product_id VARCHAR(50),
  seller_id VARCHAR(50),
  price DECIMAL(10,2),
  freight_value DECIMAL(10,2)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_order_items_dataset.csv'
INTO TABLE order_items
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(order_id, order_item_id, product_id, seller_id, @skip_date, price, freight_value);

-- sellers
CREATE TABLE sellers (
  seller_id VARCHAR(50),
  seller_zip_code_prefix INT,
  seller_city VARCHAR(100),
  seller_state VARCHAR(5)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_sellers_dataset.csv'
INTO TABLE sellers
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- customers
CREATE TABLE customers (
  customer_id VARCHAR(50),
  customer_unique_id VARCHAR(50),
  customer_zip_code_prefix INT,
  customer_city VARCHAR(100),
  customer_state VARCHAR(5)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_customers_dataset.csv'
INTO TABLE customers
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- order_payments (used for payment type in the Power BI report)
CREATE TABLE order_payments (
  order_id VARCHAR(50),
  payment_sequential INT,
  payment_type VARCHAR(30),
  payment_installments INT,
  payment_value DECIMAL(10,2)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_order_payments_dataset.csv'
INTO TABLE order_payments
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- products (only the category column is needed)
CREATE TABLE products (
  product_id VARCHAR(50),
  product_category_name VARCHAR(100)
);

LOAD DATA LOCAL INFILE 'C:/path/to/olist_products_dataset.csv'
INTO TABLE products
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(product_id, product_category_name, @s1, @s2, @s3, @s4, @s5, @s6, @s7);

-- category_translation (Portuguese -> English category names)
-- The source CSV starts with a hidden BOM character; if the first column
-- does not match in joins, remove the BOM from the file or TRIM it after loading.
CREATE TABLE category_translation (
  product_category_name VARCHAR(100),
  product_category_name_english VARCHAR(100)
);

LOAD DATA LOCAL INFILE 'C:/path/to/product_category_name_translation.csv'
INTO TABLE category_translation
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- Row count checks: orders 99441, order_reviews ~99222, order_items 112650,
-- sellers 3095, customers 99441, order_payments 103886, products 32951.


-- ============================================================
-- Q1: Average review score by delivery delay bucket
-- Finding: on-time 4.29 -> 7+ days late 1.70
-- ============================================================
WITH delivery AS (
  SELECT
    order_id,
    DATEDIFF(order_delivered_customer_date,
             order_estimated_delivery_date) AS delay_days
  FROM orders
  WHERE order_status = 'delivered'
    AND order_delivered_customer_date IS NOT NULL
),
review_per_order AS (
  -- some orders have more than one review; average them to avoid double counting
  SELECT order_id, AVG(review_score) AS review_score
  FROM order_reviews
  GROUP BY order_id
)
SELECT
  CASE WHEN d.delay_days <= 0 THEN '1. On-time'
       WHEN d.delay_days <= 3 THEN '2. 1-3 days late'
       WHEN d.delay_days <= 7 THEN '3. 4-7 days late'
       ELSE '4. 7+ days late' END AS delay_bucket,
  COUNT(*) AS orders,
  ROUND(AVG(r.review_score), 2) AS avg_review
FROM delivery d
JOIN review_per_order r ON r.order_id = d.order_id
GROUP BY delay_bucket
ORDER BY delay_bucket;


-- ============================================================
-- Q2: Sellers with the highest late-delivery rate (min 30 orders)
-- Finding: top sellers have 18-32% late rate, but the sample sizes are small
-- ============================================================
WITH delivery AS (
  SELECT order_id,
         DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) AS delay_days
  FROM orders
  WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
),
review_per_order AS (
  SELECT order_id, AVG(review_score) AS review_score
  FROM order_reviews
  GROUP BY order_id
),
seller_orders AS (
  -- one row per (seller, order) so multi-item orders are not double counted
  SELECT DISTINCT seller_id, order_id
  FROM order_items
)
SELECT so.seller_id, s.seller_state,
       COUNT(*) AS orders,
       SUM(d.delay_days > 0) AS late_orders,
       ROUND(100 * SUM(d.delay_days > 0) / COUNT(*), 1) AS late_pct,
       ROUND(AVG(r.review_score), 2) AS avg_review
FROM seller_orders so
JOIN delivery d ON d.order_id = so.order_id
JOIN review_per_order r ON r.order_id = so.order_id
JOIN sellers s ON s.seller_id = so.seller_id
GROUP BY so.seller_id, s.seller_state
HAVING COUNT(*) >= 30
ORDER BY late_pct DESC
LIMIT 15;


-- ============================================================
-- Q3: Are late orders concentrated in a few sellers?
-- Window functions: RANK and running total
-- Finding: top 20 sellers account for only ~24.6% of late orders
--          -> the problem is system-wide, not a few bad sellers
-- ============================================================
WITH delivery AS (
  SELECT order_id,
         DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) AS delay_days
  FROM orders
  WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
),
seller_orders AS (
  SELECT DISTINCT seller_id, order_id FROM order_items
),
seller_late AS (
  SELECT so.seller_id,
         COUNT(*) AS orders,
         SUM(d.delay_days > 0) AS late_orders
  FROM seller_orders so
  JOIN delivery d ON d.order_id = so.order_id
  GROUP BY so.seller_id
  HAVING SUM(d.delay_days > 0) > 0
)
SELECT seller_id, orders, late_orders,
       RANK() OVER (ORDER BY late_orders DESC) AS late_rank,
       ROUND(100 * SUM(late_orders) OVER (ORDER BY late_orders DESC, seller_id)
                 / SUM(late_orders) OVER (), 1) AS cum_pct_of_late
FROM seller_late
ORDER BY late_orders DESC
LIMIT 20;


-- ============================================================
-- Q4: Where does the delay happen: seller handling or carrier transit?
-- Finding: late orders add ~3 days at the seller but ~20 days in transit
-- ============================================================
SELECT
  CASE WHEN DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) > 0
       THEN 'Late' ELSE 'On-time' END AS delivery_status,
  COUNT(*) AS orders,
  ROUND(AVG(TIMESTAMPDIFF(HOUR, order_purchase_timestamp, order_delivered_carrier_date)) / 24, 1) AS avg_handling_days,
  ROUND(AVG(TIMESTAMPDIFF(HOUR, order_delivered_carrier_date, order_delivered_customer_date)) / 24, 1) AS avg_transit_days
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NOT NULL
  AND order_delivered_carrier_date IS NOT NULL
GROUP BY delivery_status;


-- ============================================================
-- Q5: Late % and transit time by customer state
-- Finding: north-east states (AL, MA, SE, PI, CE) have the highest late %
-- ============================================================
WITH review_per_order AS (
  SELECT order_id, AVG(review_score) AS review_score
  FROM order_reviews
  GROUP BY order_id
)
SELECT c.customer_state,
       COUNT(*) AS orders,
       ROUND(100 * SUM(DATEDIFF(o.order_delivered_customer_date,
                                o.order_estimated_delivery_date) > 0) / COUNT(*), 1) AS late_pct,
       ROUND(AVG(TIMESTAMPDIFF(HOUR, o.order_delivered_carrier_date,
                               o.order_delivered_customer_date)) / 24, 1) AS avg_transit_days,
       ROUND(AVG(r.review_score), 2) AS avg_review
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
JOIN review_per_order r ON r.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_delivered_carrier_date IS NOT NULL
GROUP BY c.customer_state
HAVING COUNT(*) >= 100
ORDER BY late_pct DESC;


-- ============================================================
-- Q6: Promised vs actual delivery days by state (buffer analysis)
-- Finding: tight buffers (AL, MA, SE) have the highest late %, but RJ is
--          late far more often than its buffer alone would suggest
-- ============================================================
SELECT c.customer_state,
       COUNT(*) AS orders,
       ROUND(AVG(DATEDIFF(o.order_estimated_delivery_date, o.order_purchase_timestamp)), 1) AS promised_days,
       ROUND(AVG(DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp)), 1) AS actual_days,
       ROUND(AVG(DATEDIFF(o.order_estimated_delivery_date, o.order_delivered_customer_date)), 1) AS buffer_days,
       ROUND(100 * SUM(DATEDIFF(o.order_delivered_customer_date,
                                o.order_estimated_delivery_date) > 0) / COUNT(*), 1) AS late_pct,
       RANK() OVER (ORDER BY AVG(DATEDIFF(o.order_estimated_delivery_date,
                                          o.order_delivered_customer_date))) AS tightest_rank
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
GROUP BY c.customer_state
HAVING COUNT(*) >= 100
ORDER BY buffer_days;


-- ============================================================
-- Q7: Delivery time variability (spread) by state
-- Finding: RJ and ES have a wider spread than SP, MG, PR -> less predictable
-- ============================================================
SELECT c.customer_state,
       COUNT(*) AS orders,
       ROUND(AVG(DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp)), 1) AS avg_days,
       ROUND(STDDEV(DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp)), 1) AS spread_days,
       ROUND(100 * SUM(DATEDIFF(o.order_delivered_customer_date,
                                o.order_estimated_delivery_date) > 0) / COUNT(*), 1) AS late_pct
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
GROUP BY c.customer_state
HAVING COUNT(*) >= 100
ORDER BY spread_days DESC;


-- ============================================================
-- Q8: 90th percentile actual delivery days vs promised, by state
-- MySQL has no percentile function, so ROW_NUMBER + COUNT OVER is used.
-- Finding: 9 states (AL, SE, CE, MA, RJ, BA, PB, PA, RN) have a positive gap,
--          meaning the promise is too short for 90% of orders.
-- Recommendation: extend the estimate in those states; do not shorten elsewhere
--                 without checking the effect on conversion.
-- ============================================================
WITH d AS (
  SELECT c.customer_state,
         DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp) AS actual_days,
         DATEDIFF(o.order_estimated_delivery_date, o.order_purchase_timestamp) AS promised_days
  FROM orders o
  JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.order_status = 'delivered'
    AND o.order_delivered_customer_date IS NOT NULL
),
ranked AS (
  SELECT customer_state, actual_days, promised_days,
         ROW_NUMBER() OVER (PARTITION BY customer_state ORDER BY actual_days) AS rn,
         COUNT(*) OVER (PARTITION BY customer_state) AS cnt
  FROM d
)
SELECT customer_state,
       MAX(cnt) AS orders,
       ROUND(AVG(promised_days), 1) AS avg_promised,
       MAX(CASE WHEN rn = CEIL(0.9 * cnt) THEN actual_days END) AS p90_actual_days,
       ROUND(MAX(CASE WHEN rn = CEIL(0.9 * cnt) THEN actual_days END) - AVG(promised_days), 1) AS gap_days
FROM ranked
GROUP BY customer_state
HAVING MAX(cnt) >= 100
ORDER BY gap_days DESC;



-- ============================================================
-- PART 9: VIEWS USED BY THE POWER BI REPORT
-- Power BI (Import mode) connects to these views in olist_project.
-- Definitions used in all of them:
--   Late      = DATEDIFF(delivered, estimated) > 0 (whole days)
--   Analysed  = order_status = 'delivered' with a delivery date (96,470 orders)
--   Revenue   = SUM(order_items.price), freight excluded
--   Payment   = the order's first payment (payment_sequential = 1)
--   Review    = latest review per order
-- ============================================================

-- Delay bucket vs review (Page 2: Avg Review by Delivery Delay, Late Orders by Days Late)
CREATE OR REPLACE VIEW v_delay_vs_review AS
WITH delivery AS (
  SELECT order_id,
         DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) AS delay_days
  FROM orders
  WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
),
review_per_order AS (
  SELECT order_id, AVG(review_score) AS review_score
  FROM order_reviews
  GROUP BY order_id
)
SELECT
  CASE WHEN d.delay_days <= 0 THEN '1. On-time'
       WHEN d.delay_days <= 3 THEN '2. 1-3 days late'
       WHEN d.delay_days <= 7 THEN '3. 4-7 days late'
       ELSE '4. 7+ days late' END AS delay_bucket,
  COUNT(*) AS orders,
  ROUND(AVG(r.review_score), 2) AS avg_review
FROM delivery d
JOIN review_per_order r ON r.order_id = d.order_id
GROUP BY 1;


-- Seller handling vs carrier transit (Page 2: Where the Delay Happens)
-- Finding: late orders lose about 3 days at the seller and about 20 days in transit.
CREATE OR REPLACE VIEW v_handling_transit AS
SELECT CASE WHEN DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) > 0
            THEN 'Late' ELSE 'On-time' END AS delivery_status,
       COUNT(*) AS orders,
       ROUND(AVG(TIMESTAMPDIFF(HOUR, order_purchase_timestamp, order_delivered_carrier_date)) / 24, 1) AS avg_handling_days,
       ROUND(AVG(TIMESTAMPDIFF(HOUR, order_delivered_carrier_date, order_delivered_customer_date)) / 24, 1) AS avg_transit_days
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NOT NULL
  AND order_delivered_carrier_date IS NOT NULL
GROUP BY 1;


-- p90 delivery time vs promised, by state (Page 3: gap chart, priority table, promised vs actual)
-- Same logic as Q8, saved as a view.
CREATE OR REPLACE VIEW v_state_p90_gap AS
WITH d AS (
  SELECT c.customer_state,
         DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp) AS actual_days,
         DATEDIFF(o.order_estimated_delivery_date, o.order_purchase_timestamp) AS promised_days
  FROM orders o
  JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.order_status = 'delivered'
    AND o.order_delivered_customer_date IS NOT NULL
),
ranked AS (
  SELECT customer_state, actual_days, promised_days,
         ROW_NUMBER() OVER (PARTITION BY customer_state ORDER BY actual_days) AS rn,
         COUNT(*) OVER (PARTITION BY customer_state) AS cnt
  FROM d
)
SELECT customer_state,
       MAX(cnt) AS orders,
       ROUND(AVG(promised_days), 1) AS avg_promised,
       MAX(CASE WHEN rn = CEIL(0.9 * cnt) THEN actual_days END) AS p90_actual_days,
       ROUND(MAX(CASE WHEN rn = CEIL(0.9 * cnt) THEN actual_days END) - AVG(promised_days), 1) AS gap_days
FROM ranked
GROUP BY customer_state
HAVING MAX(cnt) >= 100;


-- Order status grouped (Page 1: Order Status Distribution)
-- Expected: delivered 96478, shipped 1107, canceled 625, unavailable 609, other 622
CREATE OR REPLACE VIEW v_order_status AS
SELECT CASE WHEN order_status IN ('delivered','shipped','canceled','unavailable')
            THEN order_status ELSE 'other' END AS order_status_group,
       COUNT(*) AS orders
FROM orders
GROUP BY 1;


-- Main fact view: one row per order item, delivered orders only (all Power BI measures use this)
-- Check: 96,470 orders, revenue 13,220,248.93, 6,534 late orders.
CREATE OR REPLACE VIEW v_sales_items AS
WITH latest_review AS (
  SELECT order_id, review_score FROM (
    SELECT order_id, review_score,
           ROW_NUMBER() OVER (PARTITION BY order_id
             ORDER BY review_creation_date DESC, review_answer_timestamp DESC, review_id) AS rn
    FROM order_reviews) x
  WHERE rn = 1)
SELECT oi.order_id, oi.order_item_id,
  DATE(o.order_purchase_timestamp) AS order_date,
  YEAR(o.order_purchase_timestamp) AS order_year,
  DATE_SUB(DATE(o.order_purchase_timestamp), INTERVAL DAYOFMONTH(o.order_purchase_timestamp) - 1 DAY) AS order_month,
  DAYOFWEEK(o.order_purchase_timestamp) AS weekday_num,
  DAYNAME(o.order_purchase_timestamp) AS weekday_name,
  c.customer_unique_id, c.customer_state, oi.seller_id,
  COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS category,
  COALESCE(pay.payment_type, 'unknown') AS payment_type,
  oi.price,
  CASE WHEN DATEDIFF(o.order_delivered_customer_date, o.order_estimated_delivery_date) > 0 THEN 1 ELSE 0 END AS is_late,
  lr.review_score,
  DATEDIFF(o.order_delivered_customer_date, o.order_purchase_timestamp) AS delivery_days
FROM order_items oi
JOIN orders o ON o.order_id = oi.order_id
JOIN customers c ON c.customer_id = o.customer_id
LEFT JOIN products p ON p.product_id = oi.product_id
LEFT JOIN category_translation t ON t.product_category_name = p.product_category_name
LEFT JOIN order_payments pay ON pay.order_id = oi.order_id AND pay.payment_sequential = 1
LEFT JOIN latest_review lr ON lr.order_id = oi.order_id
WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL;
