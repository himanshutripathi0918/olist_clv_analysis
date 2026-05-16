WITH revenue_calc AS (
SELECT 
	SUM(pc.payment_value) AS payval_canceled,
    c.customer_unique_id,
    o.order_purchase_timestamp AS canceled_date,
    o.order_id
FROM payments_cleaned pc 
JOIN orders_cleaned o
	ON pc.order_id=o.order_id
JOIN customers_cleaned c 
	ON c.customer_id=o.customer_id 
WHERE o.order_status='canceled'
GROUP BY order_id ,customer_unique_id,canceled_date
),
delivered AS (
	SELECT 
		order_purchase_timestamp AS delivery_date,
        customer_unique_id
	FROM orders_cleaned o 
    JOIN customers_cleaned c
		ON o.customer_id=c.customer_id
	WHERE o.order_status='delivered'
	),
cancel_anlt AS (
SELECT 
    DISTINCT rc.customer_unique_id
    FROM  revenue_calc rc 
	JOIN delivered d 
		ON d.customer_unique_id=rc.customer_unique_id
	AND d.delivery_date > rc.canceled_date
)
SELECT 
	CASE 
		WHEN ca.customer_unique_id IS NULL THEN 'CHURNED'
		ELSE 'RETURNED'
	END AS segment ,
	-- rc.payval_canceled,
	count(DISTINCT rc.customer_unique_id) AS total ,
      SUM(rc.payval_canceled) AS revenue_lost,
    SUM(rc.payval_canceled) /(SELECT SUM(payment_value) FROM payments_cleaned ) * 100  AS perct_of_rev
    
	
FROM revenue_calc rc
LEFT JOIN cancel_anlt ca 
	ON ca.customer_unique_id=rc.customer_unique_id
GROUP BY segment 
	