{# Generate a reusable incremental timestamp filter.
   Accept a timestamp column and configurable lookback days.
   Only call this macro during incremental execution. #}

{% macro incremental_watermark(
    timestamp_column,
    lookback_days=3
) %}

    -- Compare the source timestamp against a historical
    -- boundary calculated from the destination watermark.

    {{ timestamp_column }} >= (

        SELECT

            DATEADD(
                day,
                -{{ lookback_days }},

                -- Provide a fallback if the destination
                -- exists but contains no valid timestamps.

                COALESCE(
                    MAX({{ timestamp_column }}),
                    '1900-01-01'::TIMESTAMP_NTZ
                )
            )

        -- Reference the current incremental destination.

        FROM {{ this }}

    )

{% endmacro %}