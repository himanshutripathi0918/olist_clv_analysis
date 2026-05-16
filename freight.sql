WITH fpo AS (
SELECT 
	order_id,
	SUM(freight_value ) as freight_order
FROM order_items_cleaned
GROUP BY order_id
),
fpc AS (
	SELECT 
	    customer_unique_id,
        AVG(f.freight_order) AS freight_customer ,
	NTILE(3)OVER(
		ORDER BY AVG(f.freight_order) 
        )AS freight_division
	FROM order_items_cleaned oi
    JOIN orders_cleaned o 
		ON oi.order_id=o.order_id
	JOIN customers_cleaned c
		ON c.customer_id=o.customer_id
	JOIN fpo f
		ON f.order_id=oi.order_id
	GROUP BY c.customer_unique_id
    ),
rep_rate AS  (
	SELECT 
		count(order_id) AS num_orders,
        c.customer_unique_id
	FROM orders_cleaned o
    JOIN customers_cleaned c 
		ON o.customer_id=c.customer_id 
    GROUP BY customer_unique_id 
    ),
segment AS (
    SELECT 
    freight_customer,
    freight_division,
    customer_unique_id,
	CASE 
		WHEN freight_division=1 THEN 'LOW FREIGHT '
        WHEN freight_division=2 THEN 'MEDIUM FREIGHT '
        ELSE 'HIGH FREIGHT'
        END AS bucket 
	FROM fpc
    ),
states AS (
SELECT 
	sc.seller_state,
    c.customer_state,
    c.customer_unique_id,
CASE
	WHEN seller_state= customer_state THEN 1
	ELSE  0
END AS state_diff
FROM customers_cleaned c 
LEFT JOIN orders_cleaned o
	ON o.customer_id=c.customer_id
LEFT JOIN order_items_cleaned oi
	ON oi.order_id=o.order_id
LEFT JOIN sellers_cleaned sc
	ON oi.seller_id=sc.seller_id
),
/*state_difference AS(
	SELECT 
		customer_unique_id,
		seller_state,
		customer_state,
	CASE
		WHEN seller_state= customer_state THEN 1
        ELSE  0
	END AS state_diff
	FROM states 
    ), */
state_agg AS (
	SELECT
		customer_unique_id,
        customer_state,
		AVG(state_diff) AS overall_purch
	FROM states
    GROUP BY customer_unique_id,customer_state
    ),
    
state_overall AS (
SELECT 
	overall_purch ,
    customer_unique_id,
    customer_state,
CASE 
	WHEN overall_purch < 0.5  THEN 'MOSTLY SAME STATE'
    ELSE 'MOSTLY OTHER STATE'
    END AS purch_behavior
FROM state_agg 
),
order_val AS (
SELECT 
	order_id,
	SUM(price) as sumf
FROM order_items_cleaned 
GROUP BY order_id
),
price AS (
SELECT 
	s.customer_unique_id,
	AVG(ov.sumf ) as average_price 
FROM order_items_cleaned oi
JOIN orders_cleaned o 
	ON o.order_id=oi.order_id
JOIN customers_cleaned c
	ON c.customer_id=o.customer_id
JOIN segment s 
	ON s.customer_unique_id =c.customer_unique_id
JOIN order_val ov
	ON ov.order_id=oi.order_id
GROUP BY s.bucket,s.customer_unique_id
)

   SELECT 
	-- rr.customer_unique_id,
    -- rr.num_orders,
   --  s.freight_customer,
   --  s.freight_division,
    s.bucket ,
    -- so.customer_state,
    so.purch_behavior,
    /*CASE 
		WHEN rr.num_orders>1 THEN 1
        ELSE 0
        END AS repeats,*/
	count(*)  AS total_cust,
    count(CASE WHEN rr.num_orders>1 THEN 1 END ) AS total_repeat,
	count(CASE WHEN rr.num_orders>1 THEN 1 END )/count(*)  * 100 AS repeat_rate,
	-- count(*) as total
    AVG( p.average_price) AS average_spent 
	
FROM rep_rate rr
JOIN segment s 
	ON rr.customer_unique_id=s.customer_unique_id
-- JOIN states st
	-- ON st.customer_unique_id=s.customer_unique_id
 JOIN state_overall so
	ON so.customer_unique_id=s.customer_unique_id
 JOIN price p
	ON p.customer_unique_id=so.customer_unique_id
GROUP BY s.bucket,so.purch_behavior

    