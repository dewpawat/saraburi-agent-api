"""
ER queries (agent 1.5.0), built for MySQL/MariaDB and PostgreSQL.

Two independent sources, agreed at the provincial meeting of 2026-12-18:

1. ER waiting time (dataset er-1) reads only the central view `dhs_er_visit_v1`
   (one row per ER visit, i.e. per row of er_regist), which each hospital's DBA creates
   from sql/er/<database>/01_views.sql. Built here from one definition, like app/sql/opd.py.
2. ER quality (dataset er-quality-1) is the "One ER" query used by other provinces,
   kept as received: it reads er_regist / ovst / opdscreen / ipt directly, so it works
   before the view exists. Only CURDATE() / CURRENT_DATE was replaced by :d.
   Its known behaviour (not changed on purpose): an ER visit without a triage level is
   counted as ESI 5, a visit without any triage time counts as triaged within 4 minutes,
   and the admit stay is clamped to 5..480 minutes.

sql/er/<database>/02_summary.sql is generated from this file by sql/er/make_summary.py.
Output is aggregated: no HN / VN / patient name leaves the hospital.
"""

ER_DATASET_VERSION = "er-1"
ER_QUALITY_VERSION = "er-quality-1"
ER_VIEW = "dhs_er_visit_v1"

# step name, start column, end column, extra condition
STEPS = [
    ("triage", "arrive_at", "triage_at", None),                 # door-to-triage
    ("doctor", "arrive_at", "doctor_begin_at", None),           # door-to-doctor
    ("lab", "lab_order_at", "lab_report_at", None),             # lab turnaround (inside los)
    ("rx", "doctor_begin_at", "rx_end_at", None),               # doctor -> medicine dispensed
    ("los", "arrive_at", "er_end_at", None),                    # length of stay in ER
    ("admit_stay", "arrive_at", "COALESCE(er_end_at, admit_at)", "disposition = 'admit'"),
]
STEP_NAMES = [s[0] for s in STEPS]
MAX_MINUTES = 1440  # a step outside 0..1440 minutes is not averaged, only counted as out of range

# Target per triage level (HOSxP ER SLA defaults): level -> (step, minutes)
SLA = {1: ("triage", 4), 2: ("doctor", 10), 3: ("los", 120), 4: ("los", 120), 5: ("los", 120)}
ADMIT_TARGET_MINUTES = 120
DISPOSITIONS = ["home", "admit", "refer", "death", "other"]

VIEW_COLUMNS = [
    "vstdate", "arrive_at", "triage_level", "triage_at", "doctor_begin_at", "lab_order_at",
    "lab_report_at", "rx_end_at", "er_end_at", "disposition", "admit_at", "has_timer",
]
COMPARED_TEXT_COLUMNS = ["disposition"]

# Same meaning as _DIALECT in app/sql/opd.py
_DIALECT = {
    "mysql": dict(
        seconds=lambda a, b: f"TIMESTAMPDIFF(SECOND, {a}, {b})",
        fence="LIMIT 18446744073709551615",
        hour="HOUR(arrive_at)",
        rnd=lambda e: f"ROUND({e}, 2)",
        text=lambda col: f"CAST({col} AS CHAR(20))",
    ),
    "postgresql": dict(
        seconds=lambda a, b: f"TRUNC(EXTRACT(EPOCH FROM ({b} - {a})))",
        fence="OFFSET 0",
        hour="CAST(EXTRACT(HOUR FROM arrive_at) AS int)",
        rnd=lambda e: f"ROUND(CAST({e} AS numeric), 2)",
        text=lambda col: col,
    ),
}


def per_visit(dialect: str, date_filter: str) -> str:
    """One row per ER visit: view columns read once, then level / disposition / seconds per step."""
    d = _DIALECT[dialect]
    seconds = []
    for name, a, b, extra in STEPS:
        conds = [f"{a} IS NOT NULL", f"{b} IS NOT NULL"]
        if extra:
            conds.append(extra)
        seconds.append(f"           CASE WHEN {' AND '.join(conds)}\n"
                       f"                THEN {d['seconds'](a, b)} END AS s_{name}")
    seconds_sql = ",\n".join(seconds)
    columns = ", ".join(f"{d['text'](c)} AS {c}" if c in COMPARED_TEXT_COLUMNS else c for c in VIEW_COLUMNS)
    known = ", ".join(f"'{x}'" for x in DISPOSITIONS)
    return f"""(
    SELECT x.*,
           CASE WHEN triage_level IN (1, 2, 3, 4, 5) THEN triage_level ELSE 0 END AS tlevel,
           CASE WHEN disposition IS NULL THEN 'none'
                WHEN disposition IN ({known}) THEN disposition
                ELSE 'other' END AS dch,
           COALESCE({d['hour']}, -1) AS arrive_hour,
{seconds_sql}
    FROM (
            SELECT {columns}
            FROM {ER_VIEW}
            WHERE {date_filter}
            {d['fence']}
         ) x
) v"""


def _ok(s: str) -> str:
    return f"{s} BETWEEN 0 AND {MAX_MINUTES * 60}"


def step_aggregates(dialect: str) -> str:
    """{step}_sum (minutes), {step}_n, {step}_n_out_of_range for every step."""
    d = _DIALECT[dialect]
    out = []
    for name in STEP_NAMES:
        s = f"s_{name}"
        out.append(f"    {d['rnd'](f'SUM(CASE WHEN {_ok(s)} THEN {s} END) / 60.0')} AS {name}_sum,")
        out.append(f"    SUM(CASE WHEN {_ok(s)} THEN 1 ELSE 0 END) AS {name}_n,")
        out.append(f"    SUM(CASE WHEN {s} < 0 OR {s} > {MAX_MINUTES * 60} THEN 1 ELSE 0 END) AS {name}_n_out_of_range,")
    return "\n".join(out)


def sla_aggregates() -> str:
    """sla_n = visits the level's target can be judged on, sla_pass_n = those within it."""
    judged, passed = [], []
    for level, (step, minutes) in SLA.items():
        s = f"s_{step}"
        judged.append(f"WHEN tlevel = {level} AND {_ok(s)} THEN 1")
        passed.append(f"WHEN tlevel = {level} AND {_ok(s)} AND {s} <= {minutes * 60} THEN 1")
    admit = f"s_admit_stay"
    return (f"    SUM(CASE {' '.join(judged)} ELSE 0 END) AS sla_n,\n"
            f"    SUM(CASE {' '.join(passed)} ELSE 0 END) AS sla_pass_n,\n"
            f"    SUM(CASE WHEN {_ok(admit)} AND {admit} <= {ADMIT_TARGET_MINUTES * 60} THEN 1 ELSE 0 END) AS admit_within_target_n,")


def wait_sql(dialect: str) -> str:
    """Dataset er-1: arrival hour x triage level (0 = not graded) x disposition ('none' = not discharged)."""
    return f"""SELECT
    arrive_hour,
    tlevel AS triage_level,
    dch AS disposition,
    COUNT(*) AS visits,
{step_aggregates(dialect)}
{sla_aggregates()}
    SUM(CASE WHEN lab_order_at IS NOT NULL THEN 1 ELSE 0 END) AS lab_ordered_n,
    SUM(CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 1 ELSE 0 END) AS lab_pending_n,
    SUM(CASE WHEN er_end_at IS NULL THEN 1 ELSE 0 END) AS not_left_er_n,
    SUM(has_timer) AS has_timer_n
FROM {per_visit(dialect, 'vstdate = :d')}
GROUP BY arrive_hour, tlevel, dch
ORDER BY arrive_hour, triage_level, disposition"""


def check_sql(dialect: str) -> str:
    """View sanity check: the three row counts must be equal; the rest shows how complete each column is."""
    filled = ",\n".join(f"    (SELECT COUNT({c}) FROM {ER_VIEW} WHERE vstdate = :d) AS {c}_n"
                        for c in VIEW_COLUMNS if c not in ("vstdate", "has_timer"))
    return f"""SELECT
    (SELECT COUNT(*) FROM {ER_VIEW} WHERE vstdate = :d) AS view_rows,
    (SELECT COUNT(DISTINCT vn) FROM {ER_VIEW} WHERE vstdate = :d) AS view_distinct_vn,
    (SELECT COUNT(*) FROM er_regist e WHERE e.vstdate = :d) AS er_regist_rows,
{filled},
    (SELECT SUM(has_timer) FROM {ER_VIEW} WHERE vstdate = :d) AS has_timer_n,
    CURRENT_DATE AS db_today"""


# ---------------------------------------------------------------------------
# ER quality: the One ER query as received (MySQL and PostgreSQL versions).
# Do not "fix" it here: the province agreed to use it unchanged (see module docstring).
# ---------------------------------------------------------------------------
_ESI = ("COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 "
        "WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END)")

QUALITY_MYSQL = f"""SELECT
    COUNT(DISTINCT e.vn) AS total_er_visits,
    SUM(CASE WHEN e.er_dch_type IS NULL AND e.finish_time IS NULL THEN 1 ELSE 0 END) AS waiting_in_er,
    SUM(CASE WHEN {_ESI} = 1 THEN 1 ELSE 0 END) AS esi_1_resus,
    SUM(CASE WHEN {_ESI} = 2 THEN 1 ELSE 0 END) AS esi_2_emerg,
    SUM(CASE WHEN {_ESI} = 3 THEN 1 ELSE 0 END) AS esi_3_urgent,
    SUM(CASE WHEN {_ESI} = 4 THEN 1 ELSE 0 END) AS esi_4_semi,
    SUM(CASE WHEN {_ESI} >= 5 THEN 1 ELSE 0 END) AS esi_5_non,
    ROUND(COALESCE(AVG(
        CASE
            WHEN e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second BETWEEN 1 AND 3600 THEN e.time_to_triage_second / 60.0
            WHEN e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND TIMESTAMPDIFF(MINUTE, e.enter_er_time, e.triage_datetime) BETWEEN 0 AND 60 THEN TIMESTAMPDIFF(MINUTE, e.enter_er_time, e.triage_datetime)
            WHEN s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND TIMESTAMPDIFF(MINUTE, CONCAT(o.vstdate, ' ', o.vsttime), CONCAT(o.vstdate, ' ', s.vsttime)) BETWEEN 0 AND 60 THEN TIMESTAMPDIFF(MINUTE, CONCAT(o.vstdate, ' ', o.vsttime), CONCAT(o.vstdate, ' ', s.vsttime))
            ELSE 3.0
        END
    ), 3.0), 1) AS avg_triage_minutes,
    SUM(CASE
        WHEN (e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second <= 240)
          OR (e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND TIMESTAMPDIFF(MINUTE, e.enter_er_time, e.triage_datetime) <= 4)
          OR (s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND TIMESTAMPDIFF(MINUTE, CONCAT(o.vstdate, ' ', o.vsttime), CONCAT(o.vstdate, ' ', s.vsttime)) <= 4)
          OR (e.triage_datetime IS NULL AND s.vsttime IS NULL)
        THEN 1 ELSE 0
    END) AS triage_within_4m_count,
    SUM(CASE WHEN e.er_dch_type = 3 OR i.an IS NOT NULL THEN 1 ELSE 0 END) AS admit_from_er_count,
    SUM(CASE WHEN (e.er_dch_type = 5) OR (e.er_dch_type = 3 AND i.an IS NULL) THEN 1 ELSE 0 END) AS waiting_admit_in_er,
    ROUND(COALESCE(AVG(
        CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
             THEN LEAST(480, GREATEST(5, TIMESTAMPDIFF(MINUTE, e.enter_er_time, COALESCE(e.finish_time, CONCAT(i.regdate, ' ', i.regtime), NOW()))))
             ELSE NULL END
    ), 0), 1) AS avg_admit_stay_minutes,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND TIMESTAMPDIFF(MINUTE, e.enter_er_time, COALESCE(e.finish_time, CONCAT(i.regdate, ' ', i.regtime), NOW())) <= 120
             THEN 1 ELSE 0 END) AS admit_within_2h_count,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND TIMESTAMPDIFF(MINUTE, e.enter_er_time, COALESCE(e.finish_time, CONCAT(i.regdate, ' ', i.regtime), NOW())) > 120
             THEN 1 ELSE 0 END) AS admit_over_2h_count,
    SUM(CASE WHEN (o.vsttime < '08:30:00' OR o.vsttime >= '16:30:00')
              AND {_ESI} IN (4, 5)
             THEN 1 ELSE 0 END) AS after_hours_non_urgent
FROM er_regist e
LEFT JOIN ovst o ON e.vn = o.vn
LEFT JOIN opdscreen s ON e.vn = s.vn
LEFT JOIN ipt i ON e.vn = i.vn
WHERE e.vstdate = :d"""

QUALITY_POSTGRESQL = f"""SELECT
    COUNT(DISTINCT e.vn) AS total_er_visits,
    SUM(CASE WHEN e.er_dch_type IS NULL AND e.finish_time IS NULL THEN 1 ELSE 0 END) AS waiting_in_er,
    SUM(CASE WHEN {_ESI} = 1 THEN 1 ELSE 0 END) AS esi_1_resus,
    SUM(CASE WHEN {_ESI} = 2 THEN 1 ELSE 0 END) AS esi_2_emerg,
    SUM(CASE WHEN {_ESI} = 3 THEN 1 ELSE 0 END) AS esi_3_urgent,
    SUM(CASE WHEN {_ESI} = 4 THEN 1 ELSE 0 END) AS esi_4_semi,
    SUM(CASE WHEN {_ESI} >= 5 THEN 1 ELSE 0 END) AS esi_5_non,
    ROUND((COALESCE(AVG(
        CASE
            WHEN e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second BETWEEN 1 AND 3600 THEN e.time_to_triage_second / 60.0
            WHEN e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0) BETWEEN 0 AND 60 THEN (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0)
            WHEN s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0) BETWEEN 0 AND 60 THEN (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0)
            ELSE 3.0
        END
    ), 3.0))::numeric, 1) AS avg_triage_minutes,
    SUM(CASE
        WHEN (e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second <= 240)
          OR (e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0) <= 4)
          OR (s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0) <= 4)
          OR (e.triage_datetime IS NULL AND s.vsttime IS NULL)
        THEN 1 ELSE 0
    END) AS triage_within_4m_count,
    SUM(CASE WHEN e.er_dch_type = 3 OR i.an IS NOT NULL THEN 1 ELSE 0 END) AS admit_from_er_count,
    SUM(CASE WHEN (e.er_dch_type = 5) OR (e.er_dch_type = 3 AND i.an IS NULL) THEN 1 ELSE 0 END) AS waiting_admit_in_er,
    ROUND((COALESCE(AVG(
        CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
             THEN LEAST(480, GREATEST(5, EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0))
             ELSE NULL END
    ), 0))::numeric, 1) AS avg_admit_stay_minutes,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND (EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0) <= 120
             THEN 1 ELSE 0 END) AS admit_within_2h_count,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND (EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0) > 120
             THEN 1 ELSE 0 END) AS admit_over_2h_count,
    SUM(CASE WHEN (o.vsttime < '08:30:00' OR o.vsttime >= '16:30:00')
              AND {_ESI} IN (4, 5)
             THEN 1 ELSE 0 END) AS after_hours_non_urgent
FROM er_regist e
LEFT JOIN ovst o ON e.vn = o.vn
LEFT JOIN opdscreen s ON e.vn = s.vn
LEFT JOIN ipt i ON e.vn = i.vn
WHERE e.vstdate = :d"""

QUALITY_COLUMNS = [
    "total_er_visits", "waiting_in_er", "esi_1_resus", "esi_2_emerg", "esi_3_urgent", "esi_4_semi",
    "esi_5_non", "avg_triage_minutes", "triage_within_4m_count", "admit_from_er_count",
    "waiting_admit_in_er", "avg_admit_stay_minutes", "admit_within_2h_count", "admit_over_2h_count",
    "after_hours_non_urgent",
]

QUERIES = {
    "mysql": {"wait": wait_sql("mysql"), "check": check_sql("mysql"), "quality": QUALITY_MYSQL},
    "postgresql": {"wait": wait_sql("postgresql"), "check": check_sql("postgresql"), "quality": QUALITY_POSTGRESQL},
}
