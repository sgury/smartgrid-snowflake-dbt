# SmartGrid on Snowflake + dbt ⚡❄️

[![dbt CI](https://github.com/sgury/smartgrid-snowflake-dbt/actions/workflows/ci.yml/badge.svg)](https://github.com/sgury/smartgrid-snowflake-dbt/actions/workflows/ci.yml)
[![dbt CD](https://github.com/sgury/smartgrid-snowflake-dbt/actions/workflows/cd.yml/badge.svg)](https://github.com/sgury/smartgrid-snowflake-dbt/actions/workflows/cd.yml)
[![dbt docs](https://img.shields.io/badge/dbt%20docs-lineage-FF694B?logo=dbt&logoColor=white)](https://sgury.github.io/smartgrid-snowflake-dbt/)
![Snowflake](https://img.shields.io/badge/Snowflake-Enterprise-29B5E8?logo=snowflake&logoColor=white)
![dbt](https://img.shields.io/badge/dbt--core-1.9+-FF694B?logo=dbt&logoColor=white)

An analytics and optimization platform for a fictional electricity grid. It covers smart meters, substations, utility-scale batteries and hourly market prices, all built with **dbt** on **Snowflake**. The data arrives **already tokenized** by a local keyed-HMAC masker, so raw PII never reaches the cloud. Governance inside Snowflake then adds a second layer of protection.

On top of the usual modeling, the project solves an **optimal battery dispatch linear program inside Snowflake**, as a dbt Python model on Snowpark. It then measures how much money optimization earns over a rule-of-thumb schedule.

![architecture](docs/architecture.png)

> Companion project: `smartgrid-battery-lakehouse` holds the same data on Databricks/Spark, plus the generator and the `localmask_edge` masker that produce the tokenized CSVs in `data/`.

---

## What it demonstrates

| Area | Where |
|---|---|
| **Optimization inside the warehouse** | `fct_battery_dispatch_optimal.py` is a Snowpark Python model. It solves an LP per battery-day (scipy HiGHS) with state-of-charge physics, power limits, round-trip efficiency and degradation cost. |
| **Value of optimization** | `mart_battery_optimization_value` compares optimal and baseline P&L per battery-day. It also flags whether the baseline was physically executable at all. |
| **Snowflake ASOF JOIN** | `int_meter_interval_cost` prices each 15-min reading with the latest market price at or before that moment |
| **Incremental MERGE on an append-only source** | `fct_meter_hourly`. Late corrections land as new raw rows. dbt re-aggregates every touched meter-hour in full, never as a delta. |
| **Dynamic Table** | `dt_site_load_live` is near-real-time site load that Snowflake refreshes itself (`target_lag`), next to the batch facts |
| **SCD Type 2 (check strategy)** | `snap_meters` → `dim_meter`. Tariff and solar changes are tracked even though the source has no `updated_at`. |
| **Tag-based masking, metadata-driven** | Columns with `meta.pii_level` in YAML get a Snowflake **tag** from a dbt post-hook. The tag carries the masking policy, so tagging the column masks it. |
| **Row access policy** | `fct_site_hourly`: regional analyst roles see only their own grid region (role → region mapping table) |
| **Model contract** | `fct_site_hourly` (types and not-null) |
| **Time-based windows** | 24-hour rolling average with `RANGE BETWEEN INTERVAL '23 hours' PRECEDING`, plus same-hour-previous-day comparisons |
| **Zero-leakage tests** | `is_token(prefix)` on every key. `no_pii_patterns` scans every string column at run time for email, IL mobile, IBAN, 9-digit ID and IPv4. |
| **Correctness tests** | incremental result vs full recompute, Dynamic Table vs batch fact, LP optimum vs feasible baseline |
| **Unit test** | baseline dispatch rule with exact MWh and cash flow |
| **Platform as code** | RBAC, separate warehouses per workload, a resource monitor (trial credit guardrail), a key-pair service user for CI |
| **Dashboard** | `dashboard/` is a Streamlit in Snowflake app on the marts: LP vs rule-of-thumb P&L, an hourly dispatch-vs-price view per battery-day, live load from the Dynamic Table, and a data-quality scorecard. It runs inside Snowflake with owner's rights, so customer pseudonyms stay masked (the owner role is not `SG_PII_READER`). |
| **CI/CD** | Slim CI (`state:modified+ --defer`, a schema per PR, cleanup on PR close), CD to prod, and dbt docs on GitHub Pages |

## Layers

| Layer | Schema (dev) | Models |
|---|---|---|
| Raw | `SMARTGRID_RAW.GRID` | `meter_telemetry_15min`, `customers_meters`, `sites_substations`, `battery_assets`, `market_prices_hourly` |
| Staging | `DBT_SHAY_STAGING` | `stg_grid__*`, `stg_market__prices_hourly`: latest version per key, secrets (SCADA/controller IPs) and redacted PII dropped |
| Intermediate | (ephemeral) | `int_meter_interval_cost` (ASOF) |
| Snapshots | `DBT_SHAY_SNAPSHOTS` | `snap_meters` |
| Core | `DBT_SHAY_CORE` | `dim_site`, `dim_meter`, `dim_battery`, `dim_date`, `fct_meter_hourly`, `fct_site_hourly`, `dt_site_load_live` |
| Energy | `DBT_SHAY_ENERGY` | `fct_battery_dispatch_baseline`, `fct_battery_dispatch_optimal`, `mart_battery_optimization_value`, `mart_site_daily_peak` |
| Quality | `DBT_SHAY_QUALITY` | `mart_meter_data_quality_daily` |

---

## Quickstart (Mac)

```bash
brew install snowflake-cli graphviz
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env    # set SNOWFLAKE_USER to your login
set -a && source .env && set +a

# 1) platform – paste setup/01_platform.sql into a Snowsight worksheet, run as ACCOUNTADMIN
#    and accept Anaconda terms once (Admin → Billing & Terms → Anaconda) for the Python model

# 2) auth – key-pair (password+MFA accounts can't use browser SSO without a SAML IdP)
mkdir -p ~/.snowflake/keys && cd ~/.snowflake/keys
openssl genrsa 2048 | openssl pkcs8 -topk8 -inform PEM -out smartgrid_rsa_key.p8 -nocrypt
openssl rsa -in smartgrid_rsa_key.p8 -pubout -out smartgrid_rsa_key.pub && chmod 600 smartgrid_rsa_key.p8 && cd -
#    in Snowsight (SQL worksheet):  ALTER USER SET RSA_PUBLIC_KEY='<body of smartgrid_rsa_key.pub>';
snow connection add --connection-name smartgrid_kp --account UXXTFZD-RF81313 --user "$SNOWFLAKE_USER" \
    --authenticator SNOWFLAKE_JWT --private-key-file ~/.snowflake/keys/smartgrid_rsa_key.p8 --default

# 3) data
snow sql -f setup/02_load_raw.sql

# 4) dbt
dbt deps
dbt debug          # browser SSO login
dbt build          # snapshot + models + Python LP + tests, in DAG order
dbt docs generate && dbt docs serve
```

### Demo the incremental path and SCD2

```bash
snow sql -f setup/03_late_batch.sql        # 200 corrections + a new day + 3 tariff changes
dbt snapshot
dbt build --select fct_meter_hourly+       # merges only the touched meter-hours
```

### See governance work

```sql
use secondary roles none;   -- otherwise ACCOUNTADMIN's inherited roles satisfy the policies
use role sg_transformer;    select customer_id from smartgrid.dbt_shay_core.dim_meter limit 3;  -- ~[MASKED]~
use role sg_analyst_north;  select distinct region from smartgrid.dbt_shay_core.fct_site_hourly; -- North_Grid only
```

---

### Dashboard (Streamlit in Snowflake)

```bash
snow sql -f setup/05_dashboard.sql                     # once, as ACCOUNTADMIN
cd dashboard && snow streamlit deploy --replace --role sg_transformer
```

### CI/CD (GitHub Actions)

| Workflow | Trigger | What it does |
|---|---|---|
| `ci.yml` | pull request | sqlfluff lint, then `dbt build --select state:modified+ --defer` against the last prod manifest, in schema `ci_pr_<n>`; drops those schemas when the PR closes |
| `cd.yml` | push to `main`, manual (daily schedule commented out during the trial) | `dbt build` to prod, uploads the prod manifest for Slim CI, publishes dbt docs to GitHub Pages |

Setup: run `setup/04_ci_service_user.sql` with the public key of a new key pair, then add the repo secrets
`SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER` (`SG_DBT_CI`) and `SNOWFLAKE_PRIVATE_KEY` (the PEM), and set Pages → Source to *GitHub Actions*.

---

## Design notes (interview talking points)

- **LP, not MILP.** With round-trip efficiency below 1, charging and discharging in the same hour always loses money, so the optimum never does both and no binary variables are needed. The model solves 140 battery-days in about a second.
- **The baseline looks good but is physically impossible.** From a 50% start, the battery has no room to absorb the full usable band the rule assumes. `baseline_soc_feasible` makes this visible. The LP figure is the honest one, and it still beats the rule overall.
- **Re-aggregate the whole touched hour.** A correction changes one of four readings, so summing only the delta would double-count it. The reconciliation test proves the incremental result equals a full recompute.
- **Tokenize at the edge, then mask in the warehouse.** Tokens are pseudonyms, but a stable token still links all of a customer's rows. The tag-based policy hides that link from anyone outside `SG_PII_READER`.
- **Masking is driven by metadata, not code.** Adding a new PII column means adding one line of YAML (`meta.pii_level`). No SQL changes.
- **Dynamic Table vs dbt incremental.** The Dynamic Table serves operations with freshness Snowflake manages. The dbt facts remain the tested system of record, and a test keeps the two in agreement. That test earned its place on the first run: after a late batch it flagged 50 site-hours where the Dynamic Table double-counted corrected readings (raw is append-only). The fix: the same latest-version dedup as staging.
- **`is_role_in_session` sees secondary roles.** An admin with `DEFAULT_SECONDARY_ROLES = ALL` passes every policy. Test governance with `USE SECONDARY ROLES NONE`.
