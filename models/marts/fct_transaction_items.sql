-- MODEL: FCT_TRANSACTION_ITEMS
-- PURPOSE: Provide product-level financial,
-- quantity and purchasing behavior metrics.
-- GRAIN: One row per transaction product line.

{{ config(materialized='table') }}


-- =====================================================
-- 1. RETRIEVE INTERMEDIATE PRODUCT LINES
-- =====================================================

WITH transaction_items AS (

    SELECT
        *,
        -- Construct a composite business identifier.
        -- A line ID may repeat across transactions.
        transaction_id
            || '|'
            || CAST(line_id AS VARCHAR)
            AS transaction_item_id

    FROM {{ ref('int_transaction_items') }}

),


-- =====================================================
-- 2. RETRIEVE CUSTOMER DIMENSION
-- =====================================================

customers AS (

    SELECT
        customer_key,
        customer_id

    FROM {{ ref('dim_customer') }}

),


-- =====================================================
-- 3. RETRIEVE PRODUCT DIMENSION
-- =====================================================

products AS (

    SELECT
        product_key,
        product_id

    FROM {{ ref('dim_product') }}

),


-- =====================================================
-- 4. RETRIEVE DATE DIMENSION
-- =====================================================

dates AS (

    SELECT
        date_key,
        calendar_date

    FROM {{ ref('dim_date') }}

),


-- =====================================================
-- 5. CONSTRUCT THE PRODUCT-LINE FACT TABLE
-- =====================================================

final AS (

    SELECT

        -- Generate a deterministic product-line key
        -- using the existing custom macro.

        {{ generated_entity_key(
            'items.transaction_item_id',
            'transaction_item'
        ) }} AS transaction_item_key,


        -- Dimension foreign keys.

        customers.customer_key,
        products.product_key,
        dates.date_key,


        -- Preserve business identifiers.

        items.transaction_item_id,
        items.transaction_id,
        items.customer_id,
        items.product_id,
        items.line_id,
        items.item_index,


        -- Transaction attributes.

        items.transaction_date,
        items.transaction_day,
        items.transaction_hour,
        items.normalized_status AS transaction_status,
        items.payment_method,
        items.transaction_channel,
        items.device_type,
        items.currency,


        -- Product-level financial measures.

        items.quantity,
        items.unit_price,
        items.line_total,
        items.completed_line_revenue,
        items.completed_quantity,


        -- Value associated with unsuccessful
        -- product-line transactions.

        CASE

            WHEN items.normalized_status IN (
                'FAILED', 'CANCELLED'
            )
                THEN items.line_total

            WHEN items.normalized_status = 'COMPLETED'
                THEN 0

            ELSE NULL

        END AS unsuccessful_line_value,


        -- Preserve transaction status indicators.

        items.is_completed,
        items.is_failed,
        items.is_cancelled,


        -- Dimension relationship quality indicators.

        items.has_missing_transaction,

        customers.customer_key IS NULL
            AS has_missing_customer,

        products.product_key IS NULL
            AS has_missing_product,

        dates.date_key IS NULL
            AS has_missing_date,


        -- Preserve source lineage.

        items.source_filename,
        items.source_file_row_number,
        items.source_file_content_key,
        items.source_file_last_modified,
        items.ingested_at,
        items.ingestion_batch,


        -- Record the fact processing timestamp.

        CURRENT_TIMESTAMP() AS dbt_processed_at


    FROM transaction_items AS items


    -- Match the customer dimension.

    LEFT JOIN customers

        ON TRY_TO_NUMBER(items.customer_id)
            = customers.customer_id


    -- Match the product dimension.

    LEFT JOIN products

        ON items.product_id
            = products.product_id


    -- Match the calendar dimension.

    LEFT JOIN dates

        ON items.transaction_day
            = dates.calendar_date

)


-- =====================================================
-- 6. EXPOSE THE PRODUCT-LINE FACT
-- =====================================================

SELECT *
FROM final
