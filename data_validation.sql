--check  to validate business logic for int_customer_enriched.sql
SELECT
        customer_id,
        customer_name,
        email,
        country,
        status,
        created_at,
        updated_at,
        has_email,
        is_active,
        account_age_days,
        registration_month,
        customer_segment,
        profile_completeness
        FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED
        ORDER BY customer_id
        LIMIT 20;

--check data reconsilation across all layers
SELECT
'RAW' AS data_layer,
COUNT(*) AS total_records,
COUNT(DISTINCT customer_id) AS unique_customer_ids
FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

UNION ALL

SELECT
        'STAGING' AS data_layer,
        COUNT(*) AS total_records,
        COUNT(DISTINCT customer_id) AS unique_customer_ids
    FROM DBT_PRACTICE.DEV.STG_CUSTOMERS

UNION ALL

SELECT
        'INTERMEDIATE' AS data_layer,
        COUNT(*) AS total_records,
        COUNT(DISTINCT customer_id) AS unique_customer_ids
    FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED;


-- check accuracy of customer segmentation
SELECT
customer_segment, 
COUNT(*) AS total_customers,
MIN(account_age_days) AS min_account_age,
MAX(account_age_days) AS max_account_age,
FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED
GROUP BY customer_segment
ORDER BY total_customers DESC;

-- check Profile completeness and display percentage to see percent of inactive customer
SELECT
    profile_completeness,
    COUNT(*) AS total_customers,
    ROUND(
        COUNT(*) * 100.0 /
        SUM(COUNT(*)) OVER (),
        2
    ) AS percentage
FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED
GROUP BY profile_completeness;

--Check Business logic accuracy
SELECT
COALESCE(COUNT_IF(has_email = FALSE), 0) AS customer_without_email,
COALESCE(COUNT_IF(is_active = TRUE), 0) AS active_customers,
COALESCE(COUNT_IF(account_age_days < 0), 0) AS invalid_account_age,
COALESCE(COUNT_IF(account_age_days IS NULL), 0) AS missing_account_age,
COALESCE(COUNT_IF(profile_completeness = 'INCOMPLETE'), 0) AS incomplete_profiles,
FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED;

-- Inspect the dimenstion table for customer
   SELECT * FROM DBT_PRACTICE.DEV.DIM_CUSTOMER
   ORDER BY customer_id DESC
   LIMIT 20;
--Confirm physical table materialization
   SELECT
    table_catalog,
    table_schema,
    table_name,
    table_type
FROM DBT_PRACTICE.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'DEV'
    AND table_name IN (
        'STG_CUSTOMERS',
        'INT_CUSTOMER_ENRICHED',
        'DIM_CUSTOMER'
    );


--validate uniqueness

SELECT
    COUNT(*) AS total_records,

    COUNT(DISTINCT customer_id)
        AS unique_customer_ids,

    COUNT(DISTINCT customer_key)
        AS unique_surrogate_keys,

    COALESCE(COUNT_IF(customer_id IS NULL), 0)
        AS missing_customer_ids,

    COALESCE(COUNT_IF(customer_key IS NULL), 0)
        AS missing_surrogate_keys

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER;




    --created a sample data to practice data cleeaning
    WITH sample_data AS (

    SELECT
        column1 AS customer_id,
        column2 AS country,
        column3 AS email

    FROM VALUES

        (1, ' Nigeria ', 'ADA@GMAIL.COM'),
        (2, '', NULL),
        (3, '   ', ''),
        (4, NULL, 'john@gmail.com'),
        (5, 'GHANA', '   '),
        (6, 'Kenya', 'kofi@gmail.com')

)

SELECT *
FROM sample_data;

WITH cleaned_customer AS (
SELECT customer_id,
       COALESCE(INITCAP(country), 'UNKNOWN') AS country,
       LOWER(TRIM(email)) AS email
       FROM sample_data
       WHERE customer_id IS NOT NULL
       ORDER BY customer_id
)

SELECT *
FROM cleaned_customer;


SELECT *
FROM DBT_PRACTICE.DEV.COUNTRY_CODE
ORDER BY country
LIMIT 20;

-- Verify that the country seed has been
-- materialized as a physical Snowflake table.
SHOW TABLES LIKE 'COUNTRY_CODE'
IN DATABASE DBT_PRACTICE;

-- Validate the total number of country records.
-- Confirm that country names and codes are unique.
-- Identify missing country names and codes.

SELECT
    COUNT(*) AS total_records,

    COUNT(DISTINCT country)
        AS unique_countries,

    COUNT(DISTINCT country_code)
        AS unique_country_codes,

    COUNT(DISTINCT country_code_alpha3)
        AS unique_alpha3_codes,

    COUNT(DISTINCT country_numeric_code)
        AS unique_numeric_codes,

    COALESCE(COUNT_IF(country IS NULL), 0)
        AS missing_countries,

    COALESCE(COUNT_IF(country_code IS NULL), 0)
        AS missing_country_codes

FROM DBT_PRACTICE.DEV.COUNTRY_CODE;

-- Determine the number of countries and territories
-- represented across each continent.
SELECT
continent,
COUNT(*) AS total_country
FROM DBT_PRACTICE.DEV.COUNTRY_CODE
GROUP BY continent
ORDER BY total_country DESC;

-- Identify incorrectly formatted country codes.
-- Alpha-2 codes must contain two uppercase letters.
-- Alpha-3 codes must contain three uppercase letters.
-- Numeric codes must contain exactly three digits.

SELECT
    country,
    country_code,
    country_code_alpha3,
    country_numeric_code

FROM DBT_PRACTICE.DEV.COUNTRY_CODE

WHERE
    country_code IS NULL
    OR NOT REGEXP_LIKE(country_code, '^[A-Z]{2}$')

    OR country_code_alpha3 IS NULL
    OR NOT REGEXP_LIKE(country_code_alpha3, '^[A-Z]{3}$')

    OR country_numeric_code IS NULL
    OR NOT REGEXP_LIKE(
        country_numeric_code, '^[0-9]{3}$'
    );

    -- Identify duplicate country names after normalization.
-- Duplicate join keys could multiply customer records
-- when we enrich the customer dataset.

SELECT
    UPPER(TRIM(country)) AS normalized_country,
    COUNT(*) AS occurrences

FROM DBT_PRACTICE.DEV.COUNTRY_CODE

GROUP BY UPPER(TRIM(country))
HAVING COUNT(*) > 1;




-- Retrieve cleaned customer records.

WITH customers AS (

    SELECT *
    FROM DBT_PRACTICE.DEV.STG_CUSTOMERS

),

-- Retrieve static geographical reference data.

countries AS (

    SELECT *
    FROM DBT_PRACTICE.DEV.COUNTRY_CODE

),

-- Enrich customer records with geographical attributes.
-- Use LEFT JOIN to preserve every customer record,
-- including customers with unrecognized countries.

enriched_customers AS (

    SELECT
        c.customer_id,
        c.customer_name,
        c.country,
        c.status,

        r.country_code,
        r.country_code_alpha3,
        r.country_numeric_code,
        r.continent,
        r.region,

        -- Flag whether the customer's country
        -- successfully matched the reference data.

        CASE
            WHEN r.country_code IS NOT NULL
                THEN 'MATCHED'
            ELSE 'UNMATCHED'
        END AS country_mapping_status

    FROM customers AS c

    LEFT JOIN countries AS r
        ON UPPER(TRIM(c.country))
         = UPPER(TRIM(r.country))

)

-- Preview the enriched customer dataset.

SELECT *
FROM enriched_customers
ORDER BY customer_id
LIMIT 30;


-- Compare customer volume before and after enrichment.
-- Verify that the JOIN neither removes nor multiplies
-- customer records.

WITH enriched AS (

    SELECT
        c.customer_id,
        r.country_code

    FROM DBT_PRACTICE.DEV.STG_CUSTOMERS AS c

    LEFT JOIN DBT_PRACTICE.DEV.COUNTRY_CODE AS r
        ON UPPER(TRIM(c.country))
         = UPPER(TRIM(r.country))

)

SELECT
    -- Original customer volume.
    (
        SELECT COUNT(*)
        FROM DBT_PRACTICE.DEV.STG_CUSTOMERS
    ) AS original_records,

    -- Customer volume after geographical enrichment.
    COUNT(*) AS enriched_records,

    -- Confirm that customer identifiers remain unique.
    COUNT(DISTINCT customer_id) AS unique_customers,

    -- Count successfully mapped customers.
    COALESCE(COUNT_IF(country_code IS NOT NULL), 0)
        AS matched_customers,

    -- Count customers without a geographical match.
    COALESCE(COUNT_IF(country_code IS NULL), 0)
        AS unmatched_customers,

    -- Calculate the percentage successfully mapped.
    ROUND(
        100.0 * COALESCE(
            COUNT_IF(country_code IS NOT NULL), 0
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS mapping_percentage

FROM enriched;

-- STEP 1: Retrieve cleaned customer records.

WITH customers AS (

    SELECT
        customer_id,
        country

    FROM DBT_PRACTICE.DEV.STG_CUSTOMERS

),

-- STEP 2: Retrieve the country reference data.

countries AS (

    SELECT
        country,
        country_code,
        country_code_alpha3

    FROM DBT_PRACTICE.DEV.COUNTRY_CODE

),

-- STEP 3: Enrich customers and distinguish genuine
-- country matches from unknown and unmatched values.

enriched AS (

    SELECT
        c.customer_id,
        c.country,
        r.country_code,

        CASE

            -- Identify missing or unknown country data,
            -- even if an Unknown reference entry exists.

            WHEN c.country IS NULL
                OR TRIM(c.country) = ''
                OR UPPER(TRIM(c.country)) = 'UNKNOWN'
                OR r.country_code_alpha3 = 'UNK'
                THEN 'UNKNOWN'

            -- Identify countries without a reference match.

            WHEN r.country_code IS NULL
                THEN 'UNMATCHED'

            -- Identify successfully mapped known countries.

            ELSE 'MATCHED'

        END AS country_mapping_status

    FROM customers AS c

    -- Preserve all customers during enrichment.

    LEFT JOIN countries AS r
        ON UPPER(TRIM(c.country))
         = UPPER(TRIM(r.country))

)

-- STEP 4: Calculate geographical data quality metrics.

SELECT
    COUNT(*) AS total_customers,

    COUNT(DISTINCT customer_id)
        AS unique_customers,

    COALESCE(
        COUNT_IF(country_mapping_status = 'MATCHED'), 0
    ) AS matched_customers,

    COALESCE(
        COUNT_IF(country_mapping_status = 'UNKNOWN'), 0
    ) AS unknown_customers,

    COALESCE(
        COUNT_IF(country_mapping_status = 'UNMATCHED'), 0
    ) AS unmatched_customers,

    -- Calculate genuine geographical coverage,
    -- excluding Unknown placeholder records.

    ROUND(
        100.0 * COALESCE(
            COUNT_IF(country_mapping_status = 'MATCHED'), 0
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS geographic_completeness_percentage

FROM enriched;

-- Validate customer grain and geographical mapping
-- after integrating the country seed into the intermediate model.

SELECT

    -- Verify that no customer records were lost.
    COUNT(*) AS total_records,

    -- Verify that the join did not introduce duplicates.
    COUNT(DISTINCT customer_id) AS unique_customers,

    -- Count successfully mapped known countries.
    COALESCE(
        COUNT_IF(country_mapping_status = 'MATCHED'), 0
    ) AS matched_customers,

    -- Count customers with missing geographical information.
    COALESCE(
        COUNT_IF(country_mapping_status = 'UNKNOWN'), 0
    ) AS unknown_customers,

    -- Count unsuccessful reference mappings.
    COALESCE(
        COUNT_IF(country_mapping_status = 'UNMATCHED'), 0
    ) AS unmatched_customers,

    -- Calculate actual geographical completeness.
    ROUND(
        100.0 * COALESCE(
            COUNT_IF(country_mapping_status = 'MATCHED'), 0
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS geographic_completeness_percentage

FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED;

-- Validate the raw customer source before creating a snapshot.
-- The timestamp strategy requires a reliable update timestamp
-- and a unique business identifier for each current customer.

SELECT

    -- Count all source records.
    COUNT(*) AS total_records,

    -- Count unique customer identifiers.
    COUNT(DISTINCT customer_id) AS unique_customers,

    -- Identify missing business keys.
    COALESCE(
        COUNT_IF(customer_id IS NULL), 0
    ) AS missing_customer_ids,

    -- Identify missing update timestamps.
    COALESCE(
        COUNT_IF(updated_at IS NULL), 0
    ) AS missing_update_timestamps,

    -- Identify logically invalid update timestamps.
    COALESCE(
        COUNT_IF(updated_at < created_at), 0
    ) AS invalid_update_timestamps,

    -- Identify update timestamps in the future.
    COALESCE(
        COUNT_IF(updated_at > CURRENT_TIMESTAMP()), 0
    ) AS future_update_timestamps

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;


-- Preview customer records alongside their historical metadata.
SELECT * FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS
ORDER BY customer_id
LIMIT 20;

-- Validate the initial snapshot population.
-- Every customer should initially have one current version.

SELECT

    -- Count all historical and current versions.
    COUNT(*) AS total_versions,

    -- Count distinct business identifiers.
    COUNT(DISTINCT customer_id) AS unique_customers,

    -- Verify uniqueness of historical version identifiers.
    COUNT(DISTINCT dbt_scd_id) AS unique_version_ids,

    -- Count currently valid customer records.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NULL), 0
    ) AS current_versions,

    -- Count closed historical customer records.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NOT NULL), 0
    ) AS historical_versions

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS;

-- Compare customer information across all pipeline layers
-- before executing the snapshot.
-- This demonstrates the difference between views,
-- physical tables and historical snapshots.

WITH selected_customers AS (

    -- Identify the same 50 customers modified earlier.
    SELECT customer_id

    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

    ORDER BY customer_id

    LIMIT 50

)

SELECT

    -- Preserve the common business identifier.
    r.customer_id,

    -- Compare country values across the pipeline.
    r.country AS raw_country,
    s.country AS staging_country,
    i.country AS intermediate_country,
    d.country AS dimension_country,
    h.country AS snapshot_country,

    -- Compare account statuses across the pipeline.
    r.status AS raw_status,
    s.status AS staging_status,
    i.status AS intermediate_status,
    d.status AS dimension_status,
    h.status AS snapshot_status

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER AS r

-- Retrieve the cleaned customer record.
LEFT JOIN DBT_PRACTICE.DEV.STG_CUSTOMERS AS s
    ON r.customer_id = s.customer_id

-- Retrieve the enriched customer record.
LEFT JOIN DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED AS i
    ON r.customer_id = i.customer_id

-- Retrieve the physically stored customer dimension.
LEFT JOIN DBT_PRACTICE.DEV.DIM_CUSTOMER AS d
    ON r.customer_id = d.customer_id

-- Retrieve only the current snapshot version.
LEFT JOIN DBT_PRACTICE.DEV.SNAP_CUSTOMERS AS h
    ON r.customer_id = h.customer_id
    AND h.dbt_valid_to IS NULL

-- Restrict the comparison to modified customers.
WHERE r.customer_id IN (

    SELECT customer_id
    FROM selected_customers

)

ORDER BY r.customer_id;

-- Reconcile the snapshot after updating 50 customers.
-- Verify that historical versions were preserved
-- without increasing the number of unique customers.

SELECT

    -- Count all current and historical versions.
    COUNT(*) AS total_versions,

    -- Count distinct customer identities.
    COUNT(DISTINCT customer_id) AS unique_customers,

    -- Ensure every historical version has a unique ID.
    COUNT(DISTINCT dbt_scd_id) AS unique_version_ids,

    -- Count currently valid customer versions.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NULL), 0
    ) AS current_versions,

    -- Count closed historical versions.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NOT NULL), 0
    ) AS historical_versions

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS;


-- Identify customers whose information has changed
-- since the initial snapshot execution.

SELECT

    customer_id,

    -- Count all versions belonging to each customer.
    COUNT(*) AS total_versions,

    -- Count current versions for each customer.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NULL), 0
    ) AS current_versions,

    -- Count closed historical versions.
    COALESCE(
        COUNT_IF(dbt_valid_to IS NOT NULL), 0
    ) AS historical_versions

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS

GROUP BY customer_id

-- Return only customers with multiple versions.
HAVING COUNT(*) > 1

ORDER BY customer_id;

-- Retrieve complete version history for customers
-- whose information has changed.

WITH changed_customers AS (

    -- Identify customers with multiple historical versions.
    SELECT customer_id

    FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS

    GROUP BY customer_id

    HAVING COUNT(*) > 1

)

SELECT

    s.customer_id,
    s.customer_name,
    s.country,
    s.status,

    -- Source modification timestamp.
    s.updated_at,

    -- Unique identifier for each historical version.
    s.dbt_scd_id,

    -- Beginning and end of the validity period.
    s.dbt_valid_from,
    s.dbt_valid_to,

    -- Classify each version for easier interpretation.
    CASE
        WHEN s.dbt_valid_to IS NULL THEN 'CURRENT'
        ELSE 'HISTORICAL'
    END AS record_version_status

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS AS s

INNER JOIN changed_customers AS c
    ON s.customer_id = c.customer_id

-- Display the oldest version before the newest version.
ORDER BY
    s.customer_id,
    s.dbt_valid_from;

    -- Ensure every customer in the snapshot has
-- exactly one current version.
-- Any returned record represents a data quality issue.

SELECT

    customer_id,

    COALESCE(
        COUNT_IF(dbt_valid_to IS NULL), 0
    ) AS current_versions

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS

GROUP BY customer_id

-- Detect customers with missing or duplicate current versions.
HAVING COALESCE(
    COUNT_IF(dbt_valid_to IS NULL), 0
) <> 1;

-- Validate the chronological integrity of snapshot records.
-- A historical version must end after it begins.

SELECT

    customer_id,
    dbt_scd_id,
    dbt_valid_from,
    dbt_valid_to

FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS

WHERE

    -- Detect missing validity start timestamps.
    dbt_valid_from IS NULL

    OR (

        -- Validate closed historical periods.
        dbt_valid_to IS NOT NULL

        AND dbt_valid_to <= dbt_valid_from

    );

     -- Retrieve the start timestamp of the next customer version.

WITH version_history AS (

    SELECT

        customer_id,
        dbt_scd_id,
        dbt_valid_from,
        dbt_valid_to,

        -- Retrieve the next version's starting timestamp
        -- within the same customer history.
        LEAD(dbt_valid_from) OVER (

            PARTITION BY customer_id

            ORDER BY dbt_valid_from, dbt_scd_id

        ) AS next_valid_from

    FROM DBT_PRACTICE.DEV.SNAP_CUSTOMERS

)

-- Identify overlapping historical validity periods.

SELECT *

FROM version_history

WHERE next_valid_from IS NOT NULL

    AND (

        -- A non-final version should not remain open.
        dbt_valid_to IS NULL

        -- The previous version must not extend
        -- beyond the beginning of the next version.
        OR dbt_valid_to > next_valid_from

    );

   -- Validate the initial incremental customer load.
-- Confirm uniqueness and establish the initial watermark.

SELECT

    -- Count all customer records.

    COUNT(*) AS total_records,

    -- Verify the customer business grain.

    COUNT(DISTINCT customer_id)
        AS unique_customers,

    -- Verify surrogate key uniqueness.

    COUNT(DISTINCT customer_key)
        AS unique_surrogate_keys,

    -- Check for missing source modification timestamps.

    COALESCE(
        COUNT_IF(updated_at IS NULL), 0
    ) AS missing_update_timestamps,

    -- Identify the initial incremental watermark.

    MAX(updated_at)
        AS incremental_watermark,

    -- Identify when the model processed its records.

    MAX(dbt_processed_at)
        AS last_processed_at

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL;
    

    -- Reconcile the initial incremental load against
-- the intermediate model.

WITH reconciliation AS (

    -- Count customers in the upstream model.

    SELECT
        'INTERMEDIATE' AS model_name,
        COUNT(*) AS total_records,
        COUNT(DISTINCT customer_id) AS unique_customers

    FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED

    UNION ALL

    -- Count customers in the incremental destination.

    SELECT
        'INCREMENTAL' AS model_name,
        COUNT(*) AS total_records,
        COUNT(DISTINCT customer_id) AS unique_customers

    FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

)

-- Display both models for reconciliation.

SELECT *
FROM reconciliation;


-- Establish the destination state before incremental ingestion.

SELECT
    COUNT(*) AS total_customers,

    COUNT(DISTINCT customer_id)
        AS unique_customers,

    -- Identify the latest processed source modification.
    MAX(updated_at) AS current_watermark,

    -- Identify when the destination was last processed.
    MAX(dbt_processed_at) AS last_processed_at,

    -- Establish the current time for comparison.
    CURRENT_TIMESTAMP() AS current_time

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL;


-- Compare customer counts across all pipeline layers
-- before executing the incremental model.

SELECT
    '01_RAW' AS data_layer,
    COUNT(*) AS total_records,
    COUNT(DISTINCT customer_id) AS unique_customers

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

UNION ALL

SELECT
    '02_STAGING',
    COUNT(*),
    COUNT(DISTINCT customer_id)

FROM DBT_PRACTICE.DEV.STG_CUSTOMERS

UNION ALL

SELECT
    '03_INTERMEDIATE',
    COUNT(*),
    COUNT(DISTINCT customer_id)

FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED

UNION ALL

SELECT
    '04_INCREMENTAL',
    COUNT(*),
    COUNT(DISTINCT customer_id)

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

-- Display the results in pipeline execution order.

ORDER BY data_layer;


-- Preview the records eligible for incremental processing
-- without modifying the destination table.

WITH watermark AS (

    -- Retrieve the destination's current high watermark.

    SELECT
        MAX(updated_at) AS last_updated_at

    FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

),

incoming_records AS (

    -- Apply the same timestamp filter used by dbt.

    SELECT c.*

    FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED AS c

    CROSS JOIN watermark AS w

    WHERE c.updated_at >= w.last_updated_at

),

classified_records AS (

    -- Determine how each eligible customer will be
    -- handled by the incremental MERGE operation.

    SELECT

        i.customer_id,

        CASE

            WHEN d.customer_id IS NULL
                THEN 'INSERT'

            WHEN i.updated_at > d.updated_at
                THEN 'UPDATE'

            ELSE 'REPROCESS'

        END AS incremental_action

    FROM incoming_records AS i

    LEFT JOIN
        DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL AS d

        ON i.customer_id = d.customer_id

)

-- Aggregate the expected incremental operations.

SELECT
    incremental_action,
    COUNT(*) AS total_records

FROM classified_records

GROUP BY incremental_action

ORDER BY incremental_action;

-- Confirm that the incremental load preserved
-- the customer dimension's business grain.

SELECT

    COUNT(*) AS total_records,

    COUNT(DISTINCT customer_id)
        AS unique_customers,

    COUNT(DISTINCT customer_key)
        AS unique_surrogate_keys,

    -- Detect duplicate customer records.

    COUNT(*) - COUNT(DISTINCT customer_id)
        AS duplicate_records,

    -- Identify the updated incremental watermark.

    MAX(updated_at) AS new_watermark

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL;


-- Compare the incremental destination against
-- the current intermediate customer records.

SELECT

    COUNT(*) AS compared_customers,

    -- Detect differences in customer account status.

    COALESCE(
        COUNT_IF(d.status IS DISTINCT FROM i.status), 0
    ) AS status_mismatches,

    -- Detect differences in customer names.

    COALESCE(
        COUNT_IF(
            d.customer_name IS DISTINCT FROM i.customer_name
        ), 0
    ) AS name_mismatches,

    -- Detect differences in customer emails.

    COALESCE(
        COUNT_IF(d.email IS DISTINCT FROM i.email), 0
    ) AS email_mismatches,

    -- Verify source modification timestamps.

    COALESCE(
        COUNT_IF(
            d.updated_at IS DISTINCT FROM i.updated_at
        ), 0
    ) AS timestamp_mismatches

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL AS d

INNER JOIN DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED AS i

    ON d.customer_id = i.customer_id;

    -- Examine the distribution of customer processing timestamps.
-- This helps distinguish the initial load from later batches.

SELECT

    dbt_processed_at,

    COUNT(*) AS customers_processed

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

GROUP BY dbt_processed_at

ORDER BY dbt_processed_at DESC;

-- Identify customers present upstream but missing
-- from the incremental customer dimension.

SELECT

    i.customer_id,
    i.customer_name,
    i.updated_at,

    -- Display the current incremental watermark.

    (
        SELECT MAX(updated_at)
        FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL
    ) AS current_watermark

FROM DBT_PRACTICE.DEV.INT_CUSTOMER_ENRICHED AS i

LEFT JOIN
    DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL AS d

    ON i.customer_id = d.customer_id

-- Return only customers missing from the destination.

WHERE d.customer_id IS NULL;

-- Verify that the lookback window recovered
-- the previously missing customer.

SELECT

    customer_id,
    customer_name,
    customer_key,
    created_at,
    updated_at,
    dbt_processed_at

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL

WHERE customer_name = 'Late Arrival Customer';

-- List all files belonging to the current dbt workspace.
-- This operation does not modify any project files.

LIST 'snow://workspace/USER$.PUBLIC."DBT_coding_practice"/versions/head/';

-- Retrieve the account identifier required by Snowflake CLI.
-- Also verify the current user and session configuration.

SELECT
    CURRENT_ORGANIZATION_NAME() || '-' ||
    CURRENT_ACCOUNT_NAME() AS account_identifier,

    CURRENT_USER() AS username,
    CURRENT_ROLE() AS current_role,
    CURRENT_WAREHOUSE() AS warehouse,
    CURRENT_REGION() AS region;

    USE ROLE ACCOUNTADMIN;
    DESC USER dammifabz;

    USE ROLE ACCOUNTADMIN;
    SHOW USERS;

    --ALTER USER "dammifabz"
    --SET RSA_PUBLIC_KEY =
    --DESC USER "dammifabz";

    -- Use the administrator role to investigate authentication.
USE ROLE ACCOUNTADMIN;

-- Retrieve the underlying cause of the failed JWT authentication.
SELECT JSON_EXTRACT_PATH_TEXT(
    SYSTEM$GET_LOGIN_FAILURE_DETAILS(
        'f1b4d98e-d6c9-4b44-9bb9-d93718f6cf93'
    ),
    'errorCode'
) AS authentication_error;

-- Inspect the registered Snowflake user.
DESC USER "dammifabz";

-- Extract only the relevant authentication properties.
SELECT
    "property",
    "value"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "property" IN (
    'NAME',
    'LOGIN_NAME',
    'RSA_PUBLIC_KEY_FP',
    'DISABLED'
);


-- Establish the existing project environment.

USE WAREHOUSE COMPUTE_WH;
USE DATABASE DBT_PRACTICE;
USE SCHEMA DEV;


-- Confirm the active execution context.

SELECT
    CURRENT_DATABASE() AS database_name,
    CURRENT_SCHEMA() AS schema_name,
    CURRENT_WAREHOUSE() AS warehouse_name,
    CURRENT_ROLE() AS active_role;

    -- Identify existing raw data tables.

SHOW TABLES IN SCHEMA DBT_PRACTICE.RAW;


-- Identify existing dimensional and snapshot tables.

SHOW TABLES IN SCHEMA DBT_PRACTICE.DEV;


-- Identify staging and intermediate views.

SHOW VIEWS IN SCHEMA DBT_PRACTICE.DEV;

-- Compare customer counts across the existing pipeline.
-- COUNT(DISTINCT) helps identify potential duplicate IDs.

SELECT
    'RAW_CUSTOMER' AS pipeline_layer,
    COUNT(*) AS total_records,
    COUNT(DISTINCT customer_id) AS unique_customers
FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

UNION ALL

SELECT
    'STG_CUSTOMERS',
    COUNT(*),
    COUNT(DISTINCT customer_id)
FROM DBT_PRACTICE.DEV.STG_CUSTOMERs

UNION ALL

SELECT
    'DIM_CUSTOMER',
    COUNT(*),
    COUNT(DISTINCT customer_id)
FROM DBT_PRACTICE.DEV.DIM_CUSTOMER

UNION ALL

SELECT
    'DIM_CUSTOMER_INCREMENTAL',
    COUNT(*),
    COUNT(DISTINCT customer_id)
FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL;

-- Identify duplicate and missing customer identifiers.
-- A reliable customer dimension must have unique keys.

SELECT
    COUNT(*) AS total_records,

    COUNT(DISTINCT customer_id) AS unique_customer_ids,

    COUNT(customer_id)
        - COUNT(DISTINCT customer_id) AS duplicate_ids,

    COUNT_IF(customer_id IS NULL) AS missing_ids

FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL;

SHOW FILE FORMATS LIKE 'TRANSACTION_JSON_FORMAT'
IN SCHEMA DBT_PRACTICE.RAW;

SHOW STAGES LIKE 'TRANSACTION_STAGE'
IN SCHEMA DBT_PRACTICE.RAW

SELECT COUNT(*) AS raw_record_count
FROM DBT_PRACTICE.RAW.RAW_TRANSACTIONS;

LIST @DBT_PRACTICE.RAW.TRANSACTION_STAGE/historical/;

-- Read JSON objects directly from the internal stage.
-- $1 represents the first parsed field: the JSON object.

SELECT

    $1 AS raw_json,

    METADATA$FILENAME AS source_filename,

    METADATA$FILE_ROW_NUMBER AS source_row_number

FROM @DBT_PRACTICE.RAW.TRANSACTION_STAGE/historical/

(
    FILE_FORMAT => 'DBT_PRACTICE.RAW.TRANSACTION_JSON_FORMAT'
)

LIMIT 5;

-- Inspect nested JSON attributes before loading.
-- This is exploratory querying, not permanent transformation.

SELECT

    -- Extract top-level attributes.
    $1:transaction_id::VARCHAR AS transaction_id,

    $1:customer_id::VARCHAR AS customer_id,

    $1:transaction_date::VARCHAR AS transaction_date,

    -- Navigate into the nested payment object.
    $1:payment:method::VARCHAR AS payment_method,

    $1:payment:amount AS payment_amount,

    -- Navigate into the nested metadata object.
    $1:metadata:channel::VARCHAR AS transaction_channel,

    -- Count the number of products in the items array.
    ARRAY_SIZE($1:items) AS number_of_items

FROM @DBT_PRACTICE.RAW.TRANSACTION_STAGE/historical/

(
    FILE_FORMAT => 'DBT_PRACTICE.RAW.TRANSACTION_JSON_FORMAT'
)

LIMIT 10;

-- =====================================================
-- RAW TRANSACTION RECONCILIATION
-- =====================================================

-- Compare ingested records against the generator manifest.

SELECT

    -- Count all ingested historical records.
    COUNT(*) AS total_records,

    -- Count unique transaction business identifiers.
    COUNT(
        DISTINCT RAW_PAYLOAD:transaction_id::VARCHAR
    ) AS unique_transactions,

    -- Count unique source files.
    COUNT(
        DISTINCT SOURCE_FILENAME
    ) AS source_files,

    -- Identify missing transaction identifiers.
    COUNT_IF(
        NULLIF(
            TRIM(RAW_PAYLOAD:transaction_id::VARCHAR),
            ''
        ) IS NULL
    ) AS missing_transaction_ids

FROM DBT_PRACTICE.RAW.RAW_TRANSACTIONS

WHERE INGESTION_BATCH = 'HISTORICAL_BASELINE';

-- Count ingested records from each individual source file.
-- Compare these counts with the generation manifest.

SELECT

    SOURCE_FILENAME,

    COUNT(*) AS ingested_records,

    MIN(SOURCE_FILE_ROW_NUMBER) AS first_record,

    MAX(SOURCE_FILE_ROW_NUMBER) AS last_record

FROM DBT_PRACTICE.RAW.RAW_TRANSACTIONS

WHERE INGESTION_BATCH = 'HISTORICAL_BASELINE'

GROUP BY SOURCE_FILENAME

ORDER BY SOURCE_FILENAME;


-- Extract distinct customer identifiers from the JSON.

WITH transaction_customers AS (

    SELECT DISTINCT

        RAW_PAYLOAD:customer_id::VARCHAR AS customer_id

    FROM DBT_PRACTICE.RAW.RAW_TRANSACTIONS

    WHERE INGESTION_BATCH = 'HISTORICAL_BASELINE'

)


-- Identify transaction customers that do not exist
-- in our existing customer dimension.

SELECT

    transactions.customer_id

FROM transaction_customers AS transactions

LEFT JOIN DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL AS customers

    ON transactions.customer_id = customers.customer_id::VARCHAR

WHERE customers.customer_id IS NULL;


SELECT COUNT(*) AS total_records
FROM DBT_PRACTICE.RAW.RAW_TRANSACTIONS;

SELECT COUNT(*) AS total_product_lines
FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS;

-- Identify duplicate product-line business keys.
-- Each transaction can contain multiple product lines.

SELECT
    transaction_id,
    line_id,
    COUNT(*) AS record_count

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS

GROUP BY
    transaction_id,
    line_id

HAVING COUNT(*) > 1;

-- Validate the completeness of our product-line keys.

SELECT
    COUNT(*) AS total_product_lines,

    COUNT(DISTINCT transaction_id)
        AS unique_transactions,

    COALESCE(
        COUNT_IF(transaction_id IS NULL), 0
    ) AS missing_transaction_ids,

    COALESCE(
        COUNT_IF(line_id IS NULL), 0
    ) AS missing_line_ids,

    COALESCE(
        COUNT_IF(product_id IS NULL), 0
    ) AS missing_product_ids

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS;


-- Analyze product activity across each product category.
-- Include all transaction statuses for now.
SELECT
    product_category,

    COUNT(*) AS total_product_lines,

    COUNT(DISTINCT transaction_id)
        AS total_transactions,

    SUM(quantity) AS total_quantity,

    ROUND(AVG(unit_price), 2)
        AS average_unit_price,

    SUM(line_total) AS total_order_value

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS

GROUP BY product_category

-- Identify repeated transaction product-line identifiers.
-- Repeated records may indicate duplicate ingestion
-- or multiple versions of the same transaction.

SELECT
    transaction_id,
    line_id,
    COUNT(*) AS record_count

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS

GROUP BY
    transaction_id,
    line_id

HAVING COUNT(*) > 1

ORDER BY record_count DESC;

-- Identify invalid quantities, prices and line totals.
-- Negative values require investigation because
-- they may represent returns or invalid source data.

SELECT

    COUNT(*) AS total_product_lines,

    COUNT_IF(quantity IS NULL)
        AS missing_quantities,

    COUNT_IF(quantity <= 0)
        AS non_positive_quantities,

    COUNT_IF(unit_price IS NULL)
        AS missing_prices,

    COUNT_IF(unit_price < 0)
        AS negative_prices,

    COUNT_IF(line_total IS NULL)
        AS missing_line_totals

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS;


-- Confirm that each calculated line total
-- matches quantity multiplied by unit price.

SELECT
    transaction_id,
    line_id,
    quantity,
    unit_price,
    line_total,

    quantity * unit_price AS expected_line_total

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS

WHERE line_total IS DISTINCT FROM
      (quantity * unit_price);


-- Establish the product-category distribution.
-- will be meaningful for product analysis.
-- All transaction statuses are included for now.

SELECT

    product_category,

    COUNT(*) AS product_lines,

    COUNT(DISTINCT product_id)
        AS unique_products,

    SUM(quantity)
        AS total_quantity,

    SUM(line_total)
        AS gross_line_value

FROM DBT_PRACTICE.DEV.STG_TRANSACTION_ITEMS

GROUP BY product_category

ORDER BY gross_line_value DESC;


      -- Inspect the transaction-level staging view.
-- Identify available attributes for downstream
-- fact tables and Power BI measures.

SELECT *

FROM DBT_PRACTICE.DEV.STG_TRANSACTIONS

LIMIT 5;

-- Confirm the transaction-level grain.
-- Compare total records with unique transactions.

SELECT
    COUNT(*) AS total_records,

    COUNT(DISTINCT transaction_id)
        AS unique_transactions,

    COUNT_IF(transaction_id IS NULL)
        AS missing_transaction_ids

FROM DBT_PRACTICE.DEV.STG_TRANSACTIONS;

-- Retrieve the transaction staging schema.
-- Use the actual column names and data types
-- when building downstream intermediate models.

DESCRIBE VIEW DBT_PRACTICE.DEV.STG_TRANSACTIONS;

-- Identify the actual transaction statuses
-- and currencies available for financial reporting.

SELECT

    normalized_status,
    currency,

    COUNT(*) AS total_transactions,

    SUM(payment_amount) AS total_payment_amount,

    SUM(gross_line_value) AS total_gross_line_value

FROM DBT_PRACTICE.DEV.INT_TRANSACTIONS

GROUP BY
    normalized_status,
    currency

ORDER BY total_transactions DESC;

-- Validate the enriched product-line grain,
-- transaction matching and completed revenue.

SELECT

    COUNT(*) AS total_product_lines,

    COUNT(DISTINCT transaction_id)
        AS unique_transactions,

    COALESCE(
        COUNT_IF(has_missing_transaction), 0
    ) AS unmatched_product_lines,

    SUM(quantity)
        AS total_quantity,

    SUM(line_total)
        AS gross_line_value,

    SUM(completed_line_revenue)
        AS completed_product_revenue,

    SUM(completed_quantity)
        AS completed_units_sold

FROM DBT_PRACTICE.DEV.INT_TRANSACTION_ITEMS;

-- Validate product counts and surrogate-key uniqueness.

SELECT

    product_category,

    COUNT(*) AS total_products,

    COUNT(DISTINCT product_key)
        AS unique_product_keys

FROM DBT_PRACTICE.DEV.DIM_PRODUCT

GROUP BY product_category

ORDER BY product_category;

DESCRIBE TABLE DBT_PRACTICE.DEV.DIM_CUSTOMER;

-- Validate calendar continuity and key uniqueness.

SELECT

    MIN(calendar_date) AS earliest_date,

    MAX(calendar_date) AS latest_date,

    COUNT(*) AS total_dates,

    COUNT(DISTINCT date_key)
        AS unique_date_keys,

    COUNT(*) - COUNT(DISTINCT date_key)
        AS duplicate_date_keys,

    DATEDIFF(
        'day',
        MIN(calendar_date),
        MAX(calendar_date)
    ) + 1 - COUNT(DISTINCT calendar_date)
        AS missing_dates

FROM DBT_PRACTICE.DEV.DIM_DATE;

-- Validate product-line grain, financial totals
-- and dimension relationship coverage.

SELECT

    COUNT(*) AS total_product_lines,

    COUNT(DISTINCT transaction_item_key)
        AS unique_item_keys,

    COUNT(DISTINCT transaction_id)
        AS unique_transactions,

    SUM(quantity)
        AS total_quantity,

    SUM(completed_quantity)
        AS completed_units_sold,

    SUM(line_total)
        AS gross_line_value,

    SUM(completed_line_revenue)
        AS completed_product_revenue,

    SUM(unsuccessful_line_value)
        AS unsuccessful_product_value,

    COALESCE(
        COUNT_IF(has_missing_customer), 0
    ) AS missing_customer_keys,

    COALESCE(
        COUNT_IF(has_missing_product), 0
    ) AS missing_product_keys,

    COALESCE(
        COUNT_IF(has_missing_date), 0
    ) AS missing_date_keys,

    COALESCE(
        COUNT_IF(has_missing_transaction), 0
    ) AS unmatched_product_lines

FROM DBT_PRACTICE.DEV.FCT_TRANSACTION_ITEMS;




-- =====================================================
-- FINAL FACT TABLE RECONCILIATION
-- PURPOSE: Confirm financial consistency, fact grain
-- and dimension relationship coverage before Power BI.
-- =====================================================


-- 1. Aggregate the transaction-level fact.

WITH transaction_summary AS (

    SELECT

        COUNT(*) AS transaction_count,

        COUNT(DISTINCT transaction_key)
            AS unique_transaction_keys,

        SUM(payment_amount)
            AS gross_transaction_value,

        SUM(completed_revenue)
            AS transaction_revenue,

        SUM(unsuccessful_transaction_value)
            AS unsuccessful_transaction_value,

        SUM(total_quantity)
            AS transaction_quantity,

        COUNT_IF(is_completed)
            AS completed_transactions,

        COALESCE(
            COUNT_IF(has_missing_customer), 0
        ) AS missing_customer_keys,

        COALESCE(
            COUNT_IF(has_missing_date), 0
        ) AS missing_date_keys

    FROM DBT_PRACTICE.DEV.FCT_TRANSACTIONS

),


-- 2. Aggregate the product-line fact independently.
-- This avoids joining facts at different grains
-- and accidentally multiplying financial values.

item_summary AS (

    SELECT

        COUNT(*) AS product_line_count,

        COUNT(DISTINCT transaction_item_key)
            AS unique_item_keys,

        COUNT(DISTINCT transaction_id)
            AS unique_transactions,

        SUM(line_total)
            AS gross_product_value,

        SUM(completed_line_revenue)
            AS product_revenue,

        SUM(unsuccessful_line_value)
            AS unsuccessful_product_value,

        SUM(quantity)
            AS product_quantity,

        SUM(completed_quantity)
            AS completed_units_sold,

        COALESCE(
            COUNT_IF(has_missing_customer), 0
        ) AS missing_customer_keys,

        COALESCE(
            COUNT_IF(has_missing_product), 0
        ) AS missing_product_keys,

        COALESCE(
            COUNT_IF(has_missing_date), 0
        ) AS missing_date_keys,

        COALESCE(
            COUNT_IF(has_missing_transaction), 0
        ) AS unmatched_product_lines

    FROM DBT_PRACTICE.DEV.FCT_TRANSACTION_ITEMS

),


-- 3. Compare financial values per transaction.
-- Aggregate product lines before joining to headers.

item_totals AS (

    SELECT

        transaction_id,

        SUM(line_total) AS item_total

    FROM DBT_PRACTICE.DEV.FCT_TRANSACTION_ITEMS

    GROUP BY transaction_id

),


-- 4. Identify individual transaction mismatches.
-- FULL OUTER JOIN also detects missing transactions
-- on either side of the reconciliation.

transaction_reconciliation AS (

    SELECT

        COALESCE(

            COUNT_IF(

                transactions.transaction_id IS NULL

                OR items.transaction_id IS NULL

                OR transactions.payment_amount
                    IS DISTINCT FROM items.item_total

            ), 0

        ) AS mismatched_transactions

    FROM DBT_PRACTICE.DEV.FCT_TRANSACTIONS AS transactions

    FULL OUTER JOIN item_totals AS items

        ON transactions.transaction_id
            = items.transaction_id

)


-- 5. Compare the independently aggregated results.
-- Every difference and missing-key count should be zero.

SELECT

    transactions.transaction_count,

    items.product_line_count,

    transactions.transaction_count
        - transactions.unique_transaction_keys
        AS duplicate_transaction_keys,

    items.product_line_count
        - items.unique_item_keys
        AS duplicate_item_keys,

    transactions.transaction_count
        - items.unique_transactions
        AS transaction_count_difference,

    transactions.gross_transaction_value
        - items.gross_product_value
        AS gross_value_difference,

    transactions.transaction_revenue
        - items.product_revenue
        AS revenue_difference,

    transactions.unsuccessful_transaction_value
        - items.unsuccessful_product_value
        AS unsuccessful_value_difference,

    transactions.transaction_quantity
        - items.product_quantity
        AS quantity_difference,

    transactions.missing_customer_keys
        AS header_missing_customers,

    items.missing_customer_keys
        AS item_missing_customers,

    transactions.missing_date_keys
        AS header_missing_dates,

    items.missing_date_keys
        AS item_missing_dates,

    items.missing_product_keys,

    items.unmatched_product_lines,

    reconciliation.mismatched_transactions

FROM transaction_summary AS transactions

CROSS JOIN item_summary AS items

CROSS JOIN transaction_reconciliation AS reconciliation;


-- PURPOSE: Identify the root cause of missing
-- customer relationships without inspecting
-- the entire customer pipeline.

SELECT

    transactions.transaction_id,
    transactions.customer_id,

    transactions.transaction_status,
    transactions.completed_revenue,

    -- Determine where the customer relationship
    -- stopped being available.

    CASE

        WHEN transactions.customer_id IS NULL
            THEN 'Missing customer ID'

        WHEN TRY_TO_NUMBER(
            transactions.customer_id
        ) IS NULL
            THEN 'Invalid customer ID'

        WHEN EXISTS (

            SELECT 1

            FROM DBT_PRACTICE.DEV.STG_CUSTOMERS
                AS customers

            WHERE customers.customer_id =
                TRY_TO_NUMBER(transactions.customer_id)

        )
            THEN 'Customer exists in staging'

        ELSE 'Customer absent from staging'

    END AS missing_customer_reason

FROM DBT_PRACTICE.DEV.FCT_TRANSACTIONS
    AS transactions

WHERE transactions.has_missing_customer = TRUE

ORDER BY transactions.customer_id;

SELECT

    CURRENT_USER() AS username,

    CURRENT_ACCOUNT() AS account_identifier,

    CURRENT_ROLE() AS current_role,

    CURRENT_WAREHOUSE() AS warehouse;


-- Display existing API integrations in Snowflake.
-- This is a read-only operation.

SHOW API INTEGRATIONS;

DESC API INTEGRATION "DBT_coding_practice";
SHOW GIT REPOSITORIES IN ACCOUNT;