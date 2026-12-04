# Customer ELT Pipeline | Snowflake & dbt

![Snowflake](https://img.shields.io/badge/Snowflake-Data%20Warehouse-29B5E8) ![dbt](https://img.shields.io/badge/dbt-Transformation-FF694B) ![SQL](https://img.shields.io/badge/SQL-Jinja-475569)

An end-to-end customer transformation project demonstrating how to convert inconsistent synthetic source records into analytics-ready customer dimensions, preserve historical changes, and process incremental updates in Snowflake using dbt.

## Architecture

![3D-style customer pipeline architecture](assets/architecture.png)

The project uses an ELT pattern: data is generated inside Snowflake, then transformed using dbt. The snapshot reads the raw source directly, independently of the current-state dimensions.

| Layer | Relation | Materialization | Responsibility |
|---|---|---|---|
| Source | `RAW.RAW_CUSTOMER` | Table | Synthetic customer records |
| Staging | `STG_CUSTOMERS` | View | Normalize names, emails, country and status |
| Reference | `COUNTRY_CODE` | Seed table | 250 geographic reference rows, including unknown mapping |
| Intermediate | `INT_CUSTOMER_ENRICHED` | View | Business metrics, segmentation and geographic enrichment |
| Mart | `DIM_CUSTOMER` | Table | Full-load customer dimension |
| Mart | `DIM_CUSTOMER_INCREMENTAL` | Incremental table | Current-state dimension with geographic attributes |
| History | `SNAP_CUSTOMERS` | Snapshot | Timestamp-based SCD Type 2 history |

The `STG_CONNECTION_TEST` view is a connectivity smoke check, not part of the business lineage.

## Engineering decisions

### Staging and business logic

Staging views trim names, normalize emails to lowercase, convert blank names/emails to NULL, and standardize categorical values. Missing emails are preserved rather than fabricated. Intermediate views calculate email presence, active status, account age, registration month and profile completeness. Customer segments are NEW (under 30 days), ESTABLISHED (30–179 days), LONG_TERM (180+ days), UNKNOWN (missing age) or INVALID (negative age).

The country seed is joined using normalized country names. A LEFT JOIN preserves unmatched customers; the mapping macro distinguishes MATCHED, UNKNOWN and UNMATCHED. Numeric country codes are configured as VARCHAR to preserve leading zeros.

### Reusable SQL macros

| Macro | Responsibility |
|---|---|
| `clean_name` | Trim names and convert blanks to NULL |
| `clean_email` | Trim and lowercase emails; convert blanks to NULL |
| `standardize_category` | Configurable casing and missing-value fallback |
| `generated_entity_key` | Deterministic MD5 hash of entity prefix and business ID |
| `geographic_mapping_status` | Classify reference mapping outcomes |
| `incremental_watermark` | Generate destination-based timestamp filter |

### Incremental processing

The incremental dimension uses `customer_id` as the MERGE key and rejects schema changes with `on_schema_change='fail'`. Its initial execution loads the complete intermediate dataset. Subsequent runs use the watermark macro:

```sql
-- Revisit the configured window before the destination watermark.
{% if is_incremental() %}
WHERE {{ incremental_watermark('updated_at', var('incremental_lookback_days', 3)) }}
{% endif %}
```

The default boundary is `MAX(updated_at) - 3 days`, with a fallback to 1900-01-01 for an empty destination. Eligible rows are merged rather than blindly appended. This intentionally reprocesses overlapping records; processing timestamps can change even when the row count does not. Correctness assumes unique, non-null customer IDs and reliable source timestamps. The lookback captures late arrivals within the window, not arbitrary historical changes.

### Historical tracking

`SNAP_CUSTOMERS` uses the timestamp strategy, `customer_id` as its unique key and `updated_at` for change detection. It captures raw customer attributes and dbt validity metadata (`dbt_valid_from`, `dbt_valid_to`, `dbt_scd_id`, `dbt_updated_at`). Run snapshots before and after simulated updates to observe historical versions. Changes between snapshot executions may not all be captured.

## Repository layout

```text
assets/                     Architecture PNG and editable SVG
macros/                     Six macros in four SQL files
models/staging/             Source declaration, cleaning and connection check
models/intermediate/        Customer enrichment
models/marts/               Full and incremental dimensions
seeds/country_code.csv      Geographic reference data
snapshots/                  Customer history
scripts/                    Setup, synthetic data and change simulations
analyses/                   Reserved for future analyses
tests/                      Reserved for future automated tests
data_validation.sql         Manual validation queries
dbt_project.yml             Materializations, seed types and lookback variable
packages.yml                No external dbt packages required
```

## Reproduce the project

Prerequisites: a Snowflake account, a warehouse (the scripts use `COMPUTE_WH`), permission to create and query objects in `DBT_PRACTICE`, and a compatible dbt Core / dbt-snowflake installation or Snowflake dbt workspace. Exact dbt runtime versions were not included in the export. Configure a local dbt profile named `dbt_coding_practice` with database `DBT_PRACTICE`, schema `DEV`, and your own authorized role and authentication method. Keep credentials outside the repository. The source and snapshot currently hardcode the database; the snapshot also hardcodes DEV.

```bash
# Install dbt with its Snowflake adapter in a virtual environment.
python -m pip install dbt-snowflake
# Verify your configured profile.
dbt debug
```

Execute SQL scripts selectively in a Snowflake worksheet; they are interactive practice scripts, not a single unattended deployment. Use a fresh practice database. Do not rerun fixed-ID inserts blindly.

1. In `scripts/snowflake_setup.sql`, execute the database/schema creation and raw table creation statements, followed by the six sample inserts. The script also contains exploratory queries and optional administrative grants; execute grants only when required and authorized. Defer queries against dbt views until those views exist.
2. Build the staging views using `dbt run --select stg_connection_test stg_customers`.
3. Execute the initial 1,000-row MERGE in `scripts/generate_raw_customers.sql`. The remainder contains validation queries and a separate fixed-ID insertion exercise; run those selectively.
4. Load the reference seed, build the intermediate and mart models, and capture the initial snapshot:

```bash
# Load static geographic reference data.
dbt seed --select country_code
# Build both dimensions and their upstream model dependencies.
dbt run --select +dim_customer +dim_customer_incremental
# Capture the initial historical state.
dbt snapshot --select snap_customers
```

5. Execute `scripts/simulate_customer_changes.sql` to update 50 existing customers, then run the snapshot again to inspect historical versions.
6. Execute `scripts/simulate_incremental_batch.sql` to insert 100 new customers and update 50 existing customers. Run the incremental model and compare upstream and destination counts.
7. Execute `scripts/simulate_late_arriving_data.sql` after the incremental table has been populated. It inserts a customer timestamped one day before the current watermark. Run the incremental model again and verify recovery using `data_validation.sql`.

```bash
# Process eligible new and changed customers without rebuilding the table.
dbt run --select dim_customer_incremental
# Rebuild the full-load comparison dimension when needed.
dbt run --select dim_customer
```

Use `dbt run --select dim_customer_incremental --full-refresh` only for deliberate rebuilds or historical backfills. Do not use it to validate the lookback mechanism because it bypasses the incremental filter.

## Validation strategy

The manual SQL validation file contains checks for cross-layer record counts, customer uniqueness, missing values, timestamp consistency, business classifications, geographic mapping, snapshot history, incremental processing groups and late-arrival recovery. Run individual queries after the relevant model or simulation exists. The project does not yet include automated dbt tests; the tests directory is a placeholder.

The original exercise reported successful reconciliation and stable counts on repeated incremental runs. This repository contains the source implementation and validation queries, not a persisted warehouse export or independent execution report. Actual counts depend on which simulation steps are executed.

## Limitations and future improvements

- Add automated uniqueness, not-null, accepted-values and relationship tests; enforce source grain and reference uniqueness.
- Align the full-load and incremental dimension schemas (only the incremental dimension currently persists geographic enrichment).
- Reuse the surrogate-key macro in the incremental model, which currently implements the same hash inline.
- Refresh time-dependent account age and segmentation for unchanged customers; incremental timestamp filtering alone does not do this.
- Plan backfills for records outside the lookback window, source deletes and changes to reference data.
- Parameterize database/schema settings, establish CI and orchestration, and introduce least-privilege deployment roles.

## Publication notes

This is a synthetic-data learning and portfolio project, not a production deployment. Account-specific authentication troubleshooting was removed, illustrative email domains were replaced with `example.com`, and the original transformation logic was retained. The exported source was statically inspected; no live Snowflake execution was performed during repository cleanup.
