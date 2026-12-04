-- Purpose:
-- Enrich standardized customer records with business metrics,
-- customer segmentation, profile completeness and geographical data.

{{ config(materialized='view') }}

-- CTE 1: Retrieve cleaned customer records from the staging layer.
WITH customers AS (

    SELECT *
    FROM {{ ref('stg_customers') }}

),

-- CTE 2: Calculate customer-level business metrics.
enriched_customers AS (

    SELECT
        customer_id,
        customer_name,
        email,
        country,
        status,
        created_at,
        updated_at,

        -- Determine whether the customer has an email address.
        CASE
            WHEN NULLIF(TRIM(email), '') IS NOT NULL
                THEN TRUE
            ELSE FALSE
        END AS has_email,

        -- Determine whether the customer account is active.
        CASE
            WHEN status = 'ACTIVE' THEN TRUE
            ELSE FALSE
        END AS is_active,

        -- Calculate the number of days since customer registration.
        DATEDIFF(
            'day',
            created_at::DATE,
            CURRENT_DATE()
        ) AS account_age_days,

        -- Standardize registration dates to the beginning
        -- of each month for monthly analysis.
        DATE_TRUNC(
            'month',
            created_at
        )::DATE AS registration_month

    FROM customers

),

-- CTE 3: Classify customers according to account age
-- and evaluate the completeness of their profiles.
classified_customers AS (

    SELECT
        *,

        -- Segment customers based on account age.
        CASE
            WHEN account_age_days IS NULL THEN 'UNKNOWN'
            WHEN account_age_days < 0 THEN 'INVALID'
            WHEN account_age_days < 30 THEN 'NEW'
            WHEN account_age_days < 180 THEN 'ESTABLISHED'
            ELSE 'LONG_TERM'
        END AS customer_segment,

        -- Identify customers with missing essential information.
        CASE
            WHEN NULLIF(TRIM(customer_name), '') IS NULL
                OR has_email = FALSE
                OR NULLIF(TRIM(country), '') IS NULL
                OR UPPER(country) = 'UNKNOWN'
                OR NULLIF(TRIM(status), '') IS NULL
                OR status = 'UNKNOWN'
            THEN 'INCOMPLETE'
            ELSE 'COMPLETE'
        END AS profile_completeness

    FROM enriched_customers

),

-- CTE 4: Retrieve static geographical reference data
-- from the country_code dbt seed.
country_reference AS (

    SELECT
        country,
        country_code,
        country_code_alpha3,
        country_numeric_code,
        continent,
        region

    FROM {{ ref('country_code') }}

),

-- CTE 5: Combine classified customer records
-- with geographical reference information.
geographic_enrichment AS (

    SELECT

        -- Preserve all existing customer attributes
        -- and previously calculated business metrics.
        c.*,

        -- Introduce geographical reference attributes.
        r.country_code,
        r.country_code_alpha3,
        r.country_numeric_code,
        r.continent,
        r.region,

        -- Apply the reusable geographical mapping macro.
        -- Classify records as MATCHED, UNKNOWN or UNMATCHED.
        {{ geographic_mapping_status(
            'c.country',
            'r.country_code',
            'r.country_code_alpha3'
        ) }} AS country_mapping_status

    -- Reference the existing classified customers CTE.
    FROM classified_customers AS c

    -- Preserve every customer regardless of mapping success.
    LEFT JOIN country_reference AS r

        -- Normalize country names before joining.
        ON UPPER(TRIM(c.country))
         = UPPER(TRIM(r.country))

)

-- Return the final customer dataset containing
-- both business metrics and geographical attributes.
SELECT *
FROM geographic_enrichment



