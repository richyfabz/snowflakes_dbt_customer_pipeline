
-- MODEL: INT_TRANSACTIONS
-- PURPOSE: Enrich transactions with basket metrics,
-- financial reconciliation and analytical features.
-- GRAIN: One row per transaction.

{{ config(materialized='view') }}


-- =====================================================
-- 1. RETRIEVE STAGED TRANSACTION HEADERS
-- =====================================================

WITH transactions AS (

    SELECT *
    FROM {{ ref('stg_transactions') }}

),


-- =====================================================
-- 2. RETAIN THE LATEST TRANSACTION VERSION
-- =====================================================

deduplicated_transactions AS (

    SELECT *

    FROM transactions

    -- Exclude records without a business identifier.

    WHERE transaction_id IS NOT NULL

    -- Retain the most recently updated transaction.
    -- Ingestion metadata provides additional ordering
    -- when multiple records share the same update time.

    QUALIFY ROW_NUMBER() OVER (

        PARTITION BY transaction_id

        ORDER BY
            updated_at DESC NULLS LAST,
            ingested_at DESC,
            source_filename DESC,
            source_file_row_number DESC

    ) = 1

),


-- =====================================================
-- 3. RETRIEVE STAGED PRODUCT LINES
-- =====================================================

transaction_items AS (

    SELECT *
    FROM {{ ref('stg_transaction_items') }}

),


-- =====================================================
-- 4. AGGREGATE ITEMS TO TRANSACTION GRAIN
-- =====================================================

item_summary AS (

    SELECT

        transaction_id,

        -- Number of individual product lines.

        COUNT(*) AS total_product_lines,

        -- Number of different products purchased.

        COUNT(DISTINCT product_id) AS distinct_products,

        -- Total number of units in the basket.

        SUM(quantity) AS total_quantity,

        -- Combined extended value of all product lines.

        SUM(line_total) AS gross_line_value

    FROM transaction_items

    GROUP BY transaction_id

),


-- =====================================================
-- 5. JOIN TRANSACTION HEADERS WITH BASKET METRICS
-- =====================================================

enriched_transactions AS (

    SELECT

        -- Business identifiers.

        transactions.transaction_id,
        transactions.customer_id,


        -- Original transaction attributes.

        transactions.transaction_date,
        transactions.transaction_status,
        transactions.payment_method,
        transactions.currency,
        transactions.payment_amount,
        transactions.transaction_channel,
        transactions.device_type,
        transactions.updated_at,


        -- Preserve ingestion metadata for auditing.

        transactions.source_filename,
        transactions.source_file_row_number,
        transactions.source_file_content_key,
        transactions.source_file_last_modified,
        transactions.ingested_at,
        transactions.ingestion_batch,


        -- Preserve the original source item count.

        transactions.item_count AS source_item_count,


        -- Attach aggregated basket metrics.
        -- Missing item records produce zero counts.

        COALESCE(items.total_product_lines, 0)
            AS total_product_lines,

        COALESCE(items.distinct_products, 0)
            AS distinct_products,

        COALESCE(items.total_quantity, 0)
            AS total_quantity,


        -- Preserve NULL for missing financial values.

        items.gross_line_value

    FROM deduplicated_transactions AS transactions

    LEFT JOIN item_summary AS items

        ON transactions.transaction_id = items.transaction_id

),

-- 6. CREATE ANALYTICAL FEATURES

final AS (

    SELECT
        *,
        CAST(transaction_date AS DATE)
            AS transaction_day,


        -- Extract the hour for intraday analysis.

        DATE_PART('hour', transaction_date)
            AS transaction_hour,


        -- Standardize status for consistent reporting.

        UPPER(TRIM(transaction_status))
            AS normalized_status,


        -- Compare the recorded payment amount
        -- with the aggregated product-line value.

        payment_amount - gross_line_value
            AS amount_difference,


        -- Compare the original JSON item count
        -- with the flattened product-line count.

        source_item_count - total_product_lines
            AS item_count_difference,


        -- Identify transactions without product lines.

        CASE

            WHEN total_product_lines = 0 THEN TRUE

            ELSE FALSE

        END AS has_missing_items,


        -- Classify financial reconciliation results.
        -- A one-cent tolerance accommodates rounding.

        CASE

            WHEN payment_amount IS NULL
                OR gross_line_value IS NULL
                THEN 'Missing Amount'

            WHEN ABS(payment_amount - gross_line_value) <= 0.01
                THEN 'Matched'

            ELSE 'Mismatch'

        END AS reconciliation_status,
        -- Calculate the average value per purchased unit.
        -- NULLIF prevents division by zero.

        gross_line_value / NULLIF(total_quantity, 0)
            AS average_unit_value

    FROM enriched_transactions

)
-- 7. EXPOSE ENRICHED TRANSACTIONS

SELECT *
FROM final
