-- Simulate a customer whose source record arrives late.
-- The customer arrives today but was registered yesterday.

INSERT INTO DBT_PRACTICE.RAW.RAW_CUSTOMER (
    customer_id,
    customer_name,
    email,
    country,
    status,
    created_at,
    updated_at
)

WITH next_customer AS (

    -- Generate a new customer ID without collisions.

    SELECT
        MAX(customer_id) + 1 AS customer_id

    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

),

watermark AS (

    -- Retrieve the latest processed source timestamp.

    SELECT
        MAX(updated_at) AS last_updated_at

    FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

)

SELECT

    c.customer_id,

    'Late Arrival Customer' AS customer_name,

    'latearrival' || c.customer_id || '@example.com'
        AS email,

    'Nigeria' AS country,

    'ACTIVE' AS status,

    -- Simulate registration before the current watermark.

    DATEADD(day, -1, w.last_updated_at) AS created_at,

    -- Deliberately assign an older modification timestamp.

    DATEADD(day, -1, w.last_updated_at) AS updated_at

FROM next_customer AS c

CROSS JOIN watermark AS w;