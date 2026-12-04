-- Identify the first 50 customers for the SCD Type 2 simulation.
-- Ordering by customer_id makes the selection deterministic.
-- This query only previews records; it does not modify data.

SELECT
    customer_id,
    customer_name,
    email,
    country,
    status,
    created_at,
    updated_at

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

ORDER BY customer_id

LIMIT 50;

-- Simulate changes to 50 existing customer records.
-- Modify geographical information and account status.
-- Preserve customer_id because the customer identity
-- remains unchanged.

UPDATE DBT_PRACTICE.RAW.RAW_CUSTOMER

SET

    -- Simulate customer relocation.
    -- Ensure the standardized country value changes.
    country = CASE
        WHEN UPPER(TRIM(country)) = 'CANADA'
            THEN 'Nigeria'
        ELSE 'Canada'
    END,

    -- Simulate a change in account status.
    status = CASE
        WHEN UPPER(TRIM(status)) = 'ACTIVE'
            THEN 'INACTIVE'
        ELSE 'ACTIVE'
    END,

    -- Record the time of the source modification.
    -- This is essential for the timestamp snapshot strategy.
    updated_at = CURRENT_TIMESTAMP()

-- Restrict the update to exactly 50 customers.
WHERE customer_id IN (

    SELECT customer_id

    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

    ORDER BY customer_id

    LIMIT 50

);

