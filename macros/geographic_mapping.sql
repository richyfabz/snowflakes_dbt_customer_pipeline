{# Classify geographical mapping results.
   Distinguish missing country information from
   unsuccessful reference mappings. #}

{% macro geographic_mapping_status(
    country_column,
    country_code_column,
    alpha3_column
) %}

    CASE

        -- Identify missing or unknown country information.
        WHEN {{ country_column }} IS NULL
            OR TRIM({{ country_column }}) = ''
            OR UPPER(TRIM({{ country_column }})) = 'UNKNOWN'
            OR {{ alpha3_column }} = 'UNK'
            THEN 'UNKNOWN'

        -- Identify countries without a reference match.
        WHEN {{ country_code_column }} IS NULL
            THEN 'UNMATCHED'

        -- Identify successfully mapped known countries.
        ELSE 'MATCHED'

    END

{% endmacro %}