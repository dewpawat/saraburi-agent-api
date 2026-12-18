"""
OPD waiting time / OPD status (dataset version opd-2), agent 1.4.1.

All three endpoints read only the central view dhs_opd_visit_v1 and return aggregated
numbers (no HN / VN / patient data). View contract: sql/opd/README.md.
"""
import asyncio
import logging
from datetime import date, datetime, timedelta
from decimal import Decimal
from typing import Any, Optional

from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.v1.deps.header import get_header_security
from app.api.v1.models.security_model import HeaderSecurity
from app.core.config import settings
from app.core.database import get_db
from app.core.security import api_security
from app.sql.opd import (OPD_DATASET_VERSION, OPD_VIEW, QUERIES, STATUSES, STATUS_GROUPS)

router = APIRouter()
logger = logging.getLogger("saraburi_agent.opd")

MAX_DAYS_BACK = 365
QUERY_TIMEOUT_SECONDS = 60
_OPD_LOCK = asyncio.Lock()


class OpdDateRequest(BaseModel):
    hospcode: str = Field(..., example="10710", description="รหัสสถานพยาบาล 5 หลัก")
    date: str = Field(..., example="2026-12-14", description="วันที่มารับบริการ (YYYY-MM-DD) วันเดียว")


class OpdTodayRequest(BaseModel):
    hospcode: str = Field(..., example="10710", description="รหัสสถานพยาบาล 5 หลัก")


def _parse_date(value: str) -> date:
    try:
        d = datetime.strptime(value.strip(), "%Y-%m-%d").date()
    except (ValueError, AttributeError):
        raise HTTPException(status_code=400, detail="date ต้องเป็นรูปแบบ YYYY-MM-DD")
    today = date.today()
    if d > today:
        raise HTTPException(status_code=400, detail="ขอข้อมูลวันในอนาคตไม่ได้")
    if d < today - timedelta(days=MAX_DAYS_BACK):
        raise HTTPException(status_code=400, detail=f"ขอข้อมูลย้อนหลังได้ไม่เกิน {MAX_DAYS_BACK} วัน")
    return d


def _num(value: Any) -> Any:
    if isinstance(value, Decimal):
        # MySQL returns SUM() as DECIMAL, PostgreSQL as bigint: send whole numbers as int
        # so both databases give the same JSON
        return int(value) if value == value.to_integral_value() else float(value)
    if isinstance(value, (date, datetime)):
        return value.isoformat()
    return value


async def _with_server_timeout(db: AsyncSession, sql: str) -> str:
    """
    Make the database itself stop the query a few seconds before the agent gives up.
    Without this, a query the agent abandons keeps running inside the hospital database.
    """
    seconds = max(QUERY_TIMEOUT_SECONDS - 5, 1)
    if settings.DB_TYPE == "postgresql":
        # SET LOCAL lasts until the end of this request's transaction only
        await db.execute(text(f"SET LOCAL statement_timeout = {seconds * 1000}"))
        return sql
    dialect = (await db.connection()).dialect
    if getattr(dialect, "is_mariadb", False):
        if (dialect.server_version_info or (0,)) >= (10, 1, 2):
            return f"SET STATEMENT max_statement_time={seconds} FOR {sql}"
        return sql  # MariaDB 10.0 and older: no per-statement limit
    # MySQL 5.7.8+; older MySQL reads the hint as a plain comment
    return sql.replace("SELECT", f"SELECT /*+ MAX_EXECUTION_TIME({seconds * 1000}) */", 1)


def _is_timeout(message: str) -> bool:
    m = message.lower()
    return ("maximum statement execution time" in m      # MySQL 3024
            or "max_statement_time" in m                 # MariaDB 1969
            or "statement timeout" in m)                 # PostgreSQL 57014


async def _run(db: AsyncSession, key: str, params: dict) -> list[dict]:
    try:
        # One OPD query at a time per worker: callers that ask together wait here
        # instead of putting several heavy queries on the hospital database at once.
        async with _OPD_LOCK:
            sql = await _with_server_timeout(db, QUERIES[settings.DB_TYPE][key])
            result = await asyncio.wait_for(db.execute(text(sql), params), timeout=QUERY_TIMEOUT_SECONDS)
            rows = result.mappings().all()
    except asyncio.TimeoutError:
        raise HTTPException(status_code=504, detail=f"คิวรี่ OPD ใช้เวลาเกิน {QUERY_TIMEOUT_SECONDS} วินาที")
    except Exception as exc:
        message = str(getattr(exc, "orig", exc))
        if _is_timeout(message):
            raise HTTPException(status_code=504, detail=f"คิวรี่ OPD ใช้เวลาเกิน {QUERY_TIMEOUT_SECONDS} วินาที")
        if OPD_VIEW in message or "doesn't exist" in message or "does not exist" in message:
            raise HTTPException(status_code=503, detail=f"VIEW_NOT_FOUND: ยังไม่ได้สร้าง view {OPD_VIEW} หรือ agent ไม่มีสิทธิ์ SELECT")
        logger.exception("OPD query failed")
        raise HTTPException(status_code=500, detail=f"OPD query error: {type(exc).__name__}")
    return [{k: _num(v) for k, v in row.items()} for row in rows]


def _header(vstdate: Optional[str]) -> dict:
    return {
        "MessageCode": "200",
        "Message": "Success",
        "dataset_version": OPD_DATASET_VERSION,
        "hospcode": settings.HOSP_CODE,
        "vstdate": vstdate,
        "generated_at": datetime.now().replace(microsecond=0).isoformat(),
        "source": f"hosxp_{'pgsql' if settings.DB_TYPE == 'postgresql' else 'mysql'}",
    }


@router.post("/WaitSummary", summary="OPD wait time (A+B)", status_code=status.HTTP_200_OK,
             description="เวลารอคอย OPD ของวันเดียว ระดับละเอียดสุด: ชั่วโมง x ช่วงเวลา x ทางเดิน x นัด/ไม่นัด x ห้อง x แผนก "
                         "ค่าเฉลี่ย = {step}_sum / {step}_n")
async def wait_summary(body: OpdDateRequest, request: Request,
                       headers: HeaderSecurity = Depends(get_header_security),
                       db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    d = _parse_date(body.date)
    rows = await _run(db, "wait", {"d": d})
    rows.sort(key=lambda r: (r["arrive_hour"], r["period"], r["visit_path"], r["is_appointment"], r["main_dep"], r["spclty"]))
    out = _header(d.isoformat())
    out["visits"] = sum(int(r["visits"] or 0) for r in rows)
    out["row_count"] = len(rows)
    out["result"] = rows
    return out


@router.post("/StatusSnapshot", summary="OPD status now (C)", status_code=status.HTTP_200_OK,
             description="สถานะผู้ป่วย OPD ของวันนี้ ณ เวลาที่เรียก แยกทางเดิน x ห้อง x แผนก "
                         "total = ผลรวม 8 สถานะเสมอ")
async def status_snapshot(body: OpdTodayRequest, request: Request,
                          headers: HeaderSecurity = Depends(get_header_security),
                          db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    raw = await _run(db, "status", {})

    # Collapse the doctor_code level: the code never leaves the agent, only the count.
    doctors: set = set()
    grouped: dict = {}
    vstdate = None
    for r in raw:
        vstdate = vstdate or r.get("vstdate")
        if r.get("doctor_code"):
            doctors.add(r["doctor_code"])
        key = (r["visit_path"], r["main_dep"], r["spclty"])
        g = grouped.setdefault(key, {
            "visit_path": r["visit_path"], "main_dep": r["main_dep"], "main_dep_name": r["main_dep_name"],
            "spclty": r["spclty"], "spclty_name": r["spclty_name"],
            "total": 0, **{s: 0 for s in STATUSES}, "has_timer_n": 0,
        })
        for col in ["total", *STATUSES, "has_timer_n"]:
            g[col] += int(r[col] or 0)

    rows = sorted(grouped.values(), key=lambda g: (g["visit_path"], g["main_dep"], g["spclty"]))
    for g in rows:
        if g["total"] != sum(g[s] for s in STATUSES):  # cannot happen; refuse rather than send bad numbers
            raise HTTPException(status_code=500, detail="OPD status check failed: total != sum of statuses")

    totals = {col: sum(g[col] for g in rows) for col in ["total", *STATUSES, "has_timer_n"]}
    totals.update({f"grp_{k}": sum(totals[s] for s in v) for k, v in STATUS_GROUPS.items()})

    out = _header(vstdate or date.today().isoformat())
    out["snapshot_at"] = out["generated_at"]
    out["doctors_on_duty"] = len(doctors)
    out["totals"] = totals
    out["row_count"] = len(rows)
    out["result"] = rows
    return out


@router.post("/ViewCheck", summary="Check OPD view", status_code=status.HTTP_200_OK,
             description="ตรวจว่ามี view และไม่ทำให้แถวซ้ำ: view_rows = view_distinct_vn = ovst_opd_rows")
async def view_check(body: OpdDateRequest, request: Request,
                     headers: HeaderSecurity = Depends(get_header_security),
                     db: AsyncSession = Depends(get_db)):
    await api_security(request, body.hospcode)
    d = _parse_date(body.date)
    rows = await _run(db, "check", {"d": d})
    r = rows[0] if rows else {}
    out = _header(d.isoformat())
    out["view"] = OPD_VIEW
    out["result"] = r
    out["ok"] = bool(r) and r.get("view_rows") == r.get("view_distinct_vn") == r.get("ovst_opd_rows")
    return out
