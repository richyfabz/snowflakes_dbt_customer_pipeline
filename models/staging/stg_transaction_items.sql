-- MODEL: STG_TRANSACTION_ITEMS
-- PURPOSE: Flatten nested transaction product arrays.
-- GRAIN: One row per ingested transaction product line.

{{ config(materialized='view') }}


-- =====================================================
-- 1. RETRIEVE ORIGINAL TRANSACTION RECORDS
-- =====================================================

WITH source_data AS (

    SELECT *
    FROM {{ source('raw', 'raw_transactions') }}

),


-- =====================================================
-- 2. FLATTEN AND STANDARDIZE PRODUCT ATTRIBUTES
-- =====================================================

flattened_items AS (

    SELECT
        -- Preserve the original array position.
        items.index AS item_index,
        transactions.source_filename,
        transactions.source_file_row_number,
        transactions.source_file_content_key,
        transactions.source_file_last_modified,
        transactions.ingested_at,
        transactions.ingestion_batch,

        -- Extract and clean parent transaction identifiers.

        NULLIF(
            TRIM(transactions.raw_payload:transaction_id::VARCHAR),
            ''
        ) AS transaction_id,

        NULLIF(
            TRIM(transactions.raw_payload:customer_id::VARCHAR),
            ''
        ) AS customer_id,
        -- Extract and convert the product-line identifier.

        TRY_TO_NUMBER(
            items.value:line_id::VARCHAR
        ) AS line_id,
        -- Standardize product identifiers and categories.

        NULLIF(
            TRIM(items.value:product_id::VARCHAR),
            ''
        ) AS product_id,

        NULLIF(
            TRIM(items.value:category::VARCHAR),
            ''
        ) AS product_category,
        -- Convert quantity into a numeric value.
        -- Invalid conversions return NULL.

        TRY_TO_NUMBER(
            items.value:quantity::VARCHAR
        ) AS quantity,
        -- Convert unit price into a decimal.
        -- Precision: 18 digits.
        -- Scale: 2 decimal places.

        TRY_TO_DECIMAL(
            items.value:unit_price::VARCHAR,
            18,
            2
        ) AS unit_price

    FROM source_data AS transactions,

    LATERAL FLATTEN(
        -- Identify the nested product array.

        INPUT => transactions.raw_payload:items,

        -- Do not generate artificial rows
        -- for empty arrays.

        OUTER => FALSE

    ) AS items

),


-- =====================================================
-- 3. CALCULATE EXTENDED PRODUCT-LINE VALUE
-- =====================================================

calculated_items AS (

    SELECT

        *,

        -- Preserve NULL when quantity or price is invalid.
        -- Do not silently replace invalid amounts with zero.

        quantity * unit_price AS line_total

    FROM flattened_items

)


-- =====================================================
-- 4. EXPOSE THE FINAL STAGING SCHEMA
-- =====================================================

SELECT

    -- Business identifiers.

    transaction_id,
    customer_id,
    item_index,
    line_id,

    -- Product attributes.

    product_id,
    product_category,
    quantity,
    unit_price,
    line_total,

    -- Ingestion metadata.

    source_filename,
    source_file_row_number,
    source_file_content_key,
    source_file_last_modified,
    ingested_at,
    ingestion_batch

FROM calculated_items
