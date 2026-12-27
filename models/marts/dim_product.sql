-- MODEL: DIM_PRODUCT
-- PURPOSE: Create a reusable product dimension
-- for product and category-level analytics.
-- GRAIN: One row per unique product ID.

{{ config(materialized='table') }}


-- =====================================================
-- 1. RETRIEVE PRODUCT ATTRIBUTES
-- =====================================================

WITH products AS (

    SELECT

        product_id,
        product_category,
        transaction_date,
        ingested_at,
        transaction_id,
        line_id

    FROM {{ ref('int_transaction_items') }}

    -- Exclude products without a business identifier.

    WHERE product_id IS NOT NULL

),


-- =====================================================
-- 2. RETAIN ONE RECORD PER PRODUCT
-- =====================================================

deduplicated_products AS (

    SELECT

        product_id,
        product_category

    FROM products

    -- Retain the latest available product classification.

    QUALIFY ROW_NUMBER() OVER (

        PARTITION BY product_id

        ORDER BY
            transaction_date DESC NULLS LAST,
            ingested_at DESC NULLS LAST,
            transaction_id DESC,
            line_id DESC

    ) = 1

),


-- =====================================================
-- 3. GENERATE PRODUCT DIMENSION ATTRIBUTES
-- =====================================================

final AS (

    SELECT

        -- Reuse our existing custom surrogate-key macro.
        -- The entity prefix distinguishes product keys
        -- from customer and other entity keys.

        {{ generated_entity_key(
            'product_id',
            'product'
        ) }} AS product_key,

        product_id,


        -- Standardize missing product categories.

        COALESCE(
            NULLIF(TRIM(product_category), ''),
            'Unknown'
        ) AS product_category

    FROM deduplicated_products

)


-- =====================================================
-- 4. EXPOSE THE PRODUCT DIMENSION
-- =====================================================

SELECT *
FROM final
