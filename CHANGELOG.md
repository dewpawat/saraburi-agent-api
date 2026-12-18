# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.5.0] - 2026-12-18

Adds three ER endpoints for the provincial ER dashboards: ER waiting time (dataset `er-1`, from a new central view) and ER quality / "One ER" (dataset `er-quality-1`, the One ER query the province agreed to use as received). Existing `.env` files work unchanged. OPD and all other endpoints are unchanged.

### Before you use the new endpoints
- `POST /api/v1/er/Quality` works right after the upgrade: it reads `er_regist`, `ovst`, `opdscreen` and `ipt` directly (the agent's DB user can already read them).
- `ViewCheck` and `WaitSummary` need the view **`dhs_er_visit_v1`**: the hospital DBA adjusts the `[ปรับได้]` points of `sql/er/mysql/01_views.sql` or `sql/er/postgresql/01_views.sql` (survey first with `sql/er/table-check/`), creates it, and grants the agent `SELECT`. Contract: `sql/er/README.md`. Without the view these two answer `503 VIEW_NOT_FOUND`.

### Added
- `POST /api/v1/er/Quality` - body `{"hospcode", "date"}`. One row of 15 values from the One ER query for that day (`total_er_visits`, `waiting_in_er`, `esi_1_resus` ... `esi_5_non`, `avg_triage_minutes`, `triage_within_4m_count`, `admit_from_er_count`, `waiting_admit_in_er`, `avg_admit_stay_minutes`, `admit_within_2h_count`, `admit_over_2h_count`, `after_hours_non_urgent`). The query is kept as received except that `CURDATE()` / `CURRENT_DATE` became the requested date; a day without ER visits answers zeros. Its counting rules (ungraded visits counted as ESI 5, visits without any triage time counted as within 4 minutes, admit stay clamped to 5-480 minutes) are documented in `sql/er/README.md` section 5.
- `POST /api/v1/er/WaitSummary` - body `{"hospcode", "date"}`. One row per arrival hour (`-1` = no time) x `triage_level` (`0` = not graded) x `disposition` (`home` / `admit` / `refer` / `death` / `other`, `none` = not discharged). Each row: `visits`; for steps `triage`, `doctor`, `lab`, `rx`, `los`, `admit_stay`: `{step}_sum` (minutes, 2 decimals), `{step}_n`, `{step}_n_out_of_range` (only 0-1440 minutes are summed); `sla_n` / `sla_pass_n` (target by level: 1 triage <= 4 min, 2 doctor <= 10 min, 3-5 length of stay <= 120 min; ungraded and unmeasurable visits are not judged); `admit_within_target_n` (admit stay <= 120 min); `lab_ordered_n`, `lab_pending_n`, `not_left_er_n`, `has_timer_n`. The response also carries `criteria` (the targets used), `visits` and `row_count`.
- `POST /api/v1/er/ViewCheck` - body `{"hospcode", "date"}`. `view_rows`, `view_distinct_vn`, `er_regist_rows` (`ok` when equal) and `{column}_n` = rows with a value in each view column, to see which times the hospital can supply.
- `sql/er/`: view skeletons for MySQL / MariaDB and PostgreSQL, `02_summary.sql` generated from `app/sql/er.py` by `sql/er/make_summary.py`, and read-only survey scripts `sql/er/table-check/`.

### Privacy
- Same as OPD: no HN, VN, CID or patient name leaves the agent; `vn` is only counted inside the database.

### Errors
- Same as the OPD endpoints (400 / 401 / 403 / 422 / 503 / 504). ER and OPD queries share one lock per worker, so only one dashboard query runs on the hospital database at a time.
- `500` from an ER endpoint returns `ER_QUERY_ERROR (<query>): <database message>` (e.g. an unknown column in this hospital's HOSxP), so the province can adapt the query; database messages carry no patient data.

### Tested
- MySQL 8.4.3 with a mock HOSxP ER schema (graded / ungraded visits, triage from `time_to_triage_second`, a stay past midnight, an admitted visit, a visit still in ER, another day): view rows, the three queries and the three endpoints through the real FastAPI app, every number checked by hand; `Quality` answers without the view, `ViewCheck` / `WaitSummary` answer 503.
- PostgreSQL queries parsed only, **not yet run**; not yet run on a real HOSxP database.

### Upgrade
- From 1.4.x: `git pull` and `docker compose up -d --build`, then check `/api/v1/monitor/status` shows `1.5.0`. `Quality` works at once; build the ER view for the waiting-time page.

## [1.4.1] - 2026-12-18

OPD waiting times can now be split into appointment and walk-in visits (dataset version `opd-2`). **The view `dhs_opd_visit_v1` does not change**: the agent uses its existing `is_appointment` column. No `.env`, index or permission changes.

### Changed
- `POST /api/v1/opd/WaitSummary`: rows are grouped by one more key, `is_appointment` (`1` = appointment visit, `0` = any other visit, including `NULL` from a customised view, the same way `visits_appointment` has always counted). One row per arrival hour x period x visit path x `is_appointment` x room x specialty, sorted by those six keys. In every row `visits_appointment` = `visits` x `is_appointment`. Day totals (`visits`, sum of `visits_appointment`) are the same as 1.4.0.
- Every OPD response sends `dataset_version` `"opd-2"`. `StatusSnapshot` and `ViewCheck` content is unchanged.
- `sql/opd/*/02_summary.sql` regenerated.

### Upgrade
- From 1.4.0: `git pull` and `docker compose up -d --build`, then check `/api/v1/monitor/status` shows `1.4.1`. The receiving side (Saraburi API Gateway) accepts both `opd-1` and `opd-2`, so hospitals can upgrade in any order.

## [1.4.0] - 2026-12-16

Adds three endpoints for the provincial OPD waiting-time dashboard (dataset version `opd-1`). Hospitals can upgrade straight from 1.1.x; existing `.env` files work unchanged. All existing endpoints (HIE, Stroke, RTI, Epidem, Monitor) and their SQL are unchanged.

### Before you use the new endpoints
- The hospital DBA must first create the view **`dhs_opd_visit_v1`** on the HOSxP database from `sql/opd/mysql/01_views.sql` or `sql/opd/postgresql/01_views.sql` and grant the agent's DB user `SELECT` on it. The column contract and rules are in `sql/opd/README.md`.
- Without the view, the agent starts and every other endpoint works as before; only the three OPD endpoints answer `503 VIEW_NOT_FOUND`.

### Added
- `POST /api/v1/opd/ViewCheck` - body `{"hospcode": "<5 digits>", "date": "YYYY-MM-DD"}`. Counts the view's rows, its distinct `vn`, and OPD visits in `ovst` without a row in `er_regist` for that date. Response: `view`, `vstdate`, `result: {view_rows, view_distinct_vn, ovst_opd_rows, db_today}` and `ok` (`true` when the three counts are equal).
- `POST /api/v1/opd/WaitSummary` - body `{"hospcode", "date"}`. Waiting times of one day, one row per arrival hour x period x visit path x room (`main_dep`) x specialty (`spclty`), only groups that have visits, sorted by those five keys. Response: `vstdate`, `visits` (day total), `row_count`, `result[]`. Each row: `arrive_hour` (0-23, -1 = no arrival time), `period` (`morning` < 12:00, `afternoon` < 16:30, `off_hours`, `unknown`), `visit_path`, `main_dep`, `main_dep_name`, `spclty`, `spclty_name` (blank / NULL room and specialty codes become `UNK`), `visits`, `visits_cancelled`, `visits_appointment`, `doctor_from_sign_n`, and for each step `wait_screen`, `screen`, `wait_doctor`, `doctor`, `wait_rx`, `lab`, `total`, `total_complete`: `{step}_sum` (minutes, 2 decimals, `null` when no visit qualifies), `{step}_n`, `{step}_n_out_of_range`. Average = `{step}_sum / {step}_n`; only values from 0 to 720 minutes are summed, others are counted in `n_out_of_range`. Step formulas are in `sql/opd/README.md`.
- `POST /api/v1/opd/StatusSnapshot` - body `{"hospcode"}`. Status of today's visits (the database server's `CURRENT_DATE`) at the time of the call. Each visit gets exactly one of 8 statuses: `cancelled`, `completed`, `waiting_rx`, `in_exam`, `waiting_lab`, `waiting_doctor`, `in_screen`, `waiting_screen`. Response: `vstdate`, `snapshot_at`, `doctors_on_duty` (distinct `doctor_code` of today's visits), `totals` (`total`, the 8 statuses, `has_timer_n`, `grp_done` = completed + waiting_rx, `grp_waiting` = the 5 waiting statuses, `grp_cancelled`), `row_count`, `result[]` per visit path x room x specialty with `total`, the 8 statuses and `has_timer_n`. The agent checks `total` = sum of the 8 statuses on every row and answers 500 instead of sending numbers that fail it.
- `visit_path` is the route the patient walks in that visit, not a department: `exam` (meant to see a doctor; default), `lab_only` (lab drawn ahead, no doctor this visit), `service_only` (service only, e.g. Thai massage, continuing physiotherapy), `unknown` (the view gave `NULL`). A visit with `doctor_begin_at` always counts as `exam`. Waiting-time steps except `lab` count `exam` visits only; visit counts and statuses count every path. The agent does not validate the value: it passes the view's value through, so new paths need no agent update. Allowed values are set by the receiving side; use lower-case `a-z` and `_`, at most 15 characters.
- Every OPD response also has `MessageCode` `"200"`, `Message` `"Success"`, `dataset_version` `"opd-1"`, `hospcode`, `generated_at` (agent local time) and `source` (`hosxp_mysql` / `hosxp_pgsql`).
- `sql/opd/`: the view for MySQL / MariaDB and PostgreSQL, `02_summary.sql` (the agent's own queries for manual testing, generated from `app/sql/opd.py` by `sql/opd/make_summary.py`), and read-only scripts to survey the HOSxP tables first (`sql/opd/table-check/`).
- README: OPD endpoints, "อัปเดตเป็น 1.4.0", and the list of places to change when adding another database type (for forks, e.g. MSSQL).

### Privacy
- No HN, VN, CID, patient name or doctor code leaves the agent. `vn` is only counted inside the database (ViewCheck). The status query groups by `doctor_code` so the agent can count distinct doctors; the agent merges those rows and drops the code before answering.

### Errors (OPD endpoints, same JSON shape as other endpoints: `{"MessageCode": "...", "Message": "..."}`)
- `400`: `date` not `YYYY-MM-DD`, in the future, or more than 365 days ago; `hospcode` in body differs from `x-hospcode` or from `HOSP_CODE`.
- `401` / `403`: missing / wrong `x-api-key`, or caller IP not allowed (same rules as other endpoints).
- `422`: missing `hospcode` or `date`.
- `503`: message starts with `VIEW_NOT_FOUND` - the view does not exist or the agent's DB user may not read it (or a table it reads).
- `504`: the query took longer than 60 seconds. The database is told to stop the query itself after 55 seconds (MySQL 5.7.8+ `MAX_EXECUTION_TIME`, MariaDB 10.1.2+ `max_statement_time`, PostgreSQL `statement_timeout` for that transaction only), so an abandoned OPD query does not keep running inside HOSxP; the agent's own 60-second limit is a backstop (on MariaDB older than 10.1.2 it is the only limit).
- `500`: any other database error (logged in `docker compose logs`; only the error type is returned).
- Each worker runs one OPD query at a time; concurrent OPD calls wait for the previous one instead of loading the hospital database in parallel.

### Supported databases
- MySQL / MariaDB (`DB_TYPE=mysql`, the default) and PostgreSQL (`DB_TYPE=postgresql`), same as 1.3.x. Both build their OPD queries from one definition (`app/sql/opd.py`), and the JSON is identical for identical data (rows are sorted by the agent, so the order does not depend on the database collation).
- MySQL / MariaDB: the agent reads `visit_path` and `doctor_time_source` through `CAST(... AS CHAR(20))`, so a view created from any SQL client works even when its text constants have a different collation from the agent's connection (without it MySQL 8 fails with `Illegal mix of collations`). Views already created from earlier drafts of `01_views.sql` do not need to be recreated.

### Tested
- Mock HOSxP schema with identical data (3,000 visits over 2 days, times with seconds, negative and over-12-hour steps, signature-only doctors, finance-only visits, blank / NULL / unknown room codes, ER visits, appointments, 10 doctor codes) on **MySQL 8.4.3, MariaDB 10.6.21 and PostgreSQL 10.7**, calling the endpoints through the real FastAPI app. 104 checks per database, all passed:
  - JSON of all three databases identical (every number and its type; `generated_at`, `snapshot_at`, `source` excluded).
  - Every count and minute sum equal to an independent Python calculation from the raw tables.
  - The rules in `sql/opd/README.md` section 4, every statement of `02_summary.sql`, no doctor code / VN / HN in any response (`doctors_on_duty` = 10).
  - Before the view exists: the three OPD endpoints answer 503 and `/monitor` keeps working. Date and auth errors as listed above.
  - A deliberately slow view: 504 after about 3 s from the database's own limit (test setting), no query left running in the database, next request fine. The agent's own limit also answers 504.
  - The view from earlier drafts (text constants without `CAST`) on MySQL 8.4 and MariaDB 10.6: same results.
- Not yet tested on a real HOSxP database, MySQL 5.x, or databases using the `tis620` / `utf8mb3` character sets.

### Upgrade
```bash
cd /opt/saraburi-agent-api
git pull
docker compose up -d --build
```
Then check `/api/v1/monitor/status` shows `1.4.0`, have the DBA create the view (`sql/opd/README.md`), and call `ViewCheck` until it returns `"ok": true`. Installations from a `.tar` file (no `.git` folder): see the last row of the troubleshooting table in `README.md`.

## [1.3.1] - 2026-11-16

### Security
- **Fake `X-Forwarded-For` accepted when every hop is a LAN address** (introduced in 1.2.0): if all addresses in the header were trusted / private (e.g. external traffic NAT-ed to the LAN gateway before Apache), the agent used the **left-most** address, which the caller can type. It now uses the **right-most** one, added by the nearest proxy. Found on the สสจ. agent (192.168.6.89): a request through `saraburiapi.moph.go.th/agent/` with `X-Forwarded-For: 192.168.6.86` was logged as 192.168.6.86. Callers that reach the agent directly, and callers behind a proxy with a public IP, were not affected.

### Notes
- Do not put the LAN gateway / NAT address (e.g. `192.168.6.1`) in `API_ALLOWED_IPS` / `API_ALLOWED_IP2`: every request that comes through that gateway, including from the internet via a reverse proxy, then passes the IP check and only the API key protects the agent.

## [1.3.0] - 2026-11-16

Hospitals can upgrade straight from 1.1.x to 1.3.0 (includes everything in 1.2.0). Existing MySQL `.env` files work unchanged.

### Added
- **PostgreSQL support** for hospitals running HOSxP on PostgreSQL (e.g. 10695): set `DB_TYPE=postgresql` in `.env`. Without `DB_TYPE` (every `.env` before 1.3.0) the agent uses MySQL / MariaDB exactly as before. Accepted values: `mysql`, `mariadb`, `postgresql`, `postgres`, `pgsql`; any other value stops startup with a clear message.
  - Driver `asyncpg`. Every PostgreSQL session is read-only (`default_transaction_read_only=on`) and has a 10 s connect timeout, like the MySQL driver.
  - All HIE / Stroke / RTI queries have PostgreSQL versions in `app/sql/postgresql.py`. They return the same fields and the same text formats as MySQL (time as `8:05:09`, upper-case RTI keys, MySQL's NULL ordering, NULL-safe address concatenation, HIV / interpretation lab masking case-insensitive).
  - On PostgreSQL, optional HIE sub-queries run inside a savepoint, so a missing table (e.g. `s_drugitems`) only skips that part, as on MySQL. Without it PostgreSQL would abort every following query of the request.
- `DB_PORT` is optional: defaults to 3306 (mysql) or 5432 (postgresql).
- `/monitor/system-info` and `/monitor/full-check` now include `database_type` (`mysql` / `postgresql`) and `database_version` (read with a 3 s limit; `null` if the DB does not answer). Fields are added only, nothing removed.

### Changed
- MySQL queries are untouched: endpoints now call `sql_for("<key>", """<same MySQL SQL>""")`, which returns the original MySQL text unless `DB_TYPE=postgresql`. Checked that all 24 MySQL SQL strings are byte-for-byte identical to 1.2.0.
- `/monitor/database` and `/monitor/full-check`: when an error has no message (e.g. a connect timeout) the error type is returned instead of an empty string.

### Tested
- Mock HOSxP schema with identical data on MariaDB 10.6, PostgreSQL 16 and PostgreSQL 9.6; all 15 endpoint cases compared as JSON:
  - 1.2.0 on MySQL vs 1.3.0 on MySQL: identical (only difference is the order of lab items with the same `order_date`, which the original query does not sort and MySQL returns in any order).
  - 1.3.0 on MySQL vs 1.3.0 on PostgreSQL 16 / 9.6: identical (drug list order inside `drug_name` ignored for the same reason).
  - PostgreSQL without `s_drugitems`, DB restart (automatic reconnect), DB down, monitor auth rules.

## [1.2.0] - 2026-11-16

### Fixed
- **HIE Visit / Admit `procedure_opd` always empty**: `HIEProcedureOpdItem` was declared twice in `hie_model.py`; the second declaration (IPD fields) replaced the first, so every OPD procedure came back as `{ref_date: null, oper_name: null, ...}`. The IPD model is now `HIEProcedureIptItem` (used by `procedure_an`), and `procedure_opd` returns `opd_oper_code`, `opd_oper_name`, `price` again. Also removed a duplicated `dchtime` field in `HIEAnItem` (output unchanged).
- **`TCPTransport closed ... the handler is closed` DB errors**: v1.1.3's `pool_pre_ping` only reconnects on errors the driver reports as a disconnect. When a pooled connection's socket has already been closed, uvloop raises a plain `RuntimeError` that `pool_pre_ping` lets through, so one request per dead connection failed (seen at hospcode 10812 on v1.1.3, ~25% of checks). `app/core/database.py` now pings every connection on checkout and treats *any* ping failure as a disconnect, so SQLAlchemy discards it and reconnects before the query runs. Reproduced and verified in Docker: v1.1.3 fails the first request, v1.2.0 succeeds.
- **Time zone**: container now runs in `Asia/Bangkok` (`TZ` + `tzdata` in `Dockerfile`). Before, daily access-log files rolled over at 07:00 Thai time and `/monitor` times were UTC.

### Security
- **Monitor endpoints**: `GET /monitor/status` and `GET /monitor/database` stay public. `/monitor/system-info`, `/monitor/performance`, `/monitor/full-check` are now **POST** and require `x-api-key` + `x-hospcode` from an allowed IP (no body needed). Calling them with GET returns 405.
- **`/monitor/database` error detail**: callers that pass the API-key check (same headers as above) still get the full DB error. Anyone else gets only the error type and code, e.g. `OperationalError (2003)`, so DB host/IP is not exposed.
- **IP allowlist could be bypassed with a fake `X-Forwarded-For`**: the header is now trusted only when the request comes from a proxy listed in `TRUSTED_PROXIES` (default: `127.0.0.1`, `::1` and private LAN ranges), and the right-most untrusted hop is used. Requests that reach the agent directly ignore the header.
- Caller IP is checked before the API key, and the key is compared in constant time.
- `/openapi.json` is now disabled together with `/docs` and `/redoc` when `APP_ENV=production` (case-insensitive).

### Added
- `API_ALLOWED_IPS`: comma-separated list of allowed IPs or CIDR ranges. `API_ALLOWED_IP1` / `API_ALLOWED_IP2` still work and are merged, so existing `.env` files need no change. Invalid entries and inline `#` comments are ignored with a log warning instead of breaking startup.
- `TRUSTED_PROXIES`, `DB_POOL_SIZE`, `DB_MAX_OVERFLOW`, `DB_POOL_RECYCLE` (optional; defaults keep v1.1.3 behaviour: pool 5 + overflow 5 **per worker**, recycle 1800 s).
- A warning line in `docker compose logs` each time a DB connection is dropped and reopened (`saraburi_agent.database: DB connection dropped ...`), to measure how often a hospital's network or DB cuts connections.

### Changed
- `requirements.txt` pins every package to the set tested for this release (FastAPI 0.163.1, SQLAlchemy 2.1.8, aiomysql 0.3.2, uvicorn 0.54.0, ...), so every hospital builds the same versions.
- `Dockerfile`: removed `build-essential`, `default-libmysqlclient-dev`, `gcc` (not needed: the driver is pure Python) and the unused `.env.example` copy; default `CMD` now matches `docker-compose.yml` (`--workers 2`).
- Unknown keys in `.env` are ignored instead of failing startup; settings use the pydantic v2 `model_config`.
- Note on 1.1.3's pool wording: limits are per worker, so 2 workers can open up to 20 connections in total.

### Removed
- `app/utils/test_calc.py` (leftover test file) and the obsolete `version:` key in `.devcontainer/docker-compose.yml`.

## [1.1.3] - 2026-10-22

### Fixed
- **Database Connection Pool Resilience (`TCPTransport closed` Fix)**:
  - Added `pool_pre_ping=True` to `create_async_engine` in `app/core/database.py`. Automatically tests connections before issuing queries and gracefully reconnects if the socket was terminated, completely resolving `RuntimeError: unable to perform operation on <TCPTransport closed=True reading=False ...>; the handler is closed`.
  - Added `pool_recycle=1800` (30 minutes) to proactively retire and recycle idle database connections before hospital network firewalls or MySQL `wait_timeout` silently drop them.
  - Added conservative connection pool constraints (`pool_size=5`, `max_overflow=5`) to guarantee that the agent uses fewer than 10 total connections, strictly safeguarding the hospital's primary HIS/HOSxP database resources.

## [1.1.2] - 2026-10-22

### Changed
- **Host Network Mode (`network_mode: "host"`)**:
  - Switched default network from Docker Bridge to Host Network mode in `docker-compose.yml`.
  - Removed redundant `ports: - "18080:18080"` binding since host mode directly uses the host's network interfaces.
  - Resolves the 2-minute MySQL/MariaDB Reverse DNS Lookup timeout encountered on hospital HOSxP servers that lack `skip-name-resolve`.
  - Enables direct, low-latency database connectivity without Docker NAT / userland-proxy overhead.
- **Dual-Worker Concurrency (`--workers 2`)**:
  - Configured Uvicorn to run with 2 workers (`command: uvicorn app.main:app --host 0.0.0.0 --port 18080 --workers 2`) in `docker-compose.yml`.
  - Enables dual-lane request processing: ensures high-priority emergency alerts (Stroke Alert, RTI) are never blocked or delayed by heavy background reporting/sync queries.
- **Docker Compose Spec Modernization**:
  - Removed obsolete `version: "3.9"` attribute to align with current Compose specification and eliminate CLI warnings.

## [1.1.1] - 2026-10-01

### Fixed
- **SQLAlchemy Asyncio & Greenlet Dependency**:
  - Updated `requirements.txt` from `sqlalchemy` to `sqlalchemy[asyncio]`.
  - Resolves `ImportError: The SQLAlchemy asyncio module requires that the Python 'greenlet' library is installed` encountered during fresh `docker compose up -d --build` installs.
  - Ensures full forward-compatibility with SQLAlchemy 2.1+, which separated `greenlet` from core dependencies into the `[asyncio]` extra target.

## [1.1.0] - 2026-09-21

### Added
- **API Versioning**:
  - Added `APP_VERSION` configuration (`1.1.0`) centrally in `app/core/config.py`.
  - Added `"version"` field to `/api/v1/monitor/status`, `/api/v1/monitor/database`, and `/api/v1/monitor/full-check` endpoints for central monitoring and agent dashboard compatibility.
- **Safe Type Helpers & Formatters (`app/utils/formatters.py`)**:
  - `safe_str`: Safely converts values to string, converting `None`, empty, and literal `"None"`/`"null"` strings to `default` (null).
  - `safe_date_iso`: Safely parses and formats date/datetime/time and string dates to ISO 8601, gracefully handling `0000-00-00` and missing dates without throwing `AttributeError`.
  - `safe_float` & `safe_int`: Safely parses numeric/decimal values with fallback defaults.
  - `safe_get`: Safely accesses dictionary and SQLAlchemy `RowMapping` keys without raising `KeyError`.
- **Safe Subquery Runner (`safe_fetch_all`)**:
  - Wrapped optional subqueries in HIE Visit and Admit (`diag`, `drug`, `lab`, `allergy`, `er_oper`, `opd_oper`, `an`, `ipt_oper`) so that missing hospital tables or views (e.g. `s_drugitems` vs `drugitems`, `opd_allergy`, `er_regist_oper`) do not fail the main patient visit/admit request.
- **Daily Request Access Logging (`app/utils/logger.py` & Middleware)**:
  - Added HTTP access log middleware recording real client IP (via `X-Forwarded-For`), HTTP method, endpoint path, requested `X-Hospcode`, HTTP status code, and execution time in ms.
  - Generates 1 log file per day (`logs/access_YYYY-MM-DD.log` -> 365 files/year), keeping logs permanently without deletion.
  - Non-blocking and permission-safe: mounted `./logs:/app/logs` in `docker-compose.yml` with `RUN mkdir -p /app/logs && chmod -R 777 /app/logs` in `Dockerfile` and git-tracked via `.gitkeep`.

### Changed
- **Exception Handling & Response Standardization**:
  - Added `SQLAlchemyError` handler in `app/main.py`: Catches all database errors (missing tables, connection timeouts, syntax errors) and returns clean JSON format `{"MessageCode": "500", "Message": "Database Error: <message>"}` without leaking internal python tracebacks to clients.
  - Added `HTTPException` handler in `app/main.py`: Formats 401, 403, and 400 errors as `{"MessageCode": "<status_code>", "Message": "<detail>"}`.
  - Added `RequestValidationError` handler in `app/main.py`: Formats 422 errors into standard JSON with readable field validation summaries.
  - Added general `Exception` handler with server-side error logging via Python `logging` module.
- **Null & Type Safety Across Endpoints**:
  - Refactored `app/api/v1/hie.py`, `app/api/v1/stroke.py`, and `app/api/v1/rti.py` to use safe casting for all result rows.
  - Added hospital code fallback in `stroke.py`: if `ovst.hcode` is NULL, automatically falls back to `settings.HOSP_CODE`.
  - Refactored `rti.py` to bind `:hospcode` and `:hospcode9` directly in the query parameters instead of issuing separate `SET @hospcode` commands, ensuring thread and connection-pool safety.
- **Pydantic Model Updates**:
  - Made `HIEPatientItem.cid` and `HIEServiceItem.cid` optional so patients without CID do not trigger schema validation failures.
  - Added default empty lists to `StrokeIPDResponse`, `StrokeOPDResponse`, `RTIAccidentResponse`, and `RTIAccidentPlaceResponse`.
  - Made security headers in `get_header_security` optional so missing headers can be handled cleanly with 401 Unauthorized in standard format.

## [1.0.0] - 2026-01-06
- Initial release of Saraburi Agent API.
- Support for HIE (Patient, Service, Visit, Admit).
- Support for Stroke (IPD, OPD).
- Support for RTI (Accident, Place).
- System and Database monitoring endpoints.
