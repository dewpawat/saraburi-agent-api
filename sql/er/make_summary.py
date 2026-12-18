"""
Generate sql/er/<database>/02_summary.sql from app/sql/er.py.

    python sql/er/make_summary.py            # writes every database in app/sql/er.py
    python sql/er/make_summary.py --check    # exit 1 if a 02_summary.sql is out of date

The queries are the exact queries the agent runs (with :d replaced by CURRENT_DATE).
Needs no database and no packages: run it from the repository root.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from app.sql import er  # noqa: E402

TITLE = {"mysql": "MySQL / MariaDB", "postgresql": "PostgreSQL"}
TODAY = "CURRENT_DATE"


def build(dialect: str) -> str:
    q = {k: v.replace(":d", TODAY) for k, v in er.QUERIES[dialect].items()}
    rule = "-- " + "-" * 69
    return f"""-- {'=' * 69}
-- คิวรี่ ER ({TITLE.get(dialect, dialect)})  agent 1.5.0
-- ไฟล์นี้สร้างจาก app/sql/er.py ด้วย sql/er/make_summary.py (คือคิวรี่เดียวกับที่ agent รันจริง)
-- ห้ามแก้ไฟล์นี้ด้วยมือ ให้แก้ที่ app/sql/er.py แล้วสร้างใหม่
--
-- ผลเป็นตัวเลขสรุป ไม่มี HN / VN / ชื่อผู้ป่วย
-- ใช้วันนี้ ({TODAY}) ถ้าจะดูวันอื่น แทน {TODAY} ด้วย DATE 'YYYY-MM-DD'
-- คิวรี่ 0 และ 1 อ่านจาก view {er.ER_VIEW} (ต้องสร้าง view ก่อน)
-- คิวรี่ 2 อ่านตาราง HOSxP ตรง (ไม่ต้องมี view)
-- {'=' * 69}


{rule}
-- 0. ตรวจ view  (view_rows = view_distinct_vn = er_regist_rows)
--    {{column}}_n = จำนวนแถวที่คอลัมน์นั้นมีค่า
{rule}
{q['check']};


{rule}
-- 1. เวลารอคอย ER (POST /api/v1/er/WaitSummary)  ชุดข้อมูล {er.ER_DATASET_VERSION}
--    1 แถว = ชั่วโมงที่มาถึง x ระดับคัดแยก (0 = ไม่ระบุ) x ผลการจำหน่าย ('none' = ยังไม่จำหน่าย)
--    ค่าเฉลี่ย = {{step}}_sum / {{step}}_n · ผ่านเกณฑ์ตามระดับ = sla_pass_n / sla_n
{rule}
{q['wait']};


{rule}
-- 2. ER คุณภาพ One ER (POST /api/v1/er/Quality)  ชุดข้อมูล {er.ER_QUALITY_VERSION}
--    คิวรี่ One ER ตามที่จังหวัดตกลงใช้ (แก้เฉพาะวันที่) ได้ 1 แถว
{rule}
{q['quality']};
"""


def main() -> int:
    stale = []
    for dialect in er.QUERIES:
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
