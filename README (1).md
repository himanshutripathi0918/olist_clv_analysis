# Unlocking Customer Lifetime Value by Understanding Repeat Purchase Behavior on Olist's E-Commerce Platform

## 1. Project Overview

Olist, a Brazilian e-commerce platform, has a repeat purchase rate of only **3.12%**, representing a **~R$566k revenue opportunity**. This project identifies the root causes of churn and provides data-driven recommendations to improve customer retention.

The analysis spans three layers:
- **SQL** — business questions answered with MySQL
- **Tableau** — executive dashboard for CEO/CRO audience
- **Machine Learning** — logistic regression to predict repeat purchase behavior

---

## 2. Dataset Overview

**Source:** [Olist Brazilian E-Commerce Dataset — Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)

**Key tables used:**
| Table | Description |
|---|---|
| `orders_cleaned` | Order-level data including timestamps and status |
| `customers_cleaned` | Customer data — critical field: `customer_unique_id` |
| `order_items_cleaned` | Item-level data including price and freight |
| `payments_cleaned` | Payment data including `payment_value`, type, and installments |
| `sellers_cleaned` | Seller-level data |

> **Key discovery:** Olist assigns a new `customer_id` per order. The correct field for identifying returning customers is `customer_unique_id`, which revealed the true repeat purchase rate of **3.12%**.

---

## 3. Methodology

### Step 1 — RFM Segmentation

Customers were segmented using Recency, Frequency, and Monetary scores (NTILE 1–5) into 8 segments.

```sql
WITH cte1 AS (
    SELECT MAX(order_purchase_timestamp) AS maxdate
    FROM orders_cleaned
),
cte2 AS (
    SELECT MAX(order_purchase_timestamp) AS customer_last,
           c.customer_unique_id
    FROM orders_cleaned o
    JOIN customers_cleaned c ON c.customer_id = o.customer_id
    GROUP BY c.customer_unique_id
),
cte3 AS (
    SELECT c.customer_unique_id,
           COUNT(DISTINCT o.order_id) AS total_orders
    FROM orders_cleaned o
    JOIN customers_cleaned c ON c.customer_id = o.customer_id
    GROUP BY c.customer_unique_id
),
cte4 AS (
    SELECT c.customer_unique_id,
           SUM(oi.price) AS total_spent  -- Note: SUM(payment_value) from payments_cleaned is more accurate
    FROM order_items_cleaned oi
    JOIN orders_cleaned o ON oi.order_id = o.order_id
    JOIN customers_cleaned c ON o.customer_id = c.customer_id
    GROUP BY c.customer_unique_id
),
rfm AS (
    SELECT c2.customer_unique_id,
           DATEDIFF(c1.maxdate, c2.customer_last) AS recency,
           c3.total_orders,
           c4.total_spent
    FROM cte2 c2
    LEFT JOIN cte3 c3 ON c2.customer_unique_id = c3.customer_unique_id
    LEFT JOIN cte4 c4 ON c3.customer_unique_id = c4.customer_unique_id
    CROSS JOIN cte1 c1
),
rfm_score AS (
    SELECT customer_unique_id,
           NTILE(5) OVER (ORDER BY recency DESC)     AS recency_score,
           NTILE(5) OVER (ORDER BY total_orders ASC) AS frequency_score,
           NTILE(5) OVER (ORDER BY total_spent ASC)  AS monetary_score
    FROM rfm
),
rfm_segment AS (
    SELECT *,
    CASE
        WHEN recency_score >= 4 AND frequency_score >= 4 AND monetary_score >= 4 THEN 'CHAMP'
        WHEN recency_score >= 4 AND frequency_score >= 4                          THEN 'LOYAL'
        WHEN recency_score >= 4 AND frequency_score >= 2                          THEN 'NURTURE'
        WHEN recency_score >= 4 AND frequency_score = 1                           THEN 'PROMISING'
        WHEN recency_score <= 2 AND frequency_score >= 3                          THEN 'AT RISK'
        WHEN recency_score = 3  AND frequency_score = 3                           THEN 'AVERAGE'
        WHEN recency_score <= 4 AND frequency_score = 2                           THEN 'OCCASIONAL'
        ELSE 'OTHERS'
    END AS segment
    FROM rfm_score
)
SELECT segment,
       COUNT(*)                                                    AS customer_count,
       ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2)         AS percentage
FROM rfm_segment
GROUP BY segment
ORDER BY customer_count DESC;
```

**Result:** AT RISK is the largest segment at ~40% of customers.

---

### Step 2 — Business Questions (SQL)

#### Q1: Does delivery delay affect repeat purchase rate?

**Finding:** Early deliveries correlate with a 3.50% repeat rate vs. 1.34% for late deliveries. However, delivery delay is a **supporting lever, not root cause**.

**Delay buckets defined:**
| Bucket | Definition |
|---|---|
| Too Early | < -17 days |
| Early | -17 to 0 days |
| On Time | 0 to 3 days |
| Late | 3 to 10 days |
| Too Late | ≥ 10 days |

```sql
WITH deldelay AS (
    SELECT
        order_estimated_delivery_date,
        order_delivered_customer_date,
        customer_id,
        order_id,
        DATEDIFF(order_delivered_customer_date, order_estimated_delivery_date) AS delivery_delay
    FROM orders_cleaned
    WHERE order_delivered_customer_date IS NOT NULL AND order_delivered_customer_date != ''
),
cust_id AS (
    SELECT
        customer_unique_id,
        AVG(delivery_delay) AS avg_delay,
        CASE
            WHEN AVG(delivery_delay) < -17 THEN 'TOO EARLY'
            WHEN AVG(delivery_delay) < -3  THEN 'EARLY'
            WHEN AVG(delivery_delay) <= 3  THEN 'ON TIME'
            WHEN AVG(delivery_delay) <= 10 THEN 'LATE'
            ELSE 'TOO LATE'
        END AS cust_segment
    FROM deldelay d
    JOIN customers_cleaned c ON d.customer_id = c.customer_id
    GROUP BY customer_unique_id
),
rep AS (
    SELECT COUNT(order_id) AS num_orders, customer_unique_id
    FROM orders_cleaned o
    JOIN customers_cleaned c ON o.customer_id = c.customer_id
    GROUP BY customer_unique_id
)
SELECT
    ci.cust_segment,
    COUNT(*)                                             AS total_customer,
    COUNT(CASE WHEN r.num_orders > 1 THEN 1 END)        AS total_repeat,
    COUNT(CASE WHEN r.num_orders > 1 THEN 1 END) / COUNT(*) * 100 AS repeat_rate
FROM cust_id ci
JOIN rep r ON ci.customer_unique_id = r.customer_unique_id
GROUP BY cust_segment;
```

**Output:**
| Segment | Total Customers | Repeat Customers | Repeat Rate |
|---|---|---|---|
| TOO EARLY | 21,417 | 646 | 3.02% |
| EARLY | 59,834 | 2,092 | 3.50% |
| ON TIME | 7,614 | 161 | 2.11% |
| LATE | 2,480 | 53 | 2.14% |
| TOO LATE | 2,011 | 27 | 1.34% |

**Revenue opportunity:** ~R$48k

---

#### Q2: Does freight value affect customer retention?

**Finding:** High-freight customers have higher repeat rates (3.82–6.02%) and larger basket sizes (R$226 avg order value). Freight signals **customer purchasing power**, not a barrier.

**Key segment opportunity:** LOW FREIGHT / SAME STATE — 29k customers, 2.65% repeat rate. A 1% improvement = ~R$22.5k.

**Bridging insight:** AT RISK customers had avg delivery delay of -12.25 days (early deliveries) — confirming their churn is driven by **local alternatives**, not delivery speed.

```sql
WITH fpo AS (
    SELECT order_id, SUM(freight_value) AS freight_order
    FROM order_items_cleaned
    GROUP BY order_id
),
fpc AS (
    SELECT
        customer_unique_id,
        AVG(f.freight_order) AS freight_customer,
        NTILE(3) OVER (ORDER BY AVG(f.freight_order)) AS freight_division
    FROM order_items_cleaned oi
    JOIN orders_cleaned o     ON oi.order_id = o.order_id
    JOIN customers_cleaned c  ON c.customer_id = o.customer_id
    JOIN fpo f                ON f.order_id = oi.order_id
    GROUP BY c.customer_unique_id
),
segment AS (
    SELECT
        freight_customer, freight_division, customer_unique_id,
        CASE
            WHEN freight_division = 1 THEN 'LOW FREIGHT'
            WHEN freight_division = 2 THEN 'MEDIUM FREIGHT'
            ELSE 'HIGH FREIGHT'
        END AS bucket
    FROM fpc
),
-- Full query available in freight.sql
SELECT
    s.bucket,
    so.purch_behavior,
    COUNT(*)                                              AS total_cust,
    COUNT(CASE WHEN rr.num_orders > 1 THEN 1 END)        AS total_repeat,
    COUNT(CASE WHEN rr.num_orders > 1 THEN 1 END) / COUNT(*) * 100 AS repeat_rate,
    AVG(p.average_price)                                  AS average_spent
FROM rep_rate rr
JOIN segment s       ON rr.customer_unique_id = s.customer_unique_id
JOIN state_overall so ON so.customer_unique_id = s.customer_unique_id
JOIN price p         ON p.customer_unique_id = so.customer_unique_id
GROUP BY s.bucket, so.purch_behavior;
```

**Output:**
| Freight Bucket | Purchase Behavior | Total Customers | Repeat Customers | Repeat Rate | Avg Order Value |
|---|---|---|---|---|---|
| LOW FREIGHT | MOSTLY SAME STATE | 29,412 | 780 | 2.65% | R$75 |
| LOW FREIGHT | MOSTLY OTHER STATE | 2,402 | 73 | 3.04% | R$93 |
| MEDIUM FREIGHT | MOSTLY SAME STATE | 31,385 | 931 | 2.97% | R$110 |
| MEDIUM FREIGHT | MOSTLY OTHER STATE | 434 | 20 | 4.61% | R$241 |
| HIGH FREIGHT | MOSTLY SAME STATE | 31,478 | 1,204 | 3.82% | R$226 |
| HIGH FREIGHT | MOSTLY OTHER STATE | 349 | 21 | 6.02% | R$210 |

**Revenue opportunity:** ~R$25k

---

#### Q3: What is the impact of cancelled orders on revenue?

**Finding:**
- 586 churned cancelled customers (95%), 30 returned (5%)
- Foregone revenue: **R$134k**
- This is **additive** to the R$432k retention opportunity — different customer pools

```sql
WITH revenue_calc AS (
    SELECT
        SUM(pc.payment_value) AS payval_canceled,
        c.customer_unique_id,
        o.order_purchase_timestamp AS canceled_date,
        o.order_id
    FROM payments_cleaned pc
    JOIN orders_cleaned o    ON pc.order_id = o.order_id
    JOIN customers_cleaned c ON c.customer_id = o.customer_id
    WHERE o.order_status = 'canceled'
    GROUP BY order_id, customer_unique_id, canceled_date
),
delivered AS (
    SELECT order_purchase_timestamp AS delivery_date, customer_unique_id
    FROM orders_cleaned o
    JOIN customers_cleaned c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
),
cancel_anlt AS (
    SELECT DISTINCT rc.customer_unique_id
    FROM revenue_calc rc
    JOIN delivered d ON d.customer_unique_id = rc.customer_unique_id
    AND d.delivery_date > rc.canceled_date
)
SELECT
    CASE WHEN ca.customer_unique_id IS NULL THEN 'CHURNED' ELSE 'RETURNED' END AS segment,
    COUNT(DISTINCT rc.customer_unique_id)                                       AS total,
    SUM(rc.payval_canceled)                                                     AS revenue_lost,
    SUM(rc.payval_canceled) / (SELECT SUM(payment_value) FROM payments_cleaned) * 100 AS pct_of_rev
FROM revenue_calc rc
LEFT JOIN cancel_anlt ca ON ca.customer_unique_id = rc.customer_unique_id
GROUP BY segment;
```

**Output:**
| Segment | Customers | Revenue Lost | % of Total Revenue |
|---|---|---|---|
| CHURNED | 586 | R$134,899 | 0.84% |
| RETURNED | 30 | R$8,357 | 0.05% |

**Total addressable opportunity: ~R$566k**

---

### Step 3 — Tableau Dashboard

📊 [View Live Dashboard](https://public.tableau.com/app/profile/himanshu.tripathi4146/viz/R566klosttochurn-hereswhy/Dashboard2)

5 charts covering:
- KPI cards (repeat rate, total opportunity)
- Bridging query (AT RISK delivery delay)
- Q2 freight & geography analysis
- Q1 delivery speed vs repeat rate
- Q3 cancellation recovery

---

### Step 4 — Machine Learning (Logistic Regression)

**Goal:** Predict which customers are likely to make a repeat purchase.

**Dataset:** 91,121 rows after cleaning | 8 features | Target: `1 = repeat, 0 = churn`

**Features:**
`payment_installments`, `payment_type` (encoded), `delivery_delay`, `review_score`, `avg_freight`, `distinct_cat_count`

**Challenge:** Severe class imbalance — 96.8% churn vs 3.2% repeat. Handled with `class_weight='balanced'` in sklearn.

**Pipeline:**
1. Data cleaning (nulls, duplicates, zero-value rows)
2. One-hot encoding (`payment_type`)
3. Train/test split (80/20)
4. StandardScaler (fit on train only)
5. Logistic Regression (`class_weight='balanced'`, `max_iter=1000`)

> Full notebook: `reg.ipynb`

**Key model code:**
```python
import pandas as pd
import numpy as np
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import StandardScaler
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import classification_report

# Load and clean
df = pd.read_csv('forreg.csv')
df = df.dropna().drop_duplicates()
df = df[df['avg_freight'] != 0]
df = df[df['payment_installments'] != 0]

# Encode & drop ID
df = pd.get_dummies(df, columns=['payment_type'], drop_first=True)
df.drop(columns=['customer_unique_id'], inplace=True)

# Split
X = df.drop(columns=['target'])
y = df['target']
x_train, x_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)

# Scale — fit on train only to prevent data leakage
scaler = StandardScaler()
x_train_scaled = scaler.fit_transform(x_train)
x_test_scaled = scaler.transform(x_test)

# Model — class_weight='balanced' handles 97/3 class imbalance
model = LogisticRegression(class_weight='balanced', max_iter=1000)
model.fit(x_train_scaled, y_train)

# Evaluate
y_pred = model.predict(x_test_scaled)
print(classification_report(y_test, y_pred))

# Coefficients
pd.DataFrame({
    'Feature': X.columns,
    'Coefficient': model.coef_[0]
}).sort_values('Coefficient', ascending=False)
```

**Model Performance:**
| Metric | Class 0 (Churn) | Class 1 (Repeat) |
|---|---|---|
| Precision | 0.97 | 0.04 |
| Recall | 0.60 | 0.48 |
| F1-Score | 0.74 | 0.07 |

> Recall is the priority metric — missing a real repeat customer is more costly than a false positive.

**Top Coefficients:**
| Feature | Coefficient | Business Meaning |
|---|---|---|
| `distinct_cat_count` | +0.668 | Multi-category buyers are most likely to return |
| `payment_type_voucher` | +0.200 | Voucher users show higher loyalty |
| `payment_type_debit_card` | -0.301 | Debit card users least likely to return |
| `delivery_delay` | -0.011 | Minimal predictive power — confirms SQL finding |

---

## 4. Key Findings

1. **3.12% repeat rate** is the core problem — not delivery speed, not freight cost
2. **AT RISK segment (40% of customers)** churns due to local alternatives, not late delivery
3. **Multi-category purchasing** is the strongest predictor of repeat behavior
4. **Delivery delay** is a supporting lever, not root cause — confirmed by both SQL and ML
5. **Cancelled orders** represent a separate R$134k opportunity on top of the R$432k retention ceiling

---

## 5. CEO Recommendations

1. **Invest in cross-category discovery** — customers who buy from more than one category are significantly more likely to return. Launch bundling offers and cross-category promotions.

2. **Use targeted vouchers as a retention tool** — voucher users show higher repeat rates. Deploy voucher campaigns specifically at first-time buyers before they churn.

3. **Redirect logistics investment** — delivery speed does not drive churn. Redirect that budget into vouchers and cross-category promotions where the data shows real impact.

---

## 6. Tools & Technologies

| Tool | Purpose |
|---|---|
| MySQL Workbench | SQL analysis, RFM segmentation |
| Tableau Public | Executive dashboard |
| Python (VS Code) | Machine learning — logistic regression |
| pandas, sklearn, matplotlib | Data cleaning, modeling, visualization |
| Kaggle (Olist dataset) | Source data |

---

## 7. Project Structure

```
olist-clv-analysis/
│
├── sql/
│   ├── rfm_segmentation.sql
│   ├── q1_delivery_delay.sql
│   ├── q2_freight_geography.sql
│   └── q3_cancelled_orders.sql
│
├── ml/
│   ├── olist_ml_dataset.csv
│   └── logistic_regression.ipynb
│
└── README.md
```

---

*Analysis by Himanshu Tripathi | Olist Brazilian E-Commerce Dataset*
