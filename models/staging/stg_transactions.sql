-- MODEL: STG_TRANSACTIONS
-- PURPOSE: Extract and standardize nested JSON attributes.
-- GRAIN: One row per ingested transaction record.
-- MATERIALIZATION: View

{{ config(materialized='view') }}


-- 1. Retrieve the original JSON records from the raw layer.

WITH source_data AS (

    SELECT *

    FROM {{ source('raw', 'raw_transactions') }}

),


-- 2. Extract and standardize transaction attributes.

extracted_transactions AS (

    SELECT

        -- =============================================
        -- TRANSACTION IDENTIFIERS
        -- =============================================

        -- Remove whitespace and convert empty IDs to NULL.

        NULLIF(
            TRIM(raw_payload:transaction_id::VARCHAR),
            ''
        ) AS transaction_id,

        NULLIF(
            TRIM(raw_payload:customer_id::VARCHAR),
            ''
        ) AS customer_id,

        -- =============================================
        -- TRANSACTION DATE AND STATUS
        -- =============================================

        -- Safely convert the JSON date into a timestamp.

        TRY_TO_TIMESTAMP_NTZ(
            raw_payload:transaction_date::VARCHAR
        ) AS transaction_date,

        -- Standardize transaction status to lowercase.

        LOWER(
            NULLIF(
                TRIM(raw_payload:status::VARCHAR),
                ''
            )
        ) AS transaction_status,

        -- =============================================
        -- NESTED PAYMENT OBJECT
        -- =============================================

        -- Extract the payment method from the nested object.

        LOWER(
            NULLIF(
                TRIM(raw_payload:payment:method::VARCHAR),
                ''
            )
        ) AS payment_method,

        -- Standardize currency codes to uppercase.

        UPPER(
            NULLIF(
                TRIM(raw_payload:payment:currency::VARCHAR),
                ''
            )
        ) AS currency,

        -- Safely convert the payment amount into a decimal.
        -- Invalid amounts become NULL instead of failing.

        TRY_TO_DECIMAL(
            raw_payload:payment:amount::VARCHAR,
            18,
            2
        ) AS payment_amount,

        -- =============================================
        -- NESTED METADATA OBJECT
        -- =============================================

        -- Extract the channel used to initiate the order.

        LOWER(
            TRIM(raw_payload:metadata:channel::VARCHAR)
        ) AS transaction_channel,

        -- Extract the customer's device type.

        LOWER(
            TRIM(raw_payload:metadata:device::VARCHAR)
        ) AS device_type,

        -- Capture the transaction's last update timestamp.
        -- This will support downstream deduplication.

        TRY_TO_TIMESTAMP_NTZ(
            raw_payload:metadata:updated_at::VARCHAR
        ) AS updated_at,

        -- Preserve the original array without flattening.
        raw_payload:items AS transaction_items,
        ARRAY_SIZE(raw_payload:items) AS item_count,
        source_filename,
        source_file_row_number,
        source_file_content_key,
        source_file_last_modified,
        ingested_at,
        ingestion_batch

    FROM source_data

)


-- 3. Expose the standardized transaction-level records.

SELECT *

FROM extracted_transactions
