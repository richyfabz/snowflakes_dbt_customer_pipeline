-- MODEL: DIM_DATE
-- GRAIN: One row per calendar date.

{{ config(materialized='table') }}

-- 1. DETERMINE THE REQUIRED DATE RANGE
WITH date_bounds AS (

    SELECT
        -- First day of the earliest transaction year.

        DATE_TRUNC(
            'year',
            MIN(transaction_day)
        )::DATE AS start_date,


        -- Last day of the latest transaction year.

        LAST_DAY(
            MAX(transaction_day),
            'year'
        ) AS end_date

    FROM {{ ref('int_transactions') }}

),


-- =====================================================
-- 2. GENERATE CONTINUOUS NUMERIC OFFSETS
-- =====================================================

date_offsets AS (

    SELECT

        -- Generate consecutive numbers starting from 0.
        -- ROW_NUMBER prevents gaps in the sequence.

        ROW_NUMBER() OVER (
            ORDER BY SEQ4()
        ) - 1 AS day_offset

    -- Generate enough rows for approximately 100 years.

    FROM TABLE(
        GENERATOR(ROWCOUNT => 36600)
    )

),


-- =====================================================
-- 3. GENERATE THE CALENDAR DATES
-- =====================================================

calendar AS (

    SELECT

        -- Add each numeric offset to the start date.

        DATEADD(
            'day',
            offsets.day_offset,
            bounds.start_date
        )::DATE AS calendar_date

    FROM date_bounds AS bounds

    CROSS JOIN date_offsets AS offsets

    -- Prevent dates from exceeding the required range.

    WHERE offsets.day_offset <= DATEDIFF(
        'day',
        bounds.start_date,
        bounds.end_date
    )

),


-- =====================================================
-- 4. CREATE ANALYTICAL DATE ATTRIBUTES
-- =====================================================

final AS (

    SELECT

        -- Generate an integer date key: YYYYMMDD.
        -- Example: 20261214.

        TO_NUMBER(
            TO_CHAR(calendar_date, 'YYYYMMDD')
        ) AS date_key,

        calendar_date,


        -- Year and quarter attributes.

        YEAR(calendar_date) AS calendar_year,

        QUARTER(calendar_date) AS quarter_number,

        'Q' || QUARTER(calendar_date)
            AS quarter_name,


        -- Month attributes.

        MONTH(calendar_date) AS month_number,

        MONTHNAME(calendar_date) AS month_name,

        TO_CHAR(calendar_date, 'YYYY-MM')
            AS year_month,

        -- Numeric column for chronological sorting.

        YEAR(calendar_date) * 100
            + MONTH(calendar_date)
            AS year_month_sort,

        DATE_TRUNC(
            'month',
            calendar_date
        )::DATE AS month_start_date,


        -- ISO week attributes.

        WEEKISO(calendar_date) AS week_number,

        YEAROFWEEKISO(calendar_date) AS iso_week_year,


        -- Daily attributes.

        DAY(calendar_date) AS day_of_month,

        DAYOFWEEKISO(calendar_date)
            AS day_of_week_number,

        DAYNAME(calendar_date) AS day_name,


        -- Identify Saturdays and Sundays.

        DAYOFWEEKISO(calendar_date) IN (6, 7)
            AS is_weekend,


        -- Classify weekdays and weekends.

        CASE

            WHEN DAYOFWEEKISO(calendar_date) IN (6, 7)
                THEN 'Weekend'

            ELSE 'Weekday'

        END AS day_type

    FROM calendar

)
-- 5. EXPOSE THE DATE DIMENSION
SELECT *
FROM final;