-- create the dimensional model for customer with unique customer_id as the business grain
{{ config(materialized='table') }}

WITH customers AS (

    SELECT *
    FROM {{ ref('int_customer_enriched') }}

),

final AS (

    SELECT
       {{generated_entity_key(
        'customer_id',
        'CUSTOMER'
       )}} AS customer_key,

        customer_id,
        customer_name,
        email,
        country,
        status,
        has_email,
        is_active,
        account_age_days,
        customer_segment,
        profile_completeness,
        registration_month,
        created_at,
        updated_at,

        CURRENT_DATE() AS as_of_date,

        CURRENT_TIMESTAMP() AS dbt_processed_at

    FROM customers

)

SELECT *
FROM final