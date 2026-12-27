-- MODEL: FCT_TRANSACTIONS
-- PURPOSE: Provide transaction-level financial,
-- operational and customer purchasing metrics.
-- GRAIN: One row per transaction.

{{ config(materialized='table') }}


-- =====================================================
-- 1. RETRIEVE INTERMEDIATE TRANSACTIONS
-- =====================================================

WITH transactions AS (

    SELECT *
    FROM {{ ref('int_transactions') }}

),


-- =====================================================
-- 2. RETRIEVE CUSTOMER DIMENSION KEYS
-- =====================================================

customers AS (

    SELECT
        customer_key,
        customer_id

    FROM {{ ref('dim_customer') }}

),


-- =====================================================
-- 3. RETRIEVE DATE DIMENSION KEYS
-- =====================================================

dates AS (

    SELECT
        date_key,
        calendar_date

    FROM {{ ref('dim_date') }}

),


-- =====================================================
-- 4. CONSTRUCT THE TRANSACTION FACT TABLE
-- =====================================================

final AS (

    SELECT

        -- Generate the transaction surrogate key
        -- using our existing reusable macro.

        {{ generated_entity_key(
            'transactions.transaction_id',
            'transaction'
        ) }} AS transaction_key,


        -- Foreign keys for Power BI relationships.

        customers.customer_key,
        dates.date_key,


        -- Preserve original business identifiers.

        transactions.transaction_id,
        transactions.customer_id,


        -- Transaction attributes.

        transactions.transaction_date,
        transactions.transaction_day,
        transactions.transaction_hour,
        transactions.normalized_status AS transaction_status,
        transactions.payment_method,
        transactions.transaction_channel,
        transactions.device_type,
        transactions.currency,


        -- Financial measures.

        transactions.payment_amount,
        transactions.gross_line_value,
        transactions.amount_difference,
        transactions.average_unit_value,


        -- Basket-level measures.

        transactions.source_item_count,
        transactions.total_product_lines,
        transactions.distinct_products,
        transactions.total_quantity,


        -- Only completed transactions contribute
        -- to completed revenue.

        CASE

            WHEN transactions.normalized_status = 'COMPLETED'
                THEN transactions.payment_amount

            WHEN transactions.normalized_status IN (
                'FAILED', 'CANCELLED'
            )
                THEN 0

            ELSE NULL

        END AS completed_revenue,


        -- Financial value associated with
        -- failed and cancelled transactions.

        CASE

            WHEN transactions.normalized_status IN (
                'FAILED', 'CANCELLED'
            )
                THEN transactions.payment_amount

            WHEN transactions.normalized_status = 'COMPLETED'
                THEN 0

            ELSE NULL

        END AS unsuccessful_transaction_value,


        -- Transaction status indicators.

        transactions.normalized_status = 'COMPLETED'
            AS is_completed,

        transactions.normalized_status = 'FAILED'
            AS is_failed,

        transactions.normalized_status = 'CANCELLED'
            AS is_cancelled,


        -- Data quality and reconciliation features.

        transactions.reconciliation_status,
        transactions.item_count_difference,
        transactions.has_missing_items,

        customers.customer_key IS NULL
            AS has_missing_customer,

        dates.date_key IS NULL
            AS has_missing_date,


        -- Preserve ingestion metadata.

        transactions.source_filename,
        transactions.source_file_row_number,
        transactions.source_file_content_key,
        transactions.source_file_last_modified,
        transactions.ingested_at,
        transactions.ingestion_batch,
        transactions.updated_at,


        -- Record when dbt processed the fact.

        CURRENT_TIMESTAMP() AS dbt_processed_at


    FROM transactions


    -- Explicitly convert the transaction customer ID
    -- to match the customer dimension's numeric ID.

    LEFT JOIN customers

        ON TRY_TO_NUMBER(transactions.customer_id)
            = customers.customer_id


    -- Retrieve the existing calendar surrogate key.

    LEFT JOIN dates

        ON transactions.transaction_day
            = dates.calendar_date

)


-- =====================================================
-- 5. EXPOSE THE TRANSACTION FACT
-- =====================================================

SELECT *
FROM final
