-- Configure the customer dimension for incremental loading.
-- Use customer_id as the business key for matching records.
-- MERGE updates existing customers and inserts new customers.

{{ config(
    materialized='incremental',
    unique_key='customer_id',
    incremental_strategy='merge',
    on_schema_change='fail'
) }}

-- Retrieve customer records from the intermediate layer.

WITH customers AS (

    SELECT *

    FROM {{ ref('int_customer_enriched') }}

    -- Apply incremental filtering only when the
    -- destination exists and full refresh is not enabled.

{% if is_incremental() %}

    -- Invoke the reusable watermark macro using
    -- the lookback period configured in dbt_project.yml.

    WHERE {{ incremental_watermark(
        'updated_at',
        var('incremental_lookback_days', 3)
    ) }}

{% endif %}

),

-- Construct the final customer dimension.

final AS (

    SELECT

        -- Generate a deterministic customer surrogate key.
        -- Preserve the existing dimension's hashing logic.

        MD5(
            'CUSTOMER'
            || '|'
            || CAST(customer_id AS VARCHAR)
        ) AS customer_key,

        -- Customer business attributes.

        customer_id,
        customer_name,
        email,
        country,
        status,

        -- Geographical attributes from our seed enrichment.

        country_code,
        country_code_alpha3,
        country_numeric_code,
        continent,
        region,
        country_mapping_status,

        -- Customer profile and account indicators.

        has_email,
        is_active,
        account_age_days,
        customer_segment,
        profile_completeness,
        registration_month,

        -- Source system timestamps.

        created_at,
        updated_at,

        -- Record when this customer version was processed.

        CURRENT_DATE() AS as_of_date,
        CURRENT_TIMESTAMP() AS dbt_processed_at

    FROM customers

)

-- Return the records eligible for insertion or update.

SELECT *
FROM final