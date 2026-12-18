# Saraburi Agent API

Saraburi Agent API เป็นระบบ API กลาง (Central Agent API)  
สำหรับเชื่อมโยงและให้บริการข้อมูลด้านสาธารณสุขระดับจังหวัด  
พัฒนาด้วย **FastAPI (Python)** และ deploy ด้วย **Docker**

ระบบออกแบบมาเพื่อใช้งานในหน่วยงานภาครัฐ / โรงพยาบาล  
โดยคำนึงถึงความปลอดภัย การควบคุมสิทธิ์ และการนำไปใช้งานจริงในระบบ Production

---

## รับรองการทำงาน
- ระบบ HIE
- ระบบ Stroke Alert Saraburi
- ระบบ RTI Saraburi
- Dashboard ระยะเวลารอคอยและสถานะผู้ป่วยนอก (OPD) v1.4.0+ ต้องสร้าง view ก่อน ดู [`sql/opd/`](sql/opd/README.md)
---

## Technology Stack

- Python 3.12
- FastAPI
- Uvicorn (ASGI Server - Dual Workers)
- Docker / Docker Compose (Host Network Mode)
- MySQL / MariaDB (ค่าเริ่มต้น) หรือ PostgreSQL (v1.3.0+ ตั้งค่า `DB_TYPE=postgresql`)
- REST API (JSON)

---

## Default Service

- API Server: **Uvicorn**
- Default Port: **18080**
- Protocol: **HTTP**
- Swagger UI (Docs): `/docs` (ขึ้นกับ Environment)

---

## ข้อกำหนดระบบ (System Requirements)

- Ubuntu 22.04 / 24.04 (แนะนำ)
- Docker Engine 20+
- Docker Compose v2+
- Network สามารถเชื่อมต่อ GitHub และ Docker Registry ได้

---

## Network Requirement (สำคัญ)

ในบางหน่วยงาน (เช่น โรงพยาบาล)  
อาจมี Firewall / FortiGate ที่บล็อก Docker Registry

กรุณาประสานงานทีม Network เพื่อเปิด **Outbound HTTPS (TCP 443)**  
สำหรับ Domain ต่อไปนี้:

- registry-1.docker.io
- auth.docker.io
- production.cloudflare.docker.com
- index.docker.io
- hub.docker.com
- download.docker.com


> ใช้เฉพาะการ pull Docker image  
> ไม่จำเป็นต้อง disable Firewall หรือ SSL Inspection

---

## วิธีการติดตั้ง (Installation)

### 1. Clone Repository จาก GitHub

```bash
cd /opt
git clone https://github.com/dewpawat/saraburi-agent-api.git
cd saraburi-agent-api
```

> หมายเหตุ:
> การติดตั้งที่ `/opt` ต้องใช้สิทธิ์ root หรือ sudo
> หากไม่มีสิทธิ์ สามารถติดตั้งใน directory อื่นได้ตามความเหมาะสม
---

### 2. สร้างไฟล์ Environment (.env)

คัดลอกไฟล์ตัวอย่าง

```bash
cp .env.example .env
```
แก้ไขไฟล์ .env ให้ตรงกับสภาพแวดล้อมของหน่วยงาน

```env
APP_NAME=Saraburi Agent API
APP_ENV=production
APP_PORT=18080

# MySQL
DB_HOST=YOUR_DB_HOST
DB_PORT=3306
DB_USER=YOUR_DB_USER
DB_PASS=YOUR_DB_PASSWORD
DB_NAME=YOUR_DB_NAME

API_KEY=YOUR_API_KEY
# IP ที่อนุญาต คั่นด้วย comma: IP ของ สสจ. + 127.0.0.1 สำหรับทดสอบที่ รพ.
API_ALLOWED_IPS=203.157.115.86,203.157.115.88,127.0.0.1

HOSP_CODE=YOUR_HOSP_CODE
HOSP_CODE9=YOUR_HOSP_CODE9
HOSP_NAME=Test Hospital
```

> **แนะนำ:** `DB_USER` ควรเป็น user ที่มีสิทธิ์ **SELECT อย่างเดียว** บนฐานข้อมูล HOSxP  
> Agent อ่านข้อมูลอย่างเดียว ไม่มีการเขียนหรือแก้ไขข้อมูลของโรงพยาบาล

#### โรงพยาบาลที่ใช้ HOSxP บน PostgreSQL (v1.3.0+)

เพิ่ม `DB_TYPE=postgresql` และใส่ค่าการเชื่อมต่อของ PostgreSQL (ไม่ใส่ `DB_PORT` จะใช้ `5432`)

```env
DB_TYPE=postgresql
DB_HOST=YOUR_DB_HOST
DB_PORT=5432
DB_USER=YOUR_DB_USER
DB_PASS=YOUR_DB_PASSWORD
DB_NAME=YOUR_DB_NAME
```

ตัวอย่างการสร้าง user อ่านอย่างเดียวบน PostgreSQL (รันด้วยสิทธิ์ผู้ดูแลฐานข้อมูล)

```sql
CREATE ROLE agent_read LOGIN PASSWORD 'รหัสผ่าน';
GRANT CONNECT ON DATABASE ชื่อฐานข้อมูล TO agent_read;
GRANT USAGE ON SCHEMA public TO agent_read;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO agent_read;
```

> - ต้องอนุญาต IP ของเครื่อง Agent ใน `pg_hba.conf` ของเครื่องฐานข้อมูล  
> - Agent เปิด session แบบ **read-only** เสมอ (`default_transaction_read_only=on`) แม้ user จะมีสิทธิ์เขียนก็แก้ไขข้อมูลไม่ได้  
> - รองรับ PostgreSQL 9.6 ขึ้นไป (ทดสอบกับ 9.6 และ 16)  
> - `.env` ของโรงพยาบาลที่ใช้ MySQL **ไม่ต้องแก้อะไร** ไม่มี `DB_TYPE` = ใช้ MySQL เหมือนเดิม

#### ค่าใน .env ทั้งหมด

| ค่า | จำเป็น | คำอธิบาย |
|---|---|---|
| `APP_NAME`, `APP_ENV`, `APP_PORT` | ✔ | `APP_ENV=production` จะปิด `/docs`, `/redoc`, `/openapi.json` |
| `DB_TYPE` | | ชนิดฐานข้อมูล `mysql` (ค่าเริ่มต้น ใช้กับ MariaDB ด้วย) หรือ `postgresql` (v1.3.0+) |
| `DB_HOST`, `DB_USER`, `DB_PASS`, `DB_NAME` | ✔ | ฐานข้อมูล HOSxP |
| `DB_PORT` | | ไม่ใส่ = `3306` (mysql) / `5432` (postgresql) |
| `API_KEY` | ✔ | key ที่ได้รับจาก สสจ. |
| `API_ALLOWED_IPS` | ✔ * | IP ที่อนุญาต คั่นด้วย comma ใส่เป็นช่วง CIDR ได้ (เช่น `203.157.115.0/24`) |
| `API_ALLOWED_IP1`, `API_ALLOWED_IP2` | | แบบเดิม (ก่อน v1.2.0) ยังใช้ได้ และรวมกับ `API_ALLOWED_IPS` อัตโนมัติ |
| `HOSP_CODE`, `HOSP_CODE9`, `HOSP_NAME` | ✔ | รหัสหน่วยบริการ |
| `TRUSTED_PROXIES` | | Reverse proxy ที่เชื่อ `X-Forwarded-For` ค่าเริ่มต้น `127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16` |
| `DB_POOL_SIZE`, `DB_MAX_OVERFLOW`, `DB_POOL_RECYCLE` | | ค่าเริ่มต้น `5`, `5`, `1800` (ต่อ 1 worker, รัน 2 workers) |

\* ต้องมีอย่างน้อยหนึ่งแบบ (`API_ALLOWED_IPS` หรือ `API_ALLOWED_IP1/IP2`) ถ้าใส่ IP ผิดรูปแบบ ระบบจะข้ามค่านั้นและเขียนเตือนใน log ไม่ทำให้โปรแกรมหยุด

---

### 3. รันระบบด้วย Docker Compose

ใช้คำสั่งต่อไปนี้เพื่อสร้างและรัน container ของระบบ

```bash
docker compose up -d --build
```

> **หมายเหตุสถาปัตยกรรม (Network & Concurrency v1.1.2+):**  
> 1. **Network Mode:** ปรับใช้ `network_mode: "host"` เป็นมาตรฐาน เพื่อให้เชื่อมต่อกับฐานข้อมูล HOSxP/MySQL บนเครื่องแม่ได้โดยตรง ไม่ติดปัญหา Reverse DNS Lookup Timeout (ค้าง 2 นาที) บนเครื่องที่ไม่ได้ตั้ง `skip-name-resolve`  
> 2. **Dual-Worker:** รัน Uvicorn ด้วย `--workers 2` เพื่อแยกเลนคำขอฉุกเฉิน (Stroke Alert, RTI Alert) ออกจากงานดึงข้อมูลรายงานทั่วไป ไม่ให้เกิดคิวบล็อกกัน  
> 3. **DB Connection Pool:** แต่ละ worker มี pool ของตัวเอง (ค่าเริ่มต้น 5 + overflow 5) รวม 2 workers ใช้ได้สูงสุด 20 connection ปรับได้ด้วย `DB_POOL_SIZE` / `DB_MAX_OVERFLOW`

ตรวจสอบว่า container ของระบบทำงานอยู่หรือไม่
```bash
docker ps
```
ผลลัพธ์ที่ควรเห็น
จะต้องมี container ของระบบปรากฏอยู่ในรายการ เช่น
```text
saraburi-agent-api   saraburi-agent-api:prod   Up ...
```
> ระบบเปิดให้เรียกใช้งานผ่าน port 18080 ของเครื่อง server โดยตรง

---

### 4. การเข้าใช้งานระบบ

API Endpoint
```bash
http://<SERVER_IP>:18080/
```
ตัวอย่าง:
```bash
http://192.168.6.89:18080
```

ทดสอบสถานะ ผ่านหน้าเว็บไซต์
```bash
http://<SERVER_IP>:18080/api/v1/monitor/status
```
Response ตัวอย่าง:
```json
{
  "status": "running",
  "version": "1.4.0"
}
```

หรือเข้าใช้งาน Swagger / API Documentation
```bash
http://<SERVER_IP>:18080/docs
```

หมายเหตุ:
> /docs ใช้สำหรับนักพัฒนาและทีม IT
> ในระบบ Production แนะนำให้ปิดหรือจำกัดสิทธิ์การเข้าถึง
> สามารถควบคุมได้ด้วยค่า APP_ENV

#### Monitor Endpoints (v1.2.0+)

| Endpoint | Method | ยืนยันตัวตน | ข้อมูลที่ได้ |
|---|---|---|---|
| `/api/v1/monitor/status` | GET | ไม่ต้อง | สถานะ + version |
| `/api/v1/monitor/database` | GET | ไม่ต้อง (ถ้าส่ง header ผ่าน จะได้ข้อความ error เต็ม) | ผลทดสอบ `SELECT 1` |
| `/api/v1/monitor/system-info` | **POST** | ต้อง | hostname, OS, เวลา, Python, `database_type`, `database_version` (v1.3.0+) |
| `/api/v1/monitor/performance` | **POST** | ต้อง | CPU / RAM / Disk % |
| `/api/v1/monitor/full-check` | **POST** | ต้อง | รวมทั้งหมด (รวม `database_type`, `database_version` ตั้งแต่ v1.3.0) |

`database_type` บอกว่า Agent เชื่อมฐานข้อมูลชนิดไหน (`mysql` หรือ `postgresql`) และ `database_version` คือเวอร์ชันของเครื่องฐานข้อมูล เช่น `10.6.21-MariaDB` หรือ `16.4`

"ต้องยืนยันตัวตน" คือ ส่ง header `x-api-key` และ `x-hospcode` จาก IP ที่อยู่ใน `API_ALLOWED_IPS` (ไม่ต้องส่ง body)

```bash
curl -X POST http://127.0.0.1:18080/api/v1/monitor/system-info \
  -H "x-api-key: YOUR_API_KEY" -H "x-hospcode: YOUR_HOSP_CODE"
```

`/monitor/database` ที่เรียกโดยไม่ส่ง header จะได้แค่ชนิด error + รหัส เช่น `OperationalError (2003)` เพื่อไม่เปิดเผย IP / ชื่อเครื่องฐานข้อมูล

#### OPD Endpoints (v1.4.0+, แยกผู้ป่วยนัดตั้งแต่ v1.4.1)

ใช้กับ Dashboard ระยะเวลารอคอย OPD อ่านจาก view `dhs_opd_visit_v1` ที่ DBA ของ รพ. สร้างจาก [`sql/opd/`](sql/opd/README.md)
ส่งออกเฉพาะตัวเลขสรุป (จำนวน และผลรวมนาที) ไม่มี HN / VN / ชื่อ / รหัสแพทย์

| Endpoint | Body | ได้อะไร |
|---|---|---|
| `POST /api/v1/opd/ViewCheck` | `{"hospcode": "...", "date": "YYYY-MM-DD"}` | ตรวจ view: `ok: true` เมื่อ `view_rows = view_distinct_vn = ovst_opd_rows` |
| `POST /api/v1/opd/WaitSummary` | `{"hospcode": "...", "date": "YYYY-MM-DD"}` | เวลารอคอย 1 วัน แยกชั่วโมง × ช่วงเวลา × ทางเดิน × ห้อง × แผนก ค่าเฉลี่ย = `{ขั้น}_sum ÷ {ขั้น}_n` |
| `POST /api/v1/opd/StatusSnapshot` | `{"hospcode": "..."}` | สถานะผู้ป่วยวันนี้ ณ เวลาที่เรียก 8 สถานะ + 3 กลุ่ม และจำนวนแพทย์ |

- ยืนยันตัวตนเหมือน endpoint อื่น: header `x-api-key` + `x-hospcode` จาก IP ที่อนุญาต และ `hospcode` ใน body ต้องตรงกับ header
- `date` ได้ทีละวัน ย้อนหลังไม่เกิน 365 วัน ห้ามวันในอนาคต (ไม่เช่นนั้นได้ 400)
- ยังไม่สร้าง view หรือ agent ไม่มีสิทธิ์อ่าน: `503` ข้อความขึ้นต้น `VIEW_NOT_FOUND` · คิวรี่เกิน 60 วินาที: `504`
- รายละเอียดคอลัมน์ที่ได้กลับดู `CHANGELOG.md` หัวข้อ 1.4.0 และ `/docs` (เมื่อ `APP_ENV` ไม่ใช่ production)

#### ER Endpoints (v1.5.0+)

ใช้กับ Dashboard ระยะเวลารอคอย ER และ ER คุณภาพ (One ER) รายละเอียดใน [`sql/er/README.md`](sql/er/README.md)

| Endpoint | Body | ได้อะไร | ต้องมี view |
|---|---|---|:-:|
| `POST /api/v1/er/Quality` | `{"hospcode": "...", "date": "YYYY-MM-DD"}` | ตัวชี้วัด One ER 15 ค่าของวันนั้น (คิวรี่ One ER ที่จังหวัดตกลงใช้) | ไม่ต้อง |
| `POST /api/v1/er/ViewCheck` | `{"hospcode": "...", "date": "YYYY-MM-DD"}` | ตรวจ view `dhs_er_visit_v1`: `ok: true` เมื่อ `view_rows = view_distinct_vn = er_regist_rows` และจำนวนแถวที่มีค่าในแต่ละคอลัมน์ | ต้อง |
| `POST /api/v1/er/WaitSummary` | `{"hospcode": "...", "date": "YYYY-MM-DD"}` | เวลารอคอย ER แยกชั่วโมง × ระดับคัดแยก × ผลการจำหน่าย และผ่านเกณฑ์ตามระดับ | ต้อง |

- ยืนยันตัวตน, ช่วงวันที่ และ error เหมือน OPD · ER error อื่นได้ `500` ข้อความ `ER_QUERY_ERROR` พร้อมข้อความจากฐานข้อมูล (เช่น ไม่มีคอลัมน์)

---

### อัปเดตเป็น 1.5.0 (ER)

จาก 1.4.x: `git pull` และ `docker compose up -d --build` แล้วตรวจว่า `/api/v1/monitor/status` ได้ `"version":"1.5.0"` · `.env` ไม่ต้องแก้
- **ER คุณภาพใช้ได้ทันที** (อ่านตาราง HOSxP ตรง)
- ระยะเวลารอคอย ER: ให้ DBA รัน `sql/er/table-check/` ปรับจุด `[ปรับได้]` ใน `sql/er/<ฐาน>/01_views.sql` แล้วสร้าง view ตาม [`sql/er/README.md`](sql/er/README.md) ตรวจด้วย `POST /api/v1/er/ViewCheck` ต้องได้ `"ok": true`

### อัปเดตเป็น 1.4.1 (OPD แยกผู้ป่วยนัด)

จาก 1.4.0: `git pull` และ `docker compose up -d --build` แบบเดียวกับด้านล่าง แล้วตรวจว่า `/api/v1/monitor/status` ได้ `"version":"1.4.1"` · **ไม่ต้องแก้ view ไม่ต้องทำ index เพิ่ม** (ใช้คอลัมน์ `is_appointment` ที่ view มีอยู่แล้ว) · ยังไม่เคยลง 1.4.0 ให้ทำตามหัวข้อถัดไปทั้งหมด (ได้ 1.4.1 เลย)

### อัปเดตเป็น 1.4.0 (OPD)

บนเครื่องที่รัน agent (`.env` เดิมใช้ต่อได้ ไม่ต้องแก้)

```bash
cd /opt/saraburi-agent-api
git pull
docker compose up -d --build
curl -s http://127.0.0.1:18080/api/v1/monitor/status   # ต้องเห็น "version":"1.4.0"
```

จากนั้นให้ DBA สร้าง view ตาม [`sql/opd/README.md`](sql/opd/README.md) แล้วตรวจด้วย `ViewCheck` (ต้องได้ `"ok": true`)

```bash
curl -s -X POST http://127.0.0.1:18080/api/v1/opd/ViewCheck -H "Content-Type: application/json" \
  -H "x-api-key: YOUR_API_KEY" -H "x-hospcode: YOUR_HOSP_CODE" -d '{"hospcode":"YOUR_HOSP_CODE","date":"YYYY-MM-DD"}'
```

> คำสั่ง `curl` จากเครื่อง agent เองต้องมี `127.0.0.1` ใน `API_ALLOWED_IPS` · ติดตั้งแบบไฟล์ `.tar` (ไม่มี `.git`) ดูแถวสุดท้ายของตารางแก้ปัญหาด้านล่าง

### อัปเดตเวอร์ชัน (Update)

```bash
cd /opt/saraburi-agent-api
git pull
docker compose up -d --build
```

ตรวจสอบเวอร์ชันหลังอัปเดตที่ `/api/v1/monitor/status` และดู log ด้วย `docker compose logs -f`  
`.env` เดิมใช้ต่อได้ทันที ไม่ต้องแก้ไข (ดูการเปลี่ยนแปลงแต่ละเวอร์ชันใน `CHANGELOG.md`)

### แก้ปัญหาที่พบบ่อย (Troubleshooting)

| อาการ | สาเหตุ / วิธีแก้ |
|---|---|
| `(2013, 'Lost connection to MySQL server during query')` หรือ `TCPTransport closed ... the handler is closed` | Connection ที่ค้างใน pool ถูก firewall / MySQL ตัดทิ้ง ตั้งแต่ v1.2.0 Agent ทดสอบ connection ก่อนใช้ทุกครั้งและเชื่อมต่อใหม่ให้อัตโนมัติ ถ้ายังใช้ v1.1.x ให้อัปเดต ใน log จะเห็นบรรทัด `DB connection dropped and will be reopened` ทุกครั้งที่มีการต่อใหม่ |
| `IP x.x.x.x is not allowed` (403) | IP ที่แสดงคือ IP ที่ Agent เห็น ถ้าเป็น IP ของ สสจ. ให้เพิ่มใน `API_ALLOWED_IPS` ถ้าเป็น IP ของ reverse proxy ที่อยู่คนละเครื่องและเป็น IP สาธารณะ ให้เพิ่ม IP นั้นใน `TRUSTED_PROXIES` |
| ชื่อไฟล์ log / เวลาไม่ตรง | ตั้งแต่ v1.2.0 container ใช้เวลา `Asia/Bangkok` ต้อง `docker compose up -d --build` ใหม่ |
| ควรใส่ IP ไหนใน `API_ALLOWED_IPS` | ใส่เฉพาะ IP ของผู้ที่เรียกจริง (เช่น IP ของ สสจ.) **อย่าใส่ IP ของ gateway / router ที่ทำ NAT** (เช่น `192.168.x.1`) เพราะทุกคำขอที่ผ่าน gateway นั้น รวมถึงจากอินเทอร์เน็ตผ่าน reverse proxy จะผ่านการตรวจ IP ทั้งหมด เหลือแค่ API key ป้องกัน ดู IP ของผู้เรียกจริงได้ที่ `logs/access_YYYY-MM-DD.log` |
| ติดตั้งแบบเก่าด้วยไฟล์ `.tar` (ไม่มี `.git` ในโฟลเดอร์) | อัปเดตด้วยการ `git clone` ลงโฟลเดอร์ใหม่ คัดลอก `.env` เดิมไป แล้ว `docker compose up -d --build` ในโฟลเดอร์ใหม่ (เก็บโฟลเดอร์เดิมไว้ rollback) |


### เพิ่มฐานข้อมูลชนิดใหม่ (สำหรับผู้ที่ fork ไปพัฒนาต่อ เช่น MSSQL)

endpoint OPD สร้างคิวรี่ของทุกฐานจากนิยามเดียวใน `app/sql/opd.py` การเพิ่มฐานใหม่จึงแก้เป็นจุด ๆ ตามนี้ (ใช้ชื่อชนิดฐานเดียวกันทุกจุด เช่น `mssql`)

| ลำดับ | ไฟล์ / จุด | ต้องทำอะไร |
|:-:|---|---|
| 1 | `app/core/config.py` `_DB_TYPE_ALIASES`, `_DEFAULT_DB_PORT` | เพิ่มชื่อที่รับใน `DB_TYPE` และพอร์ตเริ่มต้น (ข้อความ error ใน `_normalize_db_type` แก้ตามด้วย) |
| 2 | `app/core/database.py` | ตอนนี้แยกแค่ `is_postgresql` กับ MySQL ต้องเพิ่ม `URL.create(...)` / `CONNECT_ARGS` ของ driver async ของฐานนั้น และให้ session เป็นแบบอ่านอย่างเดียวถ้าทำได้ |
| 3 | `app/sql/opd.py` `_DIALECT` | เพิ่ม 1 entry มี 7 key ตามคำอธิบายเหนือ `_DIALECT` (`seconds`, `fence`, `morning`, `afternoon`, `hour`, `rnd`, `text`) ถ้า `fence` ของฐานนั้นวางหลัง `WHERE` ไม่ได้ ให้แก้ `per_visit()` · ฟังก์ชันอื่นเป็น SQL มาตรฐาน (`CASE`, `COALESCE`, `NULLIF`, `TRIM`, `SUM`, `MAX`, `COUNT`, `CURRENT_DATE`) ถ้าฐานไหนไม่มี (เช่น `CURRENT_DATE`) ต้องเพิ่ม key แล้วแทนในฟังก์ชันที่ใช้ |
| 4 | view ของฐานนั้น `sql/opd/<ฐาน>/01_views.sql` | เขียนตามสัญญาใน [`sql/opd/README.md`](sql/opd/README.md) ข้อ 2–3 ชื่อและความหมายของคอลัมน์ต้องตรงกัน |
| 5 | `app/api/v1/opd.py` `_num()` | ทำให้ค่าที่ driver คืนมาเป็น JSON แบบเดียวกับ MySQL/PostgreSQL: จำนวนเป็น `int`, ผลรวมนาทีเป็นเลขทศนิยม 2 ตำแหน่ง (ค่าลงตัวเป็น `int`), `NULL` เป็น `null`, วันที่เป็น `YYYY-MM-DD` |
| 6 | `app/api/v1/opd.py` `_with_server_timeout()`, `_is_timeout()`, `_run()` | วิธีให้ฐานหยุดคิวรี่เองเมื่อเกินเวลา, ข้อความ error ของ timeout และของ "ไม่มี view / ไม่มีสิทธิ์" (ใช้ตอบ 504 / 503) |
| 7 | `app/api/v1/opd.py` `_header()` | ค่า `source` ของฐานนั้น |
| 8 | `sql/opd/make_summary.py` `TITLE`, `ROLLUP` | ชื่อฐานในหัวไฟล์ และรูปแบบ `ROLLUP` ถ้าไม่ใช่ `GROUP BY ROLLUP (period)` แล้วรัน `python sql/opd/make_summary.py` |
| 9 | `app/api/v1/monitor.py` `_DB_VERSION_SQL` | คำสั่งอ่านเวอร์ชันฐาน (ใช้ใน `/monitor/system-info`) |

endpoint ER (v1.5.0) สร้างคิวรี่รอคอยจาก `_DIALECT` ใน `app/sql/er.py` แบบเดียวกัน (key `seconds`, `fence`, `hour`, `rnd`, `text`) ส่วนคิวรี่ ER คุณภาพเป็น SQL ของแต่ละฐานเขียนแยก (`QUALITY_MYSQL`, `QUALITY_POSTGRESQL`) ต้องแปลงเองทั้งก้อน

endpoint HIE / Stroke / RTI ใช้คิวรี่แยกต่างหาก (`app/core/sql.py` + `app/sql/postgresql.py`) ไม่เกี่ยวกับ OPD ถ้าใช้แค่ OPD ไม่ต้องแปลงส่วนนั้น

**ตรวจว่าทำถูก:** โหลดข้อมูลชุดเดียวกันลงฐานใหม่และ MySQL (หรือ PostgreSQL) แล้วเรียก 3 endpoint ทั้งสองฝั่ง JSON ต้องเท่ากันทุกตัวเลข (ยกเว้น `generated_at`, `snapshot_at`, `source`) และผ่านทุกข้อใน [`sql/opd/README.md`](sql/opd/README.md) ข้อ 4

### 5. การใช้งานร่วมกับ Web Server ที่มีอยู่แล้ว (Reverse Proxy)

ในกรณีที่หน่วยบริการหรือโรงพยาบาล
มี Web Server (เช่น Apache หรือ Nginx) ใช้งานอยู่แล้ว
แนะนำให้ตั้งค่า Reverse Proxy เพื่อเรียกใช้งาน Saraburi Agent API
โดยไม่ต้องเปิด port 18080 ออกสู่ภายนอกโดยตรง

แนวคิดการทำงาน

```text
Client
  |
  |  HTTPS :443
  v
Apache / Nginx (Web Server)
  |
  |  HTTP :18080 (Internal)
  v
Saraburi Agent API (Docker / Uvicorn)
```

### ตัวอย่างการตั้งค่า Apache (Reverse Proxy)
1) เปิดใช้งาน module ที่จำเป็น
```bash
a2enmod proxy
a2enmod proxy_http
a2enmod headers
systemctl restart apache2
```
2) ตัวอย่าง VirtualHost
```bash
<VirtualHost *:443>
    ServerName api.saraburi.moph.go.th

    ProxyPreserveHost On
    ProxyRequests Off

    ProxyPass / http://127.0.0.1:18080/
    ProxyPassReverse / http://127.0.0.1:18080/

    RequestHeader set X-Forwarded-Proto "https"
    RequestHeader set X-Forwarded-Port "443"

    ErrorLog ${APACHE_LOG_DIR}/saraburi-agent-api-error.log
    CustomLog ${APACHE_LOG_DIR}/saraburi-agent-api-access.log combined
</VirtualHost>
```
3) หลังจากตั้งค่าแล้ว restart Apache:
```bash
systemctl restart apache2
```

### ตัวอย่างการตั้งค่า Nginx (Reverse Proxy)
1) เปิดการใช้งาน
```bash
server {
    listen 443 ssl;
    server_name api.saraburi.moph.go.th;

    location / {
        proxy_pass http://127.0.0.1:18080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
    }
}
```
2) Reload Nginx:
```bash
systemctl reload nginx
```

> **IP ของผู้เรียกเมื่อใช้ Reverse Proxy (v1.2.0+):**  
> Agent จะอ่าน IP จริงจาก header `X-Forwarded-For` เฉพาะเมื่อ request มาจาก proxy ใน `TRUSTED_PROXIES`  
> (ค่าเริ่มต้นคือเครื่องตัวเองและวง LAN ภายใน ซึ่งครอบคลุมกรณี Apache / Nginx อยู่เครื่องเดียวกันหรือใน LAN)  
> request ที่เข้า port 18080 โดยตรงจะไม่สนใจ header นี้ เพื่อป้องกันการปลอม IP

### การเข้าใช้งานเมื่อใช้ Reverse Proxy
เมื่อใช้ Reverse Proxy แล้ว
สามารถเรียกใช้งาน API ผ่าน URL ของ Web Server ได้ทันที เช่น

```bash
http://<SERVER_IP>/api/v1/monitor/status
```
หรือ 
```bash
https://<DOMAIN>.moph.go.th/api/v1/monitor/status
```

### ขอรับ API_KEY และ UPDATE Endpoint
ได้ที่ LINE OA ดิจิทัล สสจ.สระบุรี ลงทะเบียนด้วย Provider ID
https://line.me/R/ti/p/@580nooeh

> **สำนักงานสาธารณสุขจังหวัดสระบุรี  
> กลุ่มงานสุขภาพดิจิทัล**
