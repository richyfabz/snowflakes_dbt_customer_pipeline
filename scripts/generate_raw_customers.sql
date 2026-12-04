-- this script generates 1000 unique id for customers
MERGE INTO DBT_PRACTICE.RAW.RAW_CUSTOMER AS target

USING (

    WITH generated_ids AS (

        SELECT
            ROW_NUMBER() OVER (
                ORDER BY SEQ4()
            ) AS row_id

        FROM TABLE(GENERATOR(ROWCOUNT => 1000))

    ),

    customer_data AS (

        SELECT
            row_id,

            1000 + row_id AS customer_id,

            CONCAT(
                GET(
                    ARRAY_CONSTRUCT(
                        'Ada', 'Kofi', 'John',
                        'Mary', 'David', 'Sarah',
                        'James', 'Aisha', 'Daniel',
                        'Grace', 'Michael'
                    ),
                    MOD(row_id, 11)
                )::VARCHAR,

                ' ',

                GET(
                    ARRAY_CONSTRUCT(
                        'Okafor', 'Mensah', 'Smith',
                        'Johnson', 'Williams', 'Cole',
                        'Adeyemi', 'Brown', 'Bello',
                        'Wilson', 'Osei', 'Davis',
                        'Taylor'
                    ),
                    MOD(row_id, 13)
                )::VARCHAR

            ) AS customer_name,

            CONCAT(
                'customer',
                1000 + row_id,
                '@example.com'
            ) AS email,

            GET(
                ARRAY_CONSTRUCT(
                    'Nigeria',
                    'Ghana',
                    'United Kingdom',
                    'Kenya',
                    'South Africa',
                    'United States',
                    'Canada'
                ),
                MOD(row_id, 7)
            )::VARCHAR AS country,

            CASE
                WHEN MOD(row_id, 10) < 6
                    THEN 'ACTIVE'
                WHEN MOD(row_id, 10) < 8
                    THEN 'INACTIVE'
                ELSE 'PENDING'
            END AS status,

            DATEADD(
                DAY,
                -MOD(row_id, 365),
                '2026-11-27'::TIMESTAMP_NTZ
            ) AS created_at

        FROM generated_ids

    )

    SELECT
        customer_id,

        CASE
            WHEN MOD(row_id, 5) = 0
                THEN CONCAT('  ', customer_name, '  ')
            ELSE customer_name
        END AS customer_name,

        CASE
            WHEN MOD(row_id, 10) = 0
                THEN NULL
            WHEN MOD(row_id, 10) IN (1, 2, 3)
                THEN UPPER(email)
            ELSE email
        END AS email,

        CASE
            WHEN MOD(row_id, 20) = 0
                THEN NULL
            WHEN MOD(row_id, 4) = 1
                THEN LOWER(country)
            ELSE country
        END AS country,

        CASE
            WHEN MOD(row_id, 20) = 1
                THEN NULL
            WHEN MOD(row_id, 3) = 0
                THEN LOWER(status)
            ELSE status
        END AS status,

        created_at,

        DATEADD(
            HOUR,
            MOD(row_id, 24),
            created_at
        ) AS updated_at

    FROM customer_data

) AS source


ON target.customer_id = source.customer_id

WHEN NOT MATCHED THEN

    INSERT (
        customer_id,
        customer_name,
        email,
        country,
        status,
        created_at,
        updated_at
    )

    VALUES (
        source.customer_id,
        source.customer_name,
        source.email,
        source.country,
        source.status,
        source.created_at,
        source.updated_at
    );

    SELECT 
   COUNT(*) AS total_rcords,
   COUNT(DISTINCT customer_id) AS unique_customer_id,
    COUNT(*) - COUNT(DISTINCT customer_id) AS excess_or_null_records
    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;

    --This checks to see how many null value exist per defined column
    SELECT 
    COUNT(*) AS total_record,
    COUNT_IF(email IS NULL) AS missing_emails,
    COUNT_IF(country IS NULL) AS missing_country,
    COUNT_IF(status IS NULL) AS missing_status,
    COUNT_IF(customer_id IS NULL) AS missing_customer_id
    FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;

    --this checks for inconsistency in the data type format
    SELECT
    COUNT_IF(
        customer_name <> TRIM(customer_name)
    ) AS names_with_whitespace,

    COUNT_IF(
        email <> LOWER(TRIM(email))
    ) AS inconsistent_emails,

    COUNT_IF(
        country <> INITCAP(TRIM(country))
    ) AS inconsistent_countries,

    COUNT_IF(
        status <> UPPER(TRIM(status))
    ) AS inconsistent_status

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;

SELECT
country,
COUNT(*) AS total_customer
FROM DBT_PRACTICE.RAW.RAW_CUSTOMER
GROUP BY country
ORDER BY total_customer DESC;


--This validate transformation
SELECT
COUNT(*) AS total_records,
COUNT_IF(customer_name <> TRIM(customer_name)) AS unclean_name,
COUNT_IF(email<> LOWER(TRIM(email))) AS unclean_emails,
COUNT_IF(country <> INITCAP(TRIM(country))) AS unclean_country,
COUNT_IF(status <> UPPER(TRIM(status))) AS unclean_status,
COUNT_IF(country IS NULL) AS missing_country,
COUNT_IF(status IS NULL) AS missing_status,
COUNT_IF(email IS NULL) AS missing_emails,
FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;

SELECT * FROM DBT_PRACTICE.RAW.RAW_CUSTOMER;

-- Confirm record count across both raw table and view table
SELECT 
'RAW_CUSTOMER' AS data_layer,
COUNT(*) AS total_records
FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

UNION ALL

SELECT
'STAG_CUSTOMERS' AS data_layer,
COUNT(*) AS total_records
FROM DBT_PRACTICE.DEV.STG_CUSTOMERS;


-- This does a proper before-and-after validation
SELECT
    'RAW' AS data_layer,

    COUNT(*) AS total_records,

    COUNT(DISTINCT customer_id) AS unique_customers,

    COALESCE(COUNT_IF(
        customer_name <> TRIM(customer_name)
    ), 0) AS unclean_names,

    COALESCE(COUNT_IF(
        email <> LOWER(TRIM(email))
    ), 0) AS unclean_emails,

    COALESCE(COUNT_IF(
        country <> INITCAP(TRIM(country))
    ), 0) AS unclean_country,

    COALESCE(COUNT_IF(
        status <> UPPER(TRIM(status))
    ), 0) AS unclean_status,

    COALESCE(COUNT_IF(country IS NULL), 0)
        AS missing_country,

    COALESCE(COUNT_IF(status IS NULL), 0)
        AS missing_status,

    COALESCE(COUNT_IF(email IS NULL), 0)
        AS missing_emails

FROM DBT_PRACTICE.RAW.RAW_CUSTOMER

UNION ALL

SELECT
    'STAGING' AS data_layer,

    COUNT(*) AS total_records,

    COUNT(DISTINCT customer_id) AS unique_customers,

    COALESCE(COUNT_IF(
        customer_name <> TRIM(customer_name)
    ), 0) AS unclean_names,

    COALESCE(COUNT_IF(
        email <> LOWER(TRIM(email))
    ), 0) AS unclean_emails,

    COALESCE(COUNT_IF(
        country <> INITCAP(TRIM(country))
    ), 0) AS unclean_country,

    COALESCE(COUNT_IF(
        status <> UPPER(TRIM(status))
    ), 0) AS unclean_status,

    COALESCE(COUNT_IF(country IS NULL), 0)
        AS missing_country,

    COALESCE(COUNT_IF(status IS NULL), 0)
        AS missing_status,

    COALESCE(COUNT_IF(email IS NULL), 0)
        AS missing_emails

FROM DBT_PRACTICE.DEV.STG_CUSTOMERS;

-- this checks that the timestamp are not missing
SELECT
    COUNT(*) AS total_records,

    COALESCE(COUNT_IF(
        created_at IS NULL
    ), 0) AS missing_created_at,

    COALESCE(COUNT_IF(
        updated_at IS NULL
    ), 0) AS missing_updated_at,

    COALESCE(COUNT_IF(
        updated_at < created_at
    ), 0) AS invalid_timestamp_sequence,

    COALESCE(COUNT_IF(
        created_at > CURRENT_TIMESTAMP()
    ), 0) AS future_creation_dates

FROM DBT_PRACTICE.DEV.STG_CUSTOMERS;

SELECT
    status,
    COUNT(*) AS total_customers
FROM DBT_PRACTICE.DEV.STG_CUSTOMERS
GROUP BY status
ORDER BY total_customers DESC;

INSERT INTO DBT_PRACTICE.RAW.RAW_CUSTOMER (
    customer_id,
    customer_name,
    email,
    country,
    status,
    created_at,
    updated_at
)
VALUES (
    2001,
    '   James Smith   ',
    'JAMES@EXAMPLE.COM',
    'nIGERIA',
    NULL,
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP()
);

-- This shows that inserted data in the raw table can be transformed once the view is queried
    SELECT * FROM DBT_PRACTICE.RAW.RAW_CUSTOMER WHERE customer_id = 2001;
    
    SELECT * FROM DBT_PRACTICE.DEV.STG_CUSTOMERS WHERE customer_id = 2001;

    SELECT
    COUNT(*) AS total_records,

    COALESCE(COUNT_IF(created_at IS NULL), 0)
        AS missing_created_at,

    COALESCE(COUNT_IF(updated_at IS NULL), 0)
        AS missing_updated_at,

    COALESCE(COUNT_IF(updated_at < created_at), 0)
        AS invalid_timestamp_sequence

FROM DBT_PRACTICE.DEV.STG_CUSTOMERS;
    
    