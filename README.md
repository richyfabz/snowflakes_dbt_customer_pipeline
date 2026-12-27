# CommerceIQ | Snowflake, dbt & Power BI

**End-to-end customer, transaction and product analytics**

An analytics engineering portfolio project that transforms synthetic customer records and nested transaction JSON into analytics-ready dimensional models in Snowflake, then delivers an interactive Power BI report for executive, customer and sales analysis.

The project extends the original customer ELT pipeline with transaction processing, product-line normalization, financial reconciliation and a multi-fact BI semantic model. It demonstrates both the engineering required to make data reliable and the reporting design required to make that data useful.

**Stack:** Python · SQL · Snowflake · dbt · Jinja · Power BI · DAX · Git

## Project outcomes

| Metric | Validated / reported dataset |
| :--- | ---: |
| Total transactions | 20,000 |
| Completed transactions | 18,022 |
| Transaction completion rate | 90.11% |
| Completed revenue | $6,311,428 |
| Average order value | $350.21 |
| Completed units sold | 107,973 |
| Distinct products | 60 |
| Purchasing customers | 872 |

These values describe the synthetic dataset used during the report build, with no slicer selection. They are illustrative portfolio results, not actual business performance. Values can change when the source data is regenerated or refreshed.

## 1. Architecture

![CommerceIQ end-to-end architecture](assets/architecture.png)

[View the scalable SVG architecture](assets/architecture.svg)

The pipeline follows an ELT approach: source records are loaded into Snowflake before transformation. dbt organizes the SQL transformation logic into staging, intermediate and mart layers. Power BI consumes the analytical marts rather than querying raw JSON directly.

| Layer | Responsibility |
| --- | --- |
| Data generation | Produce synthetic customer records, customer changes and nested transaction JSON. |
| Raw | Retain source data and ingestion metadata for traceability. |
| Staging | Clean customer records, extract nested JSON attributes, safely cast fields and flatten product arrays. |
| Intermediate | Enrich customers, resolve transaction records, apply business rules and reconcile header totals against product lines. |
| Marts | Create reusable fact and dimension tables with deterministic surrogate keys. |
| Business intelligence | Import curated data into Power BI and build measures, hierarchies and interactive reports. |

### Customer pipeline

The original customer processing workflow remains part of the project:

- Standardize customer attributes, handle missing values and derive customer features.
- Enrich geographic attributes using the country-code seed.
- Maintain a full-refresh current-state customer dimension and a separate incremental customer dimension using a watermark, lookback window and merge strategy.
- Track historical changes separately through the dbt SCD Type 2 customer snapshot.
- Simulate incremental batches, late-arriving records and customer changes to exercise the pipeline.

The snapshot reads the raw customer source independently. The two customer dimension models consume the enriched intermediate customer model independently; the Power BI report uses the current-state dimension, not a historical as-of join.

### Transaction pipeline

Transaction payloads contain a transaction identifier, customer identifier, payment object, metadata object and an array of purchased items.

1. `stg_transactions` extracts transaction-level attributes, payment amounts, status, timestamps, device and channel.
2. `stg_transaction_items` uses Snowflake `LATERAL FLATTEN` to expand each product array into individual product lines. It preserves the array index and ingestion metadata, uses safe numeric casting and computes quantity × unit price.
3. `int_transactions` resolves transaction records, aggregates basket metrics, standardizes statuses and checks payment amounts against item totals.
4. `int_transaction_items` attaches transaction context to the product-line records and retains data-quality indicators.
5. The marts generate analytical dimensions and facts using the existing reusable surrogate-key macro and explicit grain definitions.

The raw-to-staging layer does not silently replace invalid financial amounts with zero. Failed and cancelled transactions are separated from realized revenue by explicit business rules in the analytical layer.

## 2. Data modeling

The Power BI semantic model is a **fact constellation** (two star schemas sharing conformed dimensions), designed to preserve the distinct grain of transaction headers and transaction product lines.

| Model | Grain | Purpose |
| --- | --- | --- |
| `dim_customer` | One row per customer | Customer profile, segment, lifecycle and geography |
| `dim_date` | One row per calendar day | Consistent date filtering and reporting hierarchies |
| `dim_product` | One row per product | Product and category breakdown |
| `fct_transactions` | One row per transaction | Order counts, payment amounts, completed revenue and status |
| `fct_transaction_items` | One row per transaction product line | Line revenue, quantities, product performance and basket detail |

| Dimension (one side) | Fact (many side) | Join key |
| --- | --- | --- |
| DIM_CUSTOMER | FCT_TRANSACTIONS | CUSTOMER_KEY |
| DIM_CUSTOMER | FCT_TRANSACTION_ITEMS | CUSTOMER_KEY |
| DIM_DATE | FCT_TRANSACTIONS | DATE_KEY |
| DIM_DATE | FCT_TRANSACTION_ITEMS | DATE_KEY |
| DIM_PRODUCT | FCT_TRANSACTION_ITEMS | PRODUCT_KEY |

Relationships are one-to-many, with single-direction filtering from dimensions to facts. The date dimension is marked as a date table. There is no direct fact-to-fact relationship.

**Why two facts?** Joining order headers to every product line and summing their payment amounts would inflate revenue. Executive order metrics therefore use the transaction fact, while product-level financial and quantity metrics use the product-line fact. A product filter affects the line fact, not the header fact, unless a specifically designed measure handles that context.

## 3. Power BI report

[Power BI project file (.pbix)](PowerBI/) · [Report screenshots](assets/)

The report uses a light visual palette, consistent KPI cards and collapsible navigation/filter panels. Three principal pages are supported by a customer-specific drill-through page.

### Executive Overview

![Executive Overview](assets/executive-overview.png)

A high-level view of business performance:

- Total revenue, average order value, transaction volume, units sold and completion rate.
- Chronologically ordered revenue performance trend.
- Transaction status distribution.
- Revenue by product category and customer country, with hierarchical exploration.

### Customer Intelligence & Analytics

![Customer Intelligence & Analytics](assets/customer-analytics.png)

A customer-focused view designed to identify valuable segments and purchasing behavior:

- Total, active and purchasing customers; revenue per customer and average order value.
- Segment performance and geographical customer distribution.
- Customer leaderboard with conditional formatting.
- Account-status distribution and customer-specific drill-through.

### Product & Sales Intelligence

![Product & Sales Intelligence](assets/product-sales.png)

A product and operational performance view:

- Revenue, average order value, product count, average selling price and unsuccessful transaction rate.
- Monthly failure and cancellation rate trends.
- Revenue and units-sold comparison using a combination chart.
- Revenue by device type and an expandable product performance matrix.

### Customer Profile & Insights — drill-through

![Customer Profile & Insights](assets/customer-profile.png)

Selecting a customer from the customer leaderboard opens a personalized analytical page showing the selected customer's profile, total revenue, orders, average order value, units purchased, spending trend, product-category preferences and transaction-level detail. A back action returns to the originating page.

### Report interactions and UX

- Dedicated DAX measure table and reusable business metrics.
- Date, product and geographical hierarchies with drill-down.
- Customer-level drill-through with dynamic profile context.
- Page-specific bookmarks and selection groups for collapsible navigation and filter panels.
- SVG navigation icons and reset-filter buttons.
- Synchronized slicers across the three main report pages.
- Cross-filtering and chronologically sorted date visuals.

## 4. Business measures

The semantic model distinguishes actual completed sales from attempted transaction value.

| Measure | Business definition |
| --- | --- |
| Total revenue | Sum of completed transaction revenue |
| Product revenue | Sum of completed product-line revenue |
| Total transactions | Count of transaction headers |
| Average order value | Completed revenue ÷ completed transactions |
| Units sold | Sum of completed product-line quantities |
| Transaction completion rate | Completed transactions ÷ all transactions |
| Failure / cancellation rate | Respective status count ÷ all transactions |
| Revenue per purchasing customer | Completed revenue ÷ customers who made completed purchases |
| Average selling price | Completed product revenue ÷ completed units |

Representative DAX using the physical fact columns:

```dax
// Header-level revenue; never sum this column at product-line grain.
Total Revenue =
SUM ( FCT_TRANSACTIONS[COMPLETED_REVENUE] )

// Product revenue responds to the product dimension.
Product Revenue =
SUM ( FCT_TRANSACTION_ITEMS[COMPLETED_LINE_REVENUE] )

// Count transaction records at their intended one-row-per-order grain.
Total Transactions =
COUNTROWS ( FCT_TRANSACTIONS )

// Completed orders only.
Completed Transactions =
CALCULATE (
    [Total Transactions],
    FCT_TRANSACTIONS[IS_COMPLETED] = TRUE ()
)

// Revenue per completed order, with division-by-zero protection.
Average Order Value =
DIVIDE ( [Total Revenue], [Completed Transactions] )
```

These are representative implementations of the business logic, rather than a full export of every measure from the PBIX file.

## 5. Data quality and engineering decisions

Validation was carried out in Snowflake before importing the marts into Power BI. The [SQL validation script](data_validation.sql) records reconciliation and inspection queries used throughout development.

| Validation area | Checks performed |
| --- | --- |
| Grain and uniqueness | Customer, product, date, transaction and product-line keys at their intended grain |
| JSON transformation | Compare source array sizes with expanded product lines |
| Financial accuracy | Reconcile payment amounts with line totals; reconcile completed and unsuccessful values |
| Quantity accuracy | Compare basket quantities and product-line quantities |
| Referential integrity | Inspect missing customer, product, date and transaction references |
| Report accuracy | Verify KPI values against Snowflake results; test slicers, drill-through and date ordering |

The final relationship checks returned zero missing references after rebuilding the current customer dimension and affected facts. Selected reconciliation checks also returned zero discrepancies.

Important implementation decisions:

- **Deterministic keys:** reuse the project's entity-key macro instead of introducing an unrelated key strategy.
- **Traceability:** preserve source filename, file row number, content key, ingestion timestamp and batch identifiers.
- **Separate history and current state:** retain customer history in the snapshot without introducing multiple customer rows into the BI dimension.
- **Explicit revenue rules:** completed transactions generate recognized revenue; failed and cancelled payment values remain available for operational analysis.
- **No artificial item records:** empty product arrays do not create placeholder product lines.

## 6. Repository structure

```text
snowflakes_dbt_customer_pipeline/
├── assets/
│   ├── architecture.png
│   ├── architecture.svg
│   └── report screenshots
├── PowerBI/
│   └── Power BI report (.pbix)
├── models/
│   ├── staging/
│   │   ├── _sources.yml
│   │   ├── stg_connection_test.sql
│   │   ├── stg_customers.sql
│   │   ├── stg_transactions.sql
│   │   └── stg_transaction_items.sql
│   ├── intermediate/
│   │   ├── int_customer_enriched.sql
│   │   ├── int_transactions.sql
│   │   └── int_transaction_items.sql
│   └── marts/
│       ├── dim_customer.sql
│       ├── dim_customer_incremental.sql
│       ├── dim_date.sql
│       ├── dim_product.sql
│       ├── fct_transactions.sql
│       └── fct_transaction_items.sql
├── macros/
│   ├── data_cleaning.sql
│   ├── generate_entity_keys.sql
│   ├── geographic_mapping.sql
│   └── incremental_watermark.sql
├── seeds/
│   └── country_code.csv
├── snapshots/
│   └── snap_customers.sql
├── scripts/
│   ├── snowflake_setup.sql
│   ├── generate_raw_customers.sql
│   ├── simulate_customer_changes.sql
│   ├── simulate_incremental_batch.sql
│   └── simulate_late_arriving_data.sql
├── generate_transactions.py
├── data_validation.sql
├── dbt_project.yml
├── packages.yml
├── .gitignore
└── README.md
```

## 7. Running the project

### Prerequisites

- A Snowflake account with appropriate database, schema, warehouse and role permissions.
- Python and dbt Core with the Snowflake adapter, or an equivalent Snowflake dbt development environment.
- Power BI Desktop for opening and refreshing the report.

### Configure and build

Clone the repository and create an isolated Python environment:

```bash
# Clone the project.
git clone https://github.com/richyfabz/snowflakes_dbt_customer_pipeline.git
cd snowflakes_dbt_customer_pipeline

# Create and activate an isolated environment (macOS/Linux).
python -m venv .venv
source .venv/bin/activate

# Install the dbt adapter for Snowflake.
python -m pip install dbt-snowflake

# Install declared dbt packages.
dbt deps
```

1. Review [snowflake_setup.sql](scripts/snowflake_setup.sql), then provision the required Snowflake objects in your own environment.
2. Configure a local dbt profile matching the profile in `dbt_project.yml`. Supply your own Snowflake account, warehouse, role and authentication settings outside version control.
3. Review the customer-generation SQL and Python transaction generator. Generate the source data and load customer records and nested transaction JSON into the raw source tables declared in [`_sources.yml`](models/staging/_sources.yml). Source loading must be completed before building the dependent models.
4. Run the dbt workflow:

```bash
# Confirm connectivity and configuration.
dbt debug

# Build the declared seeds, models and snapshots in dependency order.
# Configured dbt tests, if present, are evaluated as part of this command.
dbt build
```

5. Review [data_validation.sql](data_validation.sql) and execute the relevant read-only validation queries for your environment. Do not run historical setup, authentication or state-changing simulation statements indiscriminately.
6. Open the PBIX file in [PowerBI/](PowerBI/). Configure the Snowflake connection against your own built marts if refreshing the report; the saved imported dataset is sufficient for viewing its existing report state.

Authentication credentials, private keys, personal access tokens and local profiles must remain outside version control. The original implementation used Snowflake key-pair authentication for the Power BI connection.

## 8. Scope and limitations

This is a working portfolio implementation using synthetic data, not a production deployment. Incremental processing and customer historical tracking are implemented on the customer pipeline; the transaction marts are table-based builds. Transaction deduplication and reconciliation were validated on the project dataset, but full replay/idempotency across repeated or late-arriving nested transaction versions should be separately tested before production use.

The dashboard analyzes current customer attributes rather than historical as-of customer attributes. Production orchestration, automated CI quality gates, row-level security and Power BI Service deployment are potential extensions, not claimed implementations.

## 9. Skills demonstrated

- **Data engineering:** synthetic source generation, CSV/JSON ingestion, semi-structured data extraction, lineage metadata, safe casting and data reconciliation.
- **Analytics engineering:** modular dbt models, Jinja macros, dimensional modeling, deterministic surrogate keys, SCD Type 2 and incremental processing.
- **Power BI development:** semantic modeling, DAX, filter context, date hierarchies, drill-down, drill-through, bookmarks, synchronized slicers, interactive visual design and KPI validation.
- **Version control:** preserving the original repository while selectively integrating the new Snowflake transformation logic and BI deliverables.

---

**Author:** [Richard Fabunmi](https://github.com/richyfabz)

*Built as an end-to-end data engineering and business intelligence portfolio project.*
