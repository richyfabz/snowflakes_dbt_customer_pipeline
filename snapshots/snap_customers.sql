-- Purpose:
-- Maintain historical versions of customer records
-- using Slowly Changing Dimension Type 2.

{% snapshot snap_customers %}

-- Configure the snapshot destination and change detection.
{{
    config(
        target_database='DBT_PRACTICE',
        target_schema='DEV',
        unique_key='customer_id',
        strategy='timestamp',
        updated_at='updated_at'
    )
}}

-- Retrieve customer attributes directly from the raw source.
-- Avoid calculated attributes that change independently
-- of actual customer information.

SELECT
    customer_id,
    customer_name,
    email,
    country,
    status,
    created_at,
    updated_at

FROM {{ source('raw', 'raw_customer') }}

{% endsnapshot %}