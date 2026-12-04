-- Simulate the registration of 100 new customers.
-- Generate customer IDs beyond the existing maximum ID
-- to avoid collisions with existing customer records.

INSERT INTO DBT_PRACTICE.RAW.RAW_CUSTOMER (
    customer_id,
    customer_name,
    email,
    country,
    status,
    created_at,
    updated_at
)

WITH existing_customers AS (

    -- Retrieve the highest existing customer ID.

    SELECT
        COALESCE(MAX(customer_id), 0) AS max_customer_id

    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

),

generated_records AS (

    -- Generate exactly 100 sequential record numbers.

    SELECT
        ROW_NUMBER() OVER (ORDER BY SEQ4()) AS row_num

    FROM TABLE(GENERATOR(ROWCOUNT => 100))

),

new_customers AS (

    -- Generate unique customer IDs for the incoming batch.

    SELECT
        e.max_customer_id + g.row_num AS customer_id,
        g.row_num

    FROM generated_records AS g

    CROSS JOIN existing_customers AS e

)

SELECT

    customer_id,

    -- Introduce whitespace to test staging transformations.

    '  New Customer ' || customer_id || '  '
        AS customer_name,

    -- Introduce uppercase emails for standardization.

    'CUSTOMER' || customer_id || '@EXAMPLE.COM'
        AS email,

    -- Distribute customers across multiple countries.

    CASE MOD(row_num, 5)
        WHEN 0 THEN ' nigeria '
        WHEN 1 THEN 'GHANA'
        WHEN 2 THEN 'Canada'
        WHEN 3 THEN 'united kingdom'
        ELSE 'Kenya'
    END AS country,

    -- Simulate different customer account statuses.

    CASE MOD(row_num, 3)
        WHEN 0 THEN 'active'
        WHEN 1 THEN 'pending'
        ELSE 'inactive'
    END AS status,

    -- Record the customer registration timestamp.

    CURRENT_TIMESTAMP() AS created_at,

    -- Establish the source modification timestamp
    -- used by our incremental watermark logic.

    CURRENT_TIMESTAMP() AS updated_at

FROM new_customers;

-- Simulate account status changes for 50 existing customers.
-- Select customers from the existing incremental dimension
-- so that newly registered customers are not included.

UPDATE DBT_PRACTICE.RAW.RAW_CUSTOMER AS r

SET

    -- Change each customer's existing account status.

    status = CASE
        WHEN UPPER(TRIM(r.status)) = 'ACTIVE'
            THEN 'INACTIVE'
        ELSE 'ACTIVE'
    END,

    -- Update the modification timestamp so that
    -- the incremental model detects the change.

    updated_at = CURRENT_TIMESTAMP()

WHERE r.customer_id IN (

    -- Select 50 customers already present in the destination.

    SELECT customer_id

    FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

    ORDER BY customer_id

    LIMIT 50

);