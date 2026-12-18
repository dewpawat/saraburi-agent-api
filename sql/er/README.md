# ER: view กลาง `dhs_er_visit_v1` (ชุดข้อมูล `er-1`) และ ER คุณภาพ (`er-quality-1`)

ใช้กับ endpoint ER ของ agent ตั้งแต่ 1.5.0 ส่งออกเฉพาะตัวเลขสรุป ไม่มี HN / VN / ชื่อผู้ป่วย

| endpoint | อ่านจาก | ต้องมี view ไหม |
|---|---|:-:|
| `POST /api/v1/er/Quality` | ตาราง HOSxP ตรง (`er_regist`, `ovst`, `opdscreen`, `ipt`) ด้วยคิวรี่ One ER ที่จังหวัดตกลงใช้ | ไม่ต้อง |
| `POST /api/v1/er/ViewCheck` | view + `er_regist` | ต้อง |
| `POST /api/v1/er/WaitSummary` | view | ต้อง |

ถ้ายังไม่สร้าง view: `Quality` ใช้ได้ตามปกติ ส่วน `ViewCheck` / `WaitSummary` ตอบ `503 VIEW_NOT_FOUND` endpoint อื่นของ agent ไม่กระทบ

| ไฟล์ | ใช้ทำอะไร | ใครรัน |
|---|---|---|
| `table-check/` | สำรวจตาราง ER ของ HOSxP ก่อนปรับ view (ชนิดเวลา, รหัสระดับ, รหัสจำหน่าย, ปุ่มจับเวลา, Lab, index) | ผู้ทดสอบ (อ่านอย่างเดียว) |
| `mysql/01_views.sql`, `postgresql/01_views.sql` | โครง view ให้ รพ. ปรับจุดที่มีป้าย `[ปรับได้]` แล้วสร้าง | DBA ของ รพ. |
| `mysql/02_summary.sql`, `postgresql/02_summary.sql` | คิวรี่เดียวกับที่ agent รัน (0 ตรวจ view, 1 รอคอย, 2 คุณภาพ) | ผู้ทดสอบ |
| `make_summary.py` | สร้าง `02_summary.sql` ใหม่จาก `app/sql/er.py` | ผู้พัฒนา |

## 1. ติดตั้ง (DBA ของ รพ.)

1. รัน `table-check/` ตามชนิดฐานข้อมูล ทีละข้อ
2. เปิด `01_views.sql` ปรับจุด `[ปรับได้]` ตามผลข้อ 1 (โดยเฉพาะ: ชนิดเวลา, ตารางแปลงระดับคัดแยก, รหัส `er_dch_type`)
3. รัน `01_views.sql` บนฐาน HOSxP แล้วให้สิทธิ์ user ของ agent `SELECT` view (คำสั่งอยู่หัวไฟล์)
4. เรียก `POST /api/v1/er/ViewCheck` (หรือคิวรี่ 0 ใน `02_summary.sql`) ต้องได้ `view_rows = view_distinct_vn = er_regist_rows` (`"ok": true`)
   ดู `{column}_n` ด้วย: คอลัมน์ที่ได้ 0 คือยังหาค่าไม่ได้ (ขั้นที่ใช้คอลัมน์นั้นจะขึ้น "วัดไม่ได้" บน Dashboard)

## 2. กฎการเขียน view

1. 1 แถว = 1 แถวของ `er_regist` (1 visit ที่เข้า ER)
2. ห้าม `GROUP BY` / `DISTINCT` / `UNION` / `LIMIT` ในระดับบนของ view
3. ค่าจากตารางลูกใช้ subquery ผูกด้วย `vn` ทีละคอลัมน์
4. ชื่อ ลำดับ และชนิดคอลัมน์ต้องตรงตามข้อ 3 ปรับได้เฉพาะวิธีหาค่า
5. ไม่มีข้อมูล = `NULL` ห้ามใส่ค่าสมมติ (เช่น ระดับ 5 ให้คนที่ไม่ได้ลงระดับ, 0 นาที)
6. MySQL / MariaDB: ค่าข้อความคงที่ครอบด้วย `CAST(... AS CHAR(n))`
7. เปลี่ยนโครงสร้างให้สร้าง `dhs_er_visit_v2` คู่ไป ไม่แก้ทับ

## 3. สัญญาของ view

ชนิด "datetime" = `DATETIME` (MySQL) / `timestamp` ไม่มี time zone (PostgreSQL)

| # | คอลัมน์ | ชนิด | ความหมาย | ค่าตั้งต้นในโครง view |
|:-:|---|---|---|---|
| 1 | `vn` | text | เลข visit ใช้นับแถวซ้ำใน ViewCheck เท่านั้น ไม่ส่งออก | `er_regist.vn` |
| 2 | `vstdate` | date | วันที่เข้า ER (agent กรอง `vstdate = วันที่ขอ`) | `er_regist.vstdate` |
| 3 | `arrive_at` | datetime | เข้า ER | `er_regist.enter_er_time` สำรอง `ovst.vstdate + vsttime` |
| 4 | `triage_level` | int 1-5 / NULL | ระดับคัดแยก (1 Resuscitation … 5 Non urgency) **ไม่ได้ลงระดับ = NULL** ค่าอื่นนอก 1-5 agent ถือเป็นไม่ระบุ | `er_emergency_level_id` สำรองแปลงจาก `er_emergency_type` `[ปรับได้]` |
| 5 | `triage_at` | datetime | คัดแยกเสร็จ | `triage_datetime` สำรอง `enter_er_time + time_to_triage_second` `[ปรับได้]` |
| 6 | `doctor_begin_at` | datetime | แพทย์เริ่มรักษา | `NULL` `[ปรับได้]` |
| 7 | `lab_order_at` | datetime | สั่ง Lab ครั้งแรก | `NULL` `[ปรับได้]` |
| 8 | `lab_report_at` | datetime | ผล Lab ออกครบ | `NULL` `[ปรับได้]` |
| 9 | `rx_end_at` | datetime | จ่ายยาเสร็จ | `NULL` `[ปรับได้]` |
| 10 | `er_end_at` | datetime | ออกจาก ER | `er_regist.finish_time` `[ปรับได้]` |
| 11 | `disposition` | text | `home` / `admit` / `refer` / `death` / `other` · ยังไม่จำหน่าย = NULL · ค่าอื่น agent ถือเป็น `other` | CASE จาก `er_dch_type` + มีแถวใน `ipt` = `admit` `[ปรับได้]` |
| 12 | `admit_at` | datetime | ออกเลข AN | `ipt.regdate + regtime` |
| 13 | `has_timer` | 0/1 | มีการกดปุ่มจับเวลาอย่างน้อย 1 จุด | มีแถวใน `ovst_service_time` `[ปรับได้]` |

## 4. ช่วงเวลาและเกณฑ์ที่ agent คิด (WaitSummary)

| ขั้น | สูตร |
|---|---|
| `triage` | `triage_at − arrive_at` |
| `doctor` | `doctor_begin_at − arrive_at` |
| `lab` | `lab_report_at − lab_order_at` (ซ้อนอยู่ใน `los` ไม่บวกเพิ่ม) |
| `rx` | `rx_end_at − doctor_begin_at` |
| `los` | `er_end_at − arrive_at` |
| `admit_stay` | `COALESCE(er_end_at, admit_at) − arrive_at` เฉพาะ `disposition = 'admit'` |

- ทุกขั้นส่ง `{step}_sum` (นาที), `{step}_n`, `{step}_n_out_of_range` คิดเฉพาะค่า 0-1440 นาที ค่าเฉลี่ย = `sum / n`
- เกณฑ์ตามระดับ (ค่าตั้งต้น SLA ของ HOSxP): ระดับ 1 `triage` ≤ 4 นาที · ระดับ 2 `doctor` ≤ 10 นาที · ระดับ 3-5 `los` ≤ 120 นาที
  `sla_n` = ผู้ป่วยที่มีค่าขั้นของระดับตัวเอง (วัดได้) · `sla_pass_n` = ในนั้นที่ผ่าน · ไม่ระบุระดับไม่คิด · ไม่มีเวลา = วัดไม่ได้ ไม่นับว่าผ่าน
- `admit_within_target_n` = admit ที่ `admit_stay` ≤ 120 นาที
- 1 แถวผลลัพธ์ = ชั่วโมงที่มาถึง (`-1` = ไม่มีเวลา) x `triage_level` (`0` = ไม่ระบุ) x `disposition` (`none` = ยังไม่จำหน่าย)

## 5. ER คุณภาพ (Quality)

คิวรี่ One ER ตามที่ได้มา แก้เฉพาะ `CURDATE()` / `CURRENT_DATE` เป็นวันที่ที่ขอ ได้ 1 แถว 15 ค่า:
`total_er_visits`, `waiting_in_er`, `esi_1_resus` … `esi_5_non`, `avg_triage_minutes`, `triage_within_4m_count`,
`admit_from_er_count`, `waiting_admit_in_er`, `avg_admit_stay_minutes`, `admit_within_2h_count`, `admit_over_2h_count`, `after_hours_non_urgent`

ลักษณะของคิวรี่นี้ (คงไว้ตามข้อตกลง ไม่ใช่ข้อผิดพลาดของ agent):
- ผู้ป่วยที่ไม่ได้ลงระดับนับเป็น ESI 5 (ต่างจาก WaitSummary ที่แยกเป็นไม่ระบุ)
- ผู้ป่วยที่ไม่มีเวลาคัดแยกเลยนับว่าคัดแยกภายใน 4 นาที
- เวลา admit ถูกบีบไว้ 5-480 นาที และผู้ป่วยที่ยังไม่ออกจาก ER ใช้เวลาปัจจุบัน (`NOW()`) ของฐานข้อมูล
- `total_er_visits` ต้องเท่ากับ `view_rows` ของ ViewCheck วันเดียวกัน (นับ `er_regist` เหมือนกัน)
