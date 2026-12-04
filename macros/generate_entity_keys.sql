{% macro generated_entity_key(
    column_name,
    entity_name
) %}

    MD5(
        '{{ entity_name }}'
        || '|'
        || CAST({{ column_name }} AS VARCHAR)
    )

{% endmacro %}