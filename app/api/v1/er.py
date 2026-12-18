"""
ER waiting time (dataset er-1) and ER quality / One ER (dataset er-quality-1), agent 1.5.0.

- WaitSummary / ViewCheck read only the central view dhs_er_visit_v1 (contract: sql/er/README.md).
- Quality runs the One ER query on er_regist / ovst / opdscreen / ipt directly, so it works
  before the hospital has created the view.
All answers are aggregated numbers (no HN / VN / patient data).
"""
import asyncio
import logging
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.v1.deps.header import get_header_security
from app.api.v1.models.security_model import HeaderSecurity
from app.api.v1.opd import (OpdDateRequest, QUERY_TIMEOUT_SECONDS, _OPD_LOCK, _is_timeout, _num,
                            _parse_date, _with_server_timeout)
from app.core.config import settings
from app.core.database import get_db
from app.core.security import api_security
from app.sql.er import (ADMIT_TARGET_MINUTES, ER_DATASET_VERSION, ER_QUALITY_VERSION, ER_VIEW, MAX_MINUTES,
                        QUALITY_COLUMNS, QUERIES, SLA)

router = APIRouter()
logger = logging.getLogger("saraburi_agent.er")


async def _run(db: AsyncSession, key: str, params: dict) -> list[dict]:
    try:
        # Shares the OPD lock: one heavy dashboard query at a time on the hospital database.
        async with _OPD_LOCK:
            sql = await _with_server_timeout(db, QUERIES[settings.DB_TYPE][key])
            result = await asyncio.wait_for(db.execute(text(sql), params), timeout=QUERY_TIMEOUT_SECONDS)
            rows = result.mappings().all()
    except asyncio.TimeoutError:
        raise HTTPException(status_code=504, detail=f"คิวรี่ ER ใช้เวลาเกิน {QUERY_TIMEOUT_SECONDS} วินาที")
    except Exception as exc:
        message = str(getattr(exc, "orig", exc))
        if _is_timeout(message):
            raise HTTPException(status_code=504, detail=f"คิวรี่ ER ใช้เวลาเกิน {QUERY_TIMEOUT_SECONDS} วินาที")
        if key != "quality" and ER_VIEW in message:
            raise HTTPException(status_code=503, detail=f"VIEW_NOT_FOUND: ยังไม่ได้สร้าง view {ER_VIEW} หรือ agent ไม่มีสิทธิ์ SELECT")
        logger.exception("ER query failed (%s)", key)
        # The database message (e.g. an unknown column in this hospital's HOSxP) is what the
        # province needs to adapt the query; it carries no patient data.
        raise HTTPException(status_code=500, detail=f"ER_QUERY_ERROR ({key}): {message[:300]}")
    return [{k: _num(v) for k, v in row.items()} for row in rows]


def _header(dataset: str, vstdate: str) -> dict:
    return {
        "MessageCode": "200",
        "Message": "Success",
        "dataset_version": dataset,
        "hospcode": settings.HOSP_CODE,
        "vstdate": vstdate,
        "generated_at": datetime.now().replace(microsecond=0).isoformat(),
        "source": f"hosxp_{'pgsql' if settings.DB_TYPE == 'postgresql' else 'mysql'}",
    }


@router.post("/Quality", summary="ER quality (One ER)", status_code=status.HTTP_200_OK,
             description="ตัวชี้วัด One ER คุณภาพของวันเดียว ใช้คิวรี่ One ER ตามที่จังหวัดตกลง (อ่านตาราง HOSxP ตรง ไม่ต้องมี view) "
                         "ได้ 1 แถว 15 ค่า")
async def quality(body: OpdDateRequest, request: Request,
                  headers: HeaderSecurity = Depends(get_header_security),
                  db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    d = _parse_date(body.date)
    rows = await _run(db, "quality", {"d": d})
    r = rows[0] if rows else {}
    # SUM over no rows is NULL: a day without ER visits answers zeros, not nulls
    result = {c: (r.get(c) if r.get(c) is not None else 0) for c in QUALITY_COLUMNS}
    out = _header(ER_QUALITY_VERSION, d.isoformat())
    out["result"] = result
    return out


@router.post("/WaitSummary", summary="ER wait time", status_code=status.HTTP_200_OK,
             description="เวลารอคอย ER ของวันเดียว แยก ชั่วโมงที่มาถึง x ระดับคัดแยก (0 = ไม่ระบุ) x ผลการจำหน่าย ('none' = ยังไม่จำหน่าย) "
                         "ค่าเฉลี่ย = {step}_sum / {step}_n · ผ่านเกณฑ์ตามระดับ = sla_pass_n / sla_n")
async def wait_summary(body: OpdDateRequest, request: Request,
                       headers: HeaderSecurity = Depends(get_header_security),
                       db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    d = _parse_date(body.date)
    rows = await _run(db, "wait", {"d": d})
    rows.sort(key=lambda r: (r["arrive_hour"], r["triage_level"], r["disposition"]))
    out = _header(ER_DATASET_VERSION, d.isoformat())
    out["criteria"] = {
        "sla": {str(level): {"step": step, "minutes": minutes} for level, (step, minutes) in SLA.items()},
        "admit_minutes": ADMIT_TARGET_MINUTES,
        "max_minutes": MAX_MINUTES,
    }
    out["visits"] = sum(int(r["visits"] or 0) for r in rows)
    out["row_count"] = len(rows)
    out["result"] = rows
    return out


@router.post("/ViewCheck", summary="Check ER view", status_code=status.HTTP_200_OK,
             description="ตรวจว่ามี view และไม่ทำให้แถวซ้ำ: view_rows = view_distinct_vn = er_regist_rows "
                         "พร้อมจำนวนแถวที่มีค่าในแต่ละคอลัมน์ ({column}_n)")
async def view_check(body: OpdDateRequest, request: Request,
                     headers: HeaderSecurity = Depends(get_header_security),
                     db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    d = _parse_date(body.date)
    rows = await _run(db, "check", {"d": d})
    r = rows[0] if rows else {}
    out = _header(ER_DATASET_VERSION, d.isoformat())
    out["view"] = ER_VIEW
    out["result"] = r
    out["ok"] = bool(r) and r.get("view_rows") == r.get("view_distinct_vn") == r.get("er_regist_rows")
    return out
