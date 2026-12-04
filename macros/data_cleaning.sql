--Define a reusable macro to clean emails
{%macro clean_email(email_column_name)%}

NULLIF(
LOWER(TRIM({{email_column_name}})), ''
)

{%endmacro%}

--Define a reusable macro to standardise names
{%macro clean_name(name_column)%}

NULLIF(TRIM({{name_column}}), '')

{%endmacro%}

-- Standardize categorical attributes

{%macro standardize_category(
    column_name,
    case_type = 'upper',
    default_value = 'UNKNOWN'
)%}

    COALESCE(
    NULLIF(
        {% if case_type == 'upper' %}
        UPPER(TRIM({{column_name}}))
        
        {% elif case_type == 'lower' %}
        LOWER(TRIM({{column_name}}))
        
        {% elif case_type == 'title' %}
        INITCAP(TRIM({{column_name}}))

        {% else %}
        
        TRIM({{column_name}})
        
       {% endif %},

            ''
        ),

        '{{ default_value }}'

    )
    
    {% endmacro %}