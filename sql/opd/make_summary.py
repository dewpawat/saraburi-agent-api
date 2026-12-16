"""
Generate sql/opd/<database>/02_summary.sql from app/sql/opd.py.

    python sql/opd/make_summary.py            # writes every database in app/sql/opd.py
    python sql/opd/make_summary.py --check    # exit 1 if a 02_summary.sql is out of date

Queries 1 and 2 are the exact queries the agent runs (with :d replaced by CURRENT_DATE).
Queries "1 (check)" and "2 (check)" are built from the same pieces for manual checking.
Needs no database and no packages: run it from the repository root.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from app.sql import opd  # noqa: E402

TITLE = {"mysql": "MySQL / MariaDB", "postgresql": "PostgreSQL"}
ROLLUP = {"mysql": "GROUP BY period WITH ROLLUP"}  # others: standard GROUP BY ROLLUP (period)
TODAY = "CURRENT_DATE"


def build(dialect: str) -> str:
    q = {k: v.replace(":d", TODAY) for k, v in opd.QUERIES[dialect].items()}
    per_visit = opd.per_visit(dialect, f"vstdate = {TODAY}")
    statuses = ",\n".join(f"    SUM(CASE WHEN status = '{s}' THEN 1 ELSE 0 END) AS {s}" for s in opd.STATUSES)
    groups = ",\n".join(
        f"    SUM(CASE WHEN status IN ({','.join(repr(s) for s in v)}) THEN 1 ELSE 0 END) AS grp_{k}"
        if len(v) > 1 else f"    SUM(CASE WHEN status = '{v[0]}' THEN 1 ELSE 0 END) AS grp_{k}"
        for k, v in opd.STATUS_GROUPS.items())
    period_check = f"""SELECT
    period,
    COUNT(*) AS visits,
{opd.step_aggregates(dialect)}
    SUM(CASE WHEN doctor_time_source = 'sign' THEN 1 ELSE 0 END) AS doctor_from_sign_n
FROM {per_visit}
{ROLLUP.get(dialect, 'GROUP BY ROLLUP (period)')}"""
    status_check = f"""SELECT
    COUNT(*) AS total,
{statuses},
{groups},
    COUNT(DISTINCT doctor_code) AS doctors_on_duty,
    SUM(has_timer) AS has_timer_n
FROM {per_visit}"""
    rule = "-- " + "-" * 69
    return f"""-- {'=' * 69}
-- คิวรี่สรุป OPD จาก view กลาง ({TITLE.get(dialect, dialect)})  รุ่น {opd.OPD_DATASET_VERSION}
-- ไฟล์นี้สร้างจาก app/sql/opd.py ด้วย sql/opd/make_summary.py (คิวรี่ 1 และ 2 คือคิวรี่เดียวกับที่ agent รันจริง)
-- ห้ามแก้ไฟล์นี้ด้วยมือ ให้แก้ที่ app/sql/opd.py แล้วสร้างใหม่
--
-- อ่านจาก {opd.OPD_VIEW} อย่างเดียว ผลเป็นตัวเลขสรุป ไม่มี HN / VN / ชื่อผู้ป่วย
-- ใช้วันนี้ ({TODAY}) ถ้าจะดูวันอื่น แทน {TODAY} ด้วย DATE 'YYYY-MM-DD'
-- (ยกเว้นคิวรี่ 2 สถานะ ซึ่งใช้ได้กับวันนี้เท่านั้น)
-- ขอให้จดเวลาที่ใช้รันของคิวรี่ 2 ด้วย (agent จะเรียกทุก 5 นาที)
-- {'=' * 69}


{rule}
-- 0. ตรวจ view  (view_rows = view_distinct_vn = ovst_opd_rows)
{rule}
{q['check']};


{rule}
-- 1. เวลารอคอย (POST /api/v1/opd/WaitSummary)
--    1 แถว = ชั่วโมง x ช่วงเวลา x ทางเดิน x ห้อง x แผนก
--    ระดับ รพ. / ห้อง / แผนก / รายชั่วโมง ได้จากการ SUM แถวเหล่านี้
--    ค่าเฉลี่ย = {{step}}_sum / {{step}}_n
{rule}
{q['wait']};


{rule}
-- 1 (ตรวจ). ระดับ รพ. แยกช่วงเวลา  แถวที่ period ว่าง = ทั้งวัน
{rule}
{period_check};


{rule}
-- 2. สถานะ ณ ขณะนี้ (POST /api/v1/opd/StatusSnapshot)
--    agent รวมแถวของแพทย์คนละคนเข้าด้วยกัน และส่งแค่จำนวนแพทย์ ไม่ส่งรหัสแพทย์
{rule}
{q['status']};


{rule}
-- 2 (ตรวจ). ระดับ รพ. พร้อม 3 กลุ่ม (ตรวจเสร็จ / รอคิว / ยกเลิก)
--    total = ผลรวม 8 สถานะ = grp_done + grp_waiting + grp_cancelled
{rule}
{status_check};
"""


def main() -> int:
    stale = []
    for dialect in opd.QUERIES:
        path = Path(__file__).parent / dialect / "02_summary.sql"
        text = build(dialect)
        if "--check" in sys.argv:
            if not path.exists() or path.read_text(encoding="utf-8") != text:
                stale.append(str(path))
        else:
            path.parent.mkdir(exist_ok=True)
            path.write_text(text, encoding="utf-8", newline="\n")
            print(f"wrote {path}")
    for p in stale:
        print(f"out of date: {p}")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
