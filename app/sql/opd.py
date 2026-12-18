"""
OPD summary queries (dataset version opd-2), built for MySQL/MariaDB and PostgreSQL
from one definition, so both databases count exactly the same way.

The queries read only the central view `dhs_opd_visit_v1` (one row per OPD visit),
which each hospital's DBA creates from sql/opd/<database>/01_views.sql.
sql/opd/<database>/02_summary.sql is generated from this file by sql/opd/make_summary.py.

Output is aggregated: no HN / VN / patient name leaves the hospital. The status query
groups by doctor_code only so the agent can count distinct doctors; the agent drops the
code before answering.
"""

# opd-2 (agent 1.4.1): WaitSummary also groups by is_appointment, so appointment and
# walk-in visits get their own waiting times. StatusSnapshot / ViewCheck are unchanged.
OPD_DATASET_VERSION = "opd-2"
OPD_VIEW = "dhs_opd_visit_v1"

# step name, start column, end column, exam path only, extra condition
STEPS = [
    ("wait_screen", "arrive_at", "screen_begin_at", True, None),
    ("screen", "screen_begin_at", "screen_end_at", True, None),
    ("wait_doctor", "screen_end_at", "doctor_begin_at", True, None),
    ("doctor", "doctor_begin_at", "doctor_end_at", True, "doctor_time_source = 'timer'"),
    ("wait_rx", "doctor_end_at", "rx_end_at", True, None),
    ("lab", "lab_order_at", "lab_report_at", False, None),
    ("total", "arrive_at", "COALESCE(rx_end_at, finance_end_at)", True, None),
    ("total_complete", "arrive_at", "rx_end_at", True, None),
]
STEP_NAMES = [s[0] for s in STEPS]
FIVE_STEPS = ["wait_screen", "screen", "wait_doctor", "doctor", "wait_rx"]
STATUSES = ["cancelled", "completed", "waiting_rx", "in_exam", "waiting_lab",
            "waiting_doctor", "in_screen", "waiting_screen"]
STATUS_GROUPS = {
    "done": ["completed", "waiting_rx"],
    "waiting": ["waiting_screen", "in_screen", "waiting_doctor", "waiting_lab", "in_exam"],
    "cancelled": ["cancelled"],
}
MAX_MINUTES = 720  # a step outside 0..720 minutes is not averaged, only counted as out of range

VIEW_COLUMNS = [
    "vstdate", "arrive_at", "main_dep", "main_dep_name", "spclty", "spclty_name", "visit_path",
    "is_appointment", "is_cancelled", "screen_begin_at", "screen_end_at", "lab_order_at",
    "lab_report_at", "doctor_begin_at", "doctor_end_at", "rx_end_at", "finance_end_at",
    "doctor_code", "doctor_time_source", "has_timer",
]
# Text columns the queries compare with literals ('exam', 'timer', 'sign')
COMPARED_TEXT_COLUMNS = ["visit_path", "doctor_time_source"]

# Everything that differs between databases. To support another database, add one entry
# here (key = canonical DB_TYPE from app/core/config.py) and every OPD query is built for it.
#   seconds(a, b)  whole seconds from timestamp a to b (negative if b is before a)
#   fence          text placed after the inner WHERE so the view is read once per visit
#   morning        TRUE when arrive_at is before 12:00
#   afternoon      TRUE when arrive_at is before 16:30
#   hour           hour of arrive_at as an integer 0-23
#   rnd(e)         e rounded to 2 decimals
#   text(col)      col as text the query's own literals can be compared with
_DIALECT = {
    "mysql": dict(
        seconds=lambda a, b: f"TIMESTAMPDIFF(SECOND, {a}, {b})",
        # A derived table with LIMIT is never merged into the outer query, so each
        # correlated subquery of the view runs once per visit instead of once per use.
        fence="LIMIT 18446744073709551615",
        morning="TIME(arrive_at) < '12:00:00'",
        afternoon="TIME(arrive_at) < '16:30:00'",
        hour="HOUR(arrive_at)",
        rnd=lambda e: f"ROUND({e}, 2)",
        # A literal inside the view ('exam') keeps the collation of the DBA's session and
        # is as weak as the query's own literals: comparing them fails with "Illegal mix of
        # collations" when the agent's connection uses another collation. CAST makes the
        # value take the agent's collation, so views created with any client work.
        text=lambda col: f"CAST({col} AS CHAR(20))",
    ),
    "postgresql": dict(
        # TRUNC: whole seconds toward zero, like TIMESTAMPDIFF (PostgreSQL timestamps may carry microseconds)
        seconds=lambda a, b: f"TRUNC(EXTRACT(EPOCH FROM ({b} - {a})))",
        fence="OFFSET 0",  # same purpose: optimisation fence, works on every PG version
        morning="CAST(arrive_at AS time) < TIME '12:00'",
        afternoon="CAST(arrive_at AS time) < TIME '16:30'",
        hour="CAST(EXTRACT(HOUR FROM arrive_at) AS int)",
        rnd=lambda e: f"ROUND(CAST({e} AS numeric), 2)",
        text=lambda col: col,
    ),
}


def _code(col: str) -> str:
    return f"COALESCE(NULLIF(TRIM({col}), ''), 'UNK')"


def per_visit(dialect: str, date_filter: str) -> str:
    """One row per visit: view columns read once, then path / period / status / seconds per step."""
    d = _DIALECT[dialect]
    exam = "(doctor_begin_at IS NOT NULL OR visit_path = 'exam')"
    seconds = []
    for name, a, b, exam_only, extra in STEPS:
        conds = [f"{a} IS NOT NULL", f"{b} IS NOT NULL"]
        if exam_only:
            conds.append(exam)
        if extra:
            conds.append(extra)
        seconds.append(f"           CASE WHEN {' AND '.join(conds)}\n"
                       f"                THEN {d['seconds'](a, b)} END AS s_{name}")
    seconds_sql = ",\n".join(seconds)
    columns = ", ".join(f"{d['text'](c)} AS {c}" if c in COMPARED_TEXT_COLUMNS else c for c in VIEW_COLUMNS)
    return f"""(
    SELECT x.*,
           CASE WHEN doctor_begin_at IS NOT NULL THEN 'exam'
                ELSE COALESCE(visit_path, 'unknown') END AS path,
           CASE WHEN arrive_at IS NULL THEN 'unknown'
                WHEN {d['morning']} THEN 'morning'
                WHEN {d['afternoon']} THEN 'afternoon'
                ELSE 'off_hours' END AS period,
           COALESCE({d['hour']}, -1) AS arrive_hour,
           CASE WHEN is_cancelled = 1 THEN 'cancelled'
                WHEN rx_end_at IS NOT NULL OR finance_end_at IS NOT NULL THEN 'completed'
                WHEN doctor_end_at IS NOT NULL THEN 'waiting_rx'
                WHEN doctor_begin_at IS NOT NULL THEN 'in_exam'
                WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 'waiting_lab'
                WHEN screen_end_at IS NOT NULL THEN 'waiting_doctor'
                WHEN screen_begin_at IS NOT NULL THEN 'in_screen'
                ELSE 'waiting_screen' END AS status,
{seconds_sql}
    FROM (
            SELECT {columns}
            FROM {OPD_VIEW}
            WHERE {date_filter}
            {d['fence']}
         ) x
) v"""


def step_aggregates(dialect: str) -> str:
    # Seconds are summed as whole numbers and turned into minutes once, after SUM, so
    # MySQL (DECIMAL division) and PostgreSQL round the same way and give the same sums.
    d = _DIALECT[dialect]
    limit = MAX_MINUTES * 60
    ok = lambda s: f"{s} BETWEEN 0 AND {limit}"
    complete = " AND ".join(ok(f"s_{s}") for s in FIVE_STEPS)
    out = []
    for name in STEP_NAMES:
        s = f"s_{name}"
        cond = ok(s) if name != "total_complete" else f"{ok(s)} AND {complete}"
        out.append(f"    {d['rnd'](f'SUM(CASE WHEN {cond} THEN {s} END) / 60.0')} AS {name}_sum,")
        out.append(f"    SUM(CASE WHEN {cond} THEN 1 ELSE 0 END) AS {name}_n,")
        out.append(f"    SUM(CASE WHEN {s} < 0 OR {s} > {limit} THEN 1 ELSE 0 END) AS {name}_n_out_of_range,")
    return "\n".join(out)


# 1 = appointment visit, 0 = anything else (NULL or another value from a customised view
# counts as walk-in, the same way visits_appointment has always counted it)
APPT = "CASE WHEN is_appointment = 1 THEN 1 ELSE 0 END"


def wait_sql(dialect: str) -> str:
    """Datasets A + B in one query: hour x period x path x appointment x room x specialty."""
    return f"""SELECT
    arrive_hour,
    period,
    path AS visit_path,
    {APPT} AS is_appointment,
    {_code('main_dep')} AS main_dep,
    MAX(main_dep_name) AS main_dep_name,
    {_code('spclty')} AS spclty,
    MAX(spclty_name) AS spclty_name,
    COUNT(*) AS visits,
    SUM(CASE WHEN is_cancelled = 1 THEN 1 ELSE 0 END) AS visits_cancelled,
    SUM(CASE WHEN is_appointment = 1 THEN 1 ELSE 0 END) AS visits_appointment,
{step_aggregates(dialect)}
    SUM(CASE WHEN doctor_time_source = 'sign' THEN 1 ELSE 0 END) AS doctor_from_sign_n
FROM {per_visit(dialect, 'vstdate = :d')}
GROUP BY arrive_hour, period, path, {APPT}, {_code('main_dep')}, {_code('spclty')}
ORDER BY arrive_hour, period, visit_path, is_appointment, main_dep, spclty"""


def status_sql(dialect: str) -> str:
    """Dataset C for today (the database's CURRENT_DATE)."""
    statuses = ",\n".join(f"    SUM(CASE WHEN status = '{s}' THEN 1 ELSE 0 END) AS {s}" for s in STATUSES)
    return f"""SELECT
    MAX(vstdate) AS vstdate,
    path AS visit_path,
    {_code('main_dep')} AS main_dep,
    MAX(main_dep_name) AS main_dep_name,
    {_code('spclty')} AS spclty,
    MAX(spclty_name) AS spclty_name,
    doctor_code,
    COUNT(*) AS total,
{statuses},
    SUM(has_timer) AS has_timer_n
FROM {per_visit(dialect, 'vstdate = CURRENT_DATE')}
GROUP BY path, {_code('main_dep')}, {_code('spclty')}, doctor_code"""


def check_sql(dialect: str) -> str:
    """View sanity check: the three numbers must be equal."""
    return f"""SELECT
    (SELECT COUNT(*) FROM {OPD_VIEW} WHERE vstdate = :d) AS view_rows,
    (SELECT COUNT(DISTINCT vn) FROM {OPD_VIEW} WHERE vstdate = :d) AS view_distinct_vn,
    (SELECT COUNT(*) FROM ovst o
      WHERE o.vstdate = :d
        AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS ovst_opd_rows,
    CURRENT_DATE AS db_today"""


QUERIES = {
    dialect: {"wait": wait_sql(dialect), "status": status_sql(dialect), "check": check_sql(dialect)}
    for dialect in _DIALECT
}
