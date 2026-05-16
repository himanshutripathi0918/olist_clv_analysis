use ecomm_project;
WITH deldelay AS(
SELECT 
order_estimated_delivery_date,
order_delivered_customer_date,
customer_id,
order_id,
DATEDIFF(order_delivered_customer_date,order_estimated_delivery_date ) AS  delivery_delay
FROM orders_cleaned
WHERE order_delivered_customer_date IS NOT NULL AND order_delivered_customer_date !=''
),
 /*tile as(
	SELECT 
		delivery_delay,
    NTILE(100) OVER (
    ORDER BY delivery_delay) AS percentile
    FROM deldelay
    ), */
cust_id AS (
SELECT
	customer_unique_id,
    AVG(delivery_delay) as avg_delay,
CASE 
	WHEN AVG(delivery_delay)<-17 THEN 'TOO EARLY'
    WHEN AVG(delivery_delay)<-3 THEN 'EARLY'
    WHEN AVG(delivery_delay) <=3 THEN 'ON TIME '
    WHEN AVG(delivery_delay) <=10  THEN 'LATE'
    ELSE 'TOO LATE '
 END AS cust_segment 
 FROM deldelay d 
JOIN customers_cleaned c
	ON d.customer_id=c.customer_id
GROUP BY customer_unique_id 
 ),
 rep as (
	SELECT 
		count(order_id) AS num_orders,
        customer_unique_id
	FROM orders_cleaned o
    JOIN customers_cleaned c 
		ON o.customer_id=c.customer_id 
    GROUP BY customer_unique_id 
    )
/*SELECT 
	ci.customer_unique_id,
    ci.delivery_delay,
    ci.cust_segment,
    r.num_orders
    
FROM cust_id ci
JOIN rep  r 
	ON ci.customer_unique_id=r.customer_unique_id */
SELECT 
	ci.cust_segment,
	count(*)  AS total_customer,
    count(CASE WHEN r.num_orders>1 THEN 1 END ) AS total_repeat,
	count(CASE WHEN r.num_orders>1 THEN 1 END )/count(*)  * 100 AS repeat_rate
    FROM cust_id ci
	JOIN rep  r 
	ON ci.customer_unique_id=r.customer_unique_id
    GROUP BY cust_segment 
   -- SELECT COUNT(*), COUNT(DISTINCT customer_unique_id) 
-- FROM cust_id;
    

/*SELECT 
    delivery_delay,percentile
FROM tile
 WHERE percentile ='25' OR percentile='75' or percentile ='95' or percentile='98'*/