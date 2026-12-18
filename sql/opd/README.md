# View กลาง OPD `dhs_opd_visit_v1` (ชุดข้อมูลรุ่น `opd-1`)

ใช้กับ endpoint OPD ของ agent ตั้งแต่ 1.4.0 (`/api/v1/opd/ViewCheck`, `/WaitSummary`, `/StatusSnapshot`)
agent อ่านจาก view นี้อย่างเดียว แล้วส่งออกเฉพาะตัวเลขสรุป (จำนวนและผลรวมนาที) ไม่มี HN / VN / ชื่อ / รหัสแพทย์

**ต้องสร้าง view ก่อน** ถ้ายังไม่สร้าง endpoint OPD ทั้ง 3 ตัวจะตอบ `503 VIEW_NOT_FOUND` ส่วน endpoint อื่นของ agent ทำงานเหมือนเดิม

| ไฟล์ | ใช้ทำอะไร | ใครรัน |
|---|---|---|
| `mysql/01_views.sql` | สร้าง view บน MySQL / MariaDB | DBA ของ รพ. (สิทธิ์ `CREATE VIEW`) |
| `postgresql/01_views.sql` | สร้าง view บน PostgreSQL | DBA ของ รพ. |
| `mysql/02_summary.sql`, `postgresql/02_summary.sql` | คิวรี่ตรวจ view (0), คิวรี่เดียวกับที่ agent รัน (1, 2) และคิวรี่ตรวจผลรวม | ผู้ทดสอบ (สิทธิ์อ่านอย่างเดียวพอ) |
| `table-check/` | สำรวจตาราง HOSxP ก่อนสร้าง view (มีตาราง / index / รหัสปุ่มจับเวลาที่ใช้จริง) | ผู้ทดสอบ |
| `make_summary.py` | สร้าง `02_summary.sql` ใหม่จาก `app/sql/opd.py` (`python sql/opd/make_summary.py`) | ผู้พัฒนา |

`02_summary.sql` สร้างจากโค้ดของ agent ห้ามแก้ด้วยมือ

---

## 1. ติดตั้ง (DBA ของ รพ.)

1. รัน `table-check/` ก่อน เพื่อดูว่า รพ. กดปุ่มจับเวลาที่จุดไหน และมี index ครบไหม
2. รัน `01_views.sql` ตามชนิดฐานข้อมูล บนฐาน HOSxP
3. ให้สิทธิ์ user ของ agent อ่าน view (คำสั่งอยู่ในหัวไฟล์ view)
   - MySQL / MariaDB: view เป็น `SQL SECURITY INVOKER` user ของ agent ต้องอ่านตารางต้นทางได้ด้วย (ปกติได้อยู่แล้วจากงานเดิมของ agent)
   - PostgreSQL: view อ่านตารางต้นทางด้วยสิทธิ์ของเจ้าของ view ให้สิทธิ์ agent แค่ `SELECT` บน view
4. เรียก `POST /api/v1/opd/ViewCheck` (หรือรันคิวรี่ 0 ใน `02_summary.sql`) ต้องได้ `view_rows = view_distinct_vn = ovst_opd_rows` (`"ok": true`)

ถ้าแก้ view ภายหลัง ให้ตรวจข้อ 4 ซ้ำทุกครั้ง

## 2. กฎการเขียน view (ทุก รพ. และทุกฐานข้อมูล)

1. 1 แถว = 1 visit ของ OPD ไม่รวม ER (visit ที่มีใน `er_regist`)
2. ห้าม `GROUP BY` / `DISTINCT` / `UNION` / `LIMIT` ในระดับบนของ view ไม่อย่างนั้นฐานข้อมูลจะอ่านทั้งตารางก่อนกรองวันที่
3. ค่าจากตารางลูกให้ใช้ subquery ผูกด้วย `vn` ทีละคอลัมน์ ห้ามใช้ derived table ที่ `GROUP BY` ทั้งตาราง
4. ชื่อและชนิดของคอลัมน์ต้องตรงตามตารางข้อ 3 ปรับได้เฉพาะ**วิธีหาค่า** ในจุดที่มีป้าย `[ปรับได้]`
5. MySQL / MariaDB: ค่าข้อความคงที่ (เช่น `'exam'`) ให้ครอบด้วย `CAST(... AS CHAR(n))`
   ไม่อย่างนั้นค่าจะติด collation ของโปรแกรมที่ใช้สร้าง view และคิวรี่ที่ต่อด้วย collation อื่นจะ error `Illegal mix of collations`
   (agent 1.4.0 ป้องกันเรื่องนี้ไว้เองสำหรับ `visit_path` และ `doctor_time_source` แต่ควรเขียน view ให้ถูกตั้งแต่ต้น)
6. ถ้าต้องเปลี่ยนโครงสร้าง ให้สร้างรุ่นใหม่ (`dhs_opd_visit_v2`) คู่กันไป ไม่แก้ทับรุ่นเดิม

## 3. สัญญาของ view (คอลัมน์ที่ agent ใช้)

ชนิด "text" = `VARCHAR`/`CHAR` (MySQL) หรือ `varchar`/`text` (PostgreSQL) · "datetime" = `DATETIME` (MySQL) หรือ `timestamp` ไม่มี time zone (PostgreSQL) · "0/1" = จำนวนเต็ม

| คอลัมน์ | ชนิด | ห้ามว่าง | ความหมาย | ที่มาใน view ตัวอย่าง (HOSxP) |
|---|---|:-:|---|---|
| `vn` | text | ✔ | เลข visit ใช้นับแถวซ้ำใน ViewCheck เท่านั้น ไม่ส่งออก | `ovst.vn` |
| `vstdate` | date | ✔ | วันที่มารับบริการ agent กรองด้วย `vstdate = วันที่ขอ` | `ovst.vstdate` |
| `arrive_at` | datetime | | เวลามาถึง ใช้แบ่งชั่วโมงและช่วงเวลา และเป็นจุดเริ่มของเวลารวม | `ovst.vstdate + ovst.vsttime` |
| `main_dep` | text | | รหัสห้องบริการหลัก (ว่าง = `UNK`) | `ovst.main_dep` |
| `main_dep_name` | text | | ชื่อห้อง | `kskdepartment.department` |
| `spclty` | text | | รหัสแผนก (ว่าง = `UNK`) | `ovst.spclty` |
| `spclty_name` | text | | ชื่อแผนก | `spclty.name` |
| `visit_path` | text | | เส้นทางที่ผู้ป่วยเดินใน visit นี้ (ดูข้อ 3.1) | `'exam'` ทุกแถว `[ปรับได้]` |
| `is_appointment` | 0/1 | ✔ | มาตามนัด | มีแถวใน `oapp` ที่ `hn` ตรงและ `nextdate = vstdate` |
| `is_cancelled` | 0/1 | ✔ | visit ถูกยกเลิก | `0` `[ปรับได้]` |
| `screen_begin_at` | datetime | | เริ่มซักประวัติ | ปุ่มจับเวลา `OPD-SCREEN` เวลาเริ่ม (ค่าน้อยสุด) |
| `screen_end_at` | datetime | | ซักประวัติเสร็จ | `OPD-SCREEN` เวลาจบ (ค่ามากสุด) ถ้าไม่มีใช้เวลาส่งคิวใน `pq_screen` |
| `lab_order_at` | datetime | | สั่ง Lab ครั้งแรก | `NULL` `[ปรับได้]` |
| `lab_report_at` | datetime | | รายงานผล Lab ครบ | `NULL` `[ปรับได้]` |
| `doctor_begin_at` | datetime | | แพทย์เริ่มตรวจ | `OPD-DOCTOR` เวลาเริ่ม ถ้าไม่มีใช้ลายเซ็นแรกใน `ovst_doctor_sign` |
| `doctor_end_at` | datetime | | แพทย์ตรวจเสร็จ | `OPD-DOCTOR` เวลาจบ |
| `rx_end_at` | datetime | | จ่ายยาเสร็จ | `OPD-RX-DISPENSE` เวลาจบ |
| `finance_end_at` | datetime | | การเงินเสร็จ | `OPD-FINANCE` เวลาจบ |
| `doctor_code` | text | | รหัสแพทย์ผู้ตรวจ ใช้นับจำนวนแพทย์ไม่ซ้ำ agent ทิ้งรหัสก่อนตอบ | `NULL` `[ปรับได้]` |
| `doctor_time_source` | text | | `timer` = `doctor_begin_at` มาจากปุ่มจับเวลา, `sign` = มาจากลายเซ็น, `NULL` = ไม่มี | คำนวณใน view |
| `has_timer` | 0/1 | ✔ | มีเวลาจากปุ่มจับเวลา OPD อย่างน้อย 1 จุด (ใช้ดูความครบของข้อมูล) | มีแถวใน `ovst_service_time` รหัสขึ้นต้น `OPD-` |

`ViewCheck` อ่านตาราง `ovst` และ `er_regist` ตรง ๆ ด้วย (นับ visit OPD ของวันนั้นมาเทียบกับ view)

### 3.1 `visit_path` เส้นทางที่ผู้ป่วยเดิน

`visit_path` บอกว่าผู้ป่วย**เดินเส้นทางไหน**ใน visit นี้ ไม่ใช่แผนก (แผนกและห้องใช้ `spclty` / `main_dep`)

| ค่า | ความหมาย |
|---|---|
| `exam` | visit ที่ตั้งใจให้พบแพทย์ (ซักประวัติ → พบแพทย์ → รับยา) เป็นค่าเริ่มต้น |
| `lab_only` | มาเจาะ Lab ล่วงหน้า ไม่พบแพทย์ใน visit นี้ |
| `service_only` | รับบริการอย่างเดียว ไม่ซักประวัติ ไม่พบแพทย์ ไม่รับยา เช่น นวดแผนไทย กายภาพบำบัดต่อเนื่อง |
| `unknown` | view ให้ค่า `NULL` (agent ใส่ให้) |

- visit ที่มี `doctor_begin_at` ถือเป็น `exam` เสมอ ไม่ว่า view จะให้ค่าอะไร
- เวลารอทุกขั้นยกเว้น `lab` คิดเฉพาะ `exam` ส่วนจำนวน visit และสถานะนับทุกเส้นทาง
- รายการค่าอาจเพิ่มในอนาคต agent ไม่ตรวจค่า ส่งค่าจาก view ออกไปตรง ๆ จึงไม่ต้องอัปเดต agent เมื่อมีเส้นทางใหม่ **ค่าที่ใช้ได้กำหนดโดยผู้รับข้อมูลปลายทาง** ให้ใช้ตัวพิมพ์เล็ก `a-z` และ `_` ยาวไม่เกิน 15 ตัว และอย่าใช้ข้อความว่าง (`''`) ถ้าไม่รู้ให้เป็น `NULL`
- view ตัวอย่างใส่ `'exam'` ทุกแถว รพ. ที่แยกได้ให้เปลี่ยนเป็น `CASE` เช่น `CAST(CASE WHEN o.main_dep IN ('xxx') THEN 'lab_only' ELSE 'exam' END AS CHAR(20))`

### agent ใช้คอลัมน์เหล่านี้อย่างไร

- **เส้นทาง:** visit ที่มี `doctor_begin_at` ถือเป็น `exam` เสมอ ค่า `NULL` ถือเป็น `unknown` (ข้อ 3.1)
- **ช่วงเวลาจาก `arrive_at`:** `morning` ก่อน 12:00 · `afternoon` 12:00–16:29 · `off_hours` ตั้งแต่ 16:30 · `unknown` ไม่มีเวลามาถึง (`arrive_hour = -1`)
- **ขั้นเวลา** (นับเป็นวินาทีเต็ม แล้วแปลงเป็นนาทีหลังรวม) คิดเมื่อมีทั้ง 2 จุด และเป็น `exam` ยกเว้น `lab`

  | ขั้น | สูตร |
  |---|---|
  | `wait_screen` | `screen_begin_at − arrive_at` |
  | `screen` | `screen_end_at − screen_begin_at` |
  | `wait_doctor` | `doctor_begin_at − screen_end_at` |
  | `doctor` | `doctor_end_at − doctor_begin_at` เฉพาะ `doctor_time_source = 'timer'` |
  | `wait_rx` | `rx_end_at − doctor_end_at` |
  | `lab` | `lab_report_at − lab_order_at` (ทุกทางเดิน ไม่บวกในเวลารวม) |
  | `total` | `COALESCE(rx_end_at, finance_end_at) − arrive_at` |
  | `total_complete` | `rx_end_at − arrive_at` เฉพาะ visit ที่ 5 ขั้นแรกอยู่ในช่วงปกติครบ |

  ค่าปกติ 0–720 นาที นำไปรวมใน `{ขั้น}_sum` และ `{ขั้น}_n` ค่าติดลบหรือเกิน 720 นาทีไม่นำไปเฉลี่ย นับใน `{ขั้น}_n_out_of_range`
- **สถานะ** ไล่ตามลำดับ ได้สถานะแรกที่ตรง: `cancelled` (`is_cancelled = 1`) → `completed` (มี `rx_end_at` หรือ `finance_end_at`) → `waiting_rx` (มี `doctor_end_at`) → `in_exam` (มี `doctor_begin_at`) → `waiting_lab` (มี `lab_order_at` ไม่มี `lab_report_at`) → `waiting_doctor` (มี `screen_end_at`) → `in_screen` (มี `screen_begin_at`) → `waiting_screen` (ที่เหลือ)

## 4. สิ่งที่ต้องเป็นจริง (ใช้ตรวจ view และ agent)

| ตรวจ | เงื่อนไข |
|---|---|
| ViewCheck / คิวรี่ 0 | `view_rows` = `view_distinct_vn` = `ovst_opd_rows` (ไม่เท่า = view ทำแถวซ้ำหรือแถวหาย) |
| WaitSummary / คิวรี่ 1 | ผลรวม `visits` ทุกแถว = `visits` ในส่วนหัว = `view_rows` ของวันเดียวกัน และไม่มีกลุ่มซ้ำ · ทุกแถว `visits_appointment` = `visits` × `is_appointment` (1.4.1 ขึ้นไป) |
| คิวรี่ 1 (ตรวจ) | `visits` ของทุกช่วงเวลารวมกัน = แถวทั้งวัน (`period` ว่าง) |
| ทุกขั้น ทุกแถว | `{ขั้น}_n ≤ visits` |
| StatusSnapshot / คิวรี่ 2 | ทุกแถว `total` = ผลรวม 8 สถานะ, `totals.total` = `grp_done + grp_waiting + grp_cancelled` และเท่ากับ `visits` ทั้งวันของ WaitSummary วันนี้ (ถ้าเรียกห่างกันไม่นาน) |

ถ้า `n_out_of_range` สูง หรือ `has_timer_n` ต่ำมากเมื่อเทียบกับ `total` แปลว่าหน้างานกดปุ่มจับเวลาไม่ครบหรือผิดลำดับ

## 5. ประสิทธิภาพ

- index ที่ต้องมี: `ovst(vstdate)`, `ovst_service_time(vn)`, `pq_screen(vn)`, `ovst_doctor_sign(vn)`, `er_regist(vn)`, `oapp(hn)` ดูได้จาก `table-check/` ข้อ 3
- คิวรี่สรุปใส่ `LIMIT 18446744073709551615` (MySQL) หรือ `OFFSET 0` (PostgreSQL) ไว้ในชั้นในโดยตั้งใจ เพื่อให้คำนวณค่าจาก view ครั้งเดียวต่อ visit **ห้ามลบ**
- agent ให้ฐานข้อมูลหยุดคิวรี่ OPD เองเมื่อเกิน 55 วินาที (MySQL 5.7.8+, MariaDB 10.1.2+, PostgreSQL) และรันคิวรี่ OPD ทีละตัวต่อ worker

## 6. ผลทดสอบ

ทดสอบ 16 ธ.ค. 2569 กับ **MySQL 8.4.3, MariaDB 10.6.21 และ PostgreSQL 10.7** ด้วยฐาน HOSxP จำลองข้อมูลชุดเดียวกัน 3,000 visit (2 วัน) ครอบคลุมเวลามีวินาที / เวลาติดลบ / เกิน 12 ชั่วโมง / ใช้ลายเซ็นแทนปุ่มแพทย์ / มีแค่การเงิน / รหัสห้องว่างหรือไม่มีในตาราง / ER / นัด / แพทย์ 10 คน เรียกผ่านแอปจริง

- JSON ของทั้ง 3 ฐานเหมือนกันทุกตัวเลขและชนิดข้อมูล และทุกจำนวน / ผลรวมนาทีตรงกับที่คำนวณแยกใน Python จากตารางดิบ
- ผ่านทุกข้อในข้อ 4 และทุกคิวรี่ใน `02_summary.sql` รันได้
- ไม่มีรหัสแพทย์ / VN / HN ในผลลัพธ์ (`doctors_on_duty` = 10)
- view ที่ช้าเกิน: ฐานข้อมูลหยุดคิวรี่เองและ agent ตอบ 504 ไม่มีคิวรี่ค้างในฐาน
- เวลาที่ใช้ต่อ endpoint 0.05–0.6 วินาที (index ครบ)

**ยังไม่ได้ทดสอบกับ HOSxP จริง, MySQL 5.x และฐานที่ใช้ charset `tis620` / `utf8mb3`**

## 7. ทำ view สำหรับฐานข้อมูลอื่น

ฐานข้อมูลชนิดอื่น (เช่น MSSQL) เขียน view ตามข้อ 2–3 ได้เลย โดยให้ชื่อและความหมายของคอลัมน์ตรงกัน
ส่วนที่ต้องแก้ในตัว agent ดูหัวข้อ "เพิ่มฐานข้อมูลชนิดใหม่" ใน [`README.md`](../../README.md) ของ repo
