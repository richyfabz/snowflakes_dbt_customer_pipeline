{{ config(materialized='view') }}

WITH source_data AS (

    SELECT *
    FROM {{ source('raw', 'raw_customer') }}

),

cleaned_customer AS (

    SELECT
        customer_id,

        {{ clean_name('customer_name') }}
            AS customer_name,

        {{ clean_email('email') }}
            AS email,

        {{ standardize_category(
            'country',
            'title',
            'Unknown'
        ) }} AS country,

        {{ standardize_category(
            'status',
            'upper',
            'UNKNOWN'
        ) }} AS status,

        created_at,
        updated_at

    FROM source_data

)

SELECT *
FROM cleaned_customer