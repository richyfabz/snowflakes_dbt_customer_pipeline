
-- MODEL: INT_TRANSACTION_ITEMS
-- PURPOSE: Enrich product lines with transaction
-- attributes and financial reporting features.
-- GRAIN: One row per transaction product line.

{{ config(materialized='view') }}


-- =====================================================
-- 1. RETRIEVE STAGED PRODUCT LINES
-- =====================================================

WITH transaction_items AS (

    SELECT *
    FROM {{ ref('stg_transaction_items') }}

),


-- =====================================================
-- 2. RETRIEVE ENRICHED TRANSACTION HEADERS
-- =====================================================

transactions AS (

    SELECT *
    FROM {{ ref('int_transactions') }}

),


-- =====================================================
-- 3. ENRICH PRODUCT LINES WITH HEADER ATTRIBUTES
-- =====================================================

enriched_items AS (

    SELECT

        -- Preserve the original product-line grain.

        items.transaction_id,
        items.customer_id,
        items.item_index,
        items.line_id,
        items.product_id,
        items.product_category,
        items.quantity,
        items.unit_price,
        items.line_total,


        -- Inherit transaction-level attributes.

        transactions.transaction_date,
        transactions.transaction_day,
        transactions.transaction_hour,
        transactions.normalized_status,
        transactions.payment_method,
        transactions.currency,
        transactions.transaction_channel,
        transactions.device_type,


        -- Preserve ingestion metadata for traceability.

        items.source_filename,
        items.source_file_row_number,
        items.source_file_content_key,
        items.source_file_last_modified,
        items.ingested_at,
        items.ingestion_batch,


        -- Identify product lines without a matching
        -- retained transaction header.

        CASE

            WHEN transactions.transaction_id IS NULL
                THEN TRUE

            ELSE FALSE

        END AS has_missing_transaction

    FROM transaction_items AS items

    LEFT JOIN transactions

        ON items.transaction_id = transactions.transaction_id

        -- Match the original source record as well.
        -- This prevents older product lines from being
        -- associated with a newer transaction version.

        AND items.source_file_content_key
            IS NOT DISTINCT FROM
            transactions.source_file_content_key

        AND items.source_file_row_number
            IS NOT DISTINCT FROM
            transactions.source_file_row_number

        AND items.ingested_at
            IS NOT DISTINCT FROM
            transactions.ingested_at

),


-- =====================================================
-- 4. CREATE BUSINESS REPORTING FEATURES
-- =====================================================

final AS (

    SELECT

        *,


        -- Flag successfully completed transactions.

        CASE

            WHEN normalized_status = 'COMPLETED'
                THEN TRUE

            ELSE FALSE

        END AS is_completed,


        -- Flag failed transactions.

        CASE

            WHEN normalized_status = 'FAILED'
                THEN TRUE

            ELSE FALSE

        END AS is_failed,


        -- Flag cancelled transactions.

        CASE

            WHEN normalized_status = 'CANCELLED'
                THEN TRUE

            ELSE FALSE

        END AS is_cancelled,


        -- Only completed transactions contribute
        -- to completed product revenue.
        -- Preserve NULL for unknown transaction status.

        CASE

            WHEN normalized_status = 'COMPLETED'
                THEN line_total

            WHEN normalized_status IN ('FAILED', 'CANCELLED')
                THEN 0

            ELSE NULL

        END AS completed_line_revenue,


        -- Only completed transactions contribute
        -- to successfully sold product quantities.

        CASE

            WHEN normalized_status = 'COMPLETED'
                THEN quantity

            WHEN normalized_status IN ('FAILED', 'CANCELLED')
                THEN 0

            ELSE NULL

        END AS completed_quantity

    FROM enriched_items

)


-- =====================================================
-- 5. EXPOSE ENRICHED PRODUCT LINES
-- =====================================================

SELECT *
FROM final
