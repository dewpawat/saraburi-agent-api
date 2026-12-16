-- ============================================================================
-- ตรวจความพร้อมของตาราง HOSxP สำหรับ Dashboard ระยะเวลารอคอย OPD
-- ฉบับ PostgreSQL (HOSxP XE / HOSxP บน PostgreSQL)
--
-- * อ่านอย่างเดียว (SELECT เท่านั้น) ไม่สร้าง ไม่แก้ ไม่ลบอะไรในฐาน
-- * ผลลัพธ์เป็นตัวเลขสรุป ไม่มี HN / VN / CID / ชื่อผู้ป่วย
-- * ดูข้อมูลย้อนหลัง 7 วัน (ไม่รวมวันนี้) แก้ได้ที่ CTE "p" ของแต่ละข้อ
-- * แนะนำให้รันนอกเวลาเร่งด่วน และรันทีละข้อ
--   ถ้าข้อไหนขึ้น error ว่าไม่มีตาราง/คอลัมน์ ให้จดไว้แล้วข้ามไปข้อถัดไปได้เลย
--   (บางโปรแกรมต้องกด Rollback ก่อนรันข้อถัดไป หลังเจอ error)
-- ============================================================================


-- ข้อ 0) รุ่นฐานข้อมูล และวันที่ visit ล่าสุดในฐาน
--   ถ้า last_vstdate เก่ากว่า date_to แปลว่าฐานนี้เป็นฐานสำเนา/สำรองที่ไม่เป็นปัจจุบัน
--   ให้แก้ CTE "p" ของแต่ละข้อให้เป็นช่วง 7 วันก่อน last_vstdate แล้วรันใหม่
SELECT version() AS db_version, current_database() AS db_name,
       CURRENT_DATE - 7 AS date_from, CURRENT_DATE - 1 AS date_to,
       (SELECT MAX(vstdate) FROM ovst) AS last_vstdate;


-- ข้อ 1) มีตารางที่ต้องใช้ครบไหม (approx_rows เป็นค่าประมาณ)
SELECT t.tbl AS table_name,
       CASE WHEN c.oid IS NULL THEN 'ไม่มี' ELSE 'มี' END AS found,
       c.reltuples::bigint AS approx_rows,
       n.nspname AS schema_name,
       t.purpose
FROM (VALUES
  ('ovst',              'visit หลัก (จำเป็น)'),
  ('ovst_service_time', 'ปุ่มจับเวลาแต่ละจุด (จำเป็น)'),
  ('pq_screen',         'เวลาส่งคิวจากจุดซักประวัติ'),
  ('ovst_doctor_sign',  'เวลาลงชื่อแพทย์ (สำรองเวลาพบแพทย์)'),
  ('er_regist',         'ใช้ตัด ER ออก'),
  ('kskdepartment',     'ชื่อห้องบริการ'),
  ('spclty',            'ชื่อแผนก'),
  ('oapp',              'นัดหมาย'),
  ('clinic',            'ชื่อคลินิกนัด'),
  ('service_time',      'แบบเก่า service1-20 (ใช้เทียบ)'),
  ('opdscreen',         'ซักประวัติ (ใช้เทียบ)'),
  ('ovst_queue',        'คิว (ใช้เทียบ)'),
  ('rx_operator',       'ห้องยา (ใช้เทียบ)')
) AS t(tbl, purpose)
LEFT JOIN pg_class c ON c.relname = t.tbl AND c.relkind IN ('r', 'p', 'v')
                    AND c.relnamespace NOT IN (SELECT oid FROM pg_namespace WHERE nspname IN ('pg_catalog', 'information_schema'))
LEFT JOIN pg_namespace n ON n.oid = c.relnamespace;


-- ข้อ 2) มีคอลัมน์ที่ต้องใช้ครบไหม
SELECT c.tbl AS table_name, c.col AS column_name,
       CASE WHEN i.column_name IS NULL THEN 'ไม่มี' ELSE 'มี' END AS found,
       i.data_type
FROM (VALUES
  ('ovst', 'vn'), ('ovst', 'hn'), ('ovst', 'vstdate'), ('ovst', 'vsttime'),
  ('ovst', 'main_dep'), ('ovst', 'cur_dep'), ('ovst', 'spclty'),
  ('ovst_service_time', 'vn'), ('ovst_service_time', 'ovst_service_time_type_code'),
  ('ovst_service_time', 'service_begin_datetime'), ('ovst_service_time', 'service_end_datetime'),
  ('pq_screen', 'vn'), ('pq_screen', 'screen_date'), ('pq_screen', 'screen_time'),
  ('ovst_doctor_sign', 'vn'), ('ovst_doctor_sign', 'depcode'), ('ovst_doctor_sign', 'sign_datetime'),
  ('er_regist', 'vn'),
  ('kskdepartment', 'depcode'), ('kskdepartment', 'department'),
  ('spclty', 'spclty'), ('spclty', 'name'),
  ('oapp', 'oapp_id'), ('oapp', 'hn'), ('oapp', 'nextdate'), ('oapp', 'clinic'),
  ('clinic', 'clinic'), ('clinic', 'name')
) AS c(tbl, col)
LEFT JOIN information_schema.columns i
       ON i.table_name = c.tbl AND i.column_name = c.col
      AND i.table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY c.tbl, c.col;


-- ข้อ 3) มี index ที่คอลัมน์ vn / vstdate ไหม (ถ้าไม่มี การดึงข้อมูลจะช้า)
SELECT tablename AS table_name, indexname AS index_name, indexdef
FROM pg_indexes
WHERE tablename IN ('ovst', 'ovst_service_time', 'pq_screen', 'ovst_doctor_sign', 'er_regist', 'service_time', 'oapp')
  AND (indexdef ~* '\(\s*"?vn"?' OR indexdef ~* '\(\s*"?vstdate"?' OR indexdef ~* '\(\s*"?nextdate"?')
ORDER BY tablename, indexname;


-- ข้อ 4) จำนวน visit ต่อวัน แยก OPD / ER (ใช้เป็นตัวหาร)
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT o.vstdate,
       COUNT(*) AS all_visits,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS er_visits,
       COUNT(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS opd_visits
FROM ovst o, p
WHERE o.vstdate BETWEEN p.d1 AND p.d2
GROUP BY o.vstdate
ORDER BY o.vstdate;


-- ข้อ 5) ปุ่มจับเวลา ovst_service_time: รหัสไหนถูกใช้จริง และบันทึกครบแค่ไหน
--   pct_of_visits = ร้อยละของ visit ทั้งหมดในช่วงวันที่ ที่มีรหัสนี้
--   n_end_before_begin = แถวที่เวลาจบก่อนเวลาเริ่ม (ข้อมูลผิดปกติ)
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2),
     tot AS (SELECT COUNT(*) AS n FROM ovst o, p WHERE o.vstdate BETWEEN p.d1 AND p.d2)
SELECT s.ovst_service_time_type_code AS type_code,
       COUNT(DISTINCT s.vn) AS visits_with_type,
       ROUND(100.0 * COUNT(DISTINCT s.vn) / NULLIF(MAX(tot.n), 0), 1) AS pct_of_visits,
       COUNT(*) AS rows_total,
       COUNT(s.service_begin_datetime) AS n_begin,
       COUNT(s.service_end_datetime) AS n_end,
       COUNT(*) FILTER (WHERE s.service_end_datetime < s.service_begin_datetime) AS n_end_before_begin,
       ROUND((AVG(EXTRACT(EPOCH FROM (s.service_end_datetime - s.service_begin_datetime)) / 60.0)
              FILTER (WHERE s.service_end_datetime >= s.service_begin_datetime))::numeric, 1) AS avg_duration_min
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
JOIN ovst_service_time s ON s.vn = o.vn
CROSS JOIN tot
GROUP BY s.ovst_service_time_type_code
ORDER BY visits_with_type DESC;


-- ข้อ 6) ครบ 5 ขั้นตอนกี่ visit (เฉพาะ OPD ไม่นับ ER) จาก ovst_service_time
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2),
x AS (
  SELECT s.vn,
         MIN(s.service_begin_datetime) FILTER (WHERE s.ovst_service_time_type_code = 'OPD-SCREEN')      AS scr_b,
         MAX(s.service_end_datetime)   FILTER (WHERE s.ovst_service_time_type_code = 'OPD-SCREEN')      AS scr_e,
         MIN(s.service_begin_datetime) FILTER (WHERE s.ovst_service_time_type_code = 'OPD-DOCTOR')      AS doc_b,
         MAX(s.service_end_datetime)   FILTER (WHERE s.ovst_service_time_type_code = 'OPD-DOCTOR')      AS doc_e,
         MAX(s.service_end_datetime)   FILTER (WHERE s.ovst_service_time_type_code = 'OPD-RX-DISPENSE') AS rx_e,
         MAX(s.service_end_datetime)   FILTER (WHERE s.ovst_service_time_type_code = 'OPD-FINANCE')     AS fin_e
  FROM p
  JOIN ovst o2 ON o2.vstdate BETWEEN p.d1 AND p.d2
  JOIN ovst_service_time s ON s.vn = o2.vn
  GROUP BY s.vn
)
SELECT COUNT(*) AS opd_visits,
       COUNT(x.scr_b) AS has_screen_begin,
       COUNT(x.scr_e) AS has_screen_end,
       COUNT(x.doc_b) AS has_doctor_begin,
       COUNT(x.doc_e) AS has_doctor_end,
       COUNT(x.rx_e)  AS has_rx_dispense_end,
       COUNT(x.fin_e) AS has_finance_end,
       COUNT(*) FILTER (WHERE x.scr_b IS NOT NULL AND x.doc_b IS NOT NULL AND x.doc_e IS NOT NULL
                          AND (x.rx_e IS NOT NULL OR x.fin_e IS NOT NULL)) AS has_all_steps
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
LEFT JOIN x ON x.vn = o.vn
WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn);


-- ข้อ 7) ห้องบริการ (main_dep) ไหนกดปุ่มจับเวลาแพทย์ (OPD-DOCTOR) บ้าง
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT rtrim(o.main_dep) AS main_dep, k.department,
       COUNT(*) AS opd_visits,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM ovst_service_time s
                        WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-DOCTOR'
                          AND s.service_begin_datetime IS NOT NULL)) AS has_doctor_timer,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM ovst_service_time s
                        WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-SCREEN'
                          AND s.service_begin_datetime IS NOT NULL)) AS has_screen_timer
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
LEFT JOIN kskdepartment k ON rtrim(k.depcode) = rtrim(o.main_dep)
WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)
GROUP BY rtrim(o.main_dep), k.department
ORDER BY opd_visits DESC
LIMIT 40;


-- ข้อ 8) pq_screen: visit ที่มีเวลาส่งคิวจากจุดซักประวัติ
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT COUNT(*) AS opd_visits,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM pq_screen q
                        WHERE q.vn = o.vn AND q.screen_date IS NOT NULL AND q.screen_time IS NOT NULL)) AS has_pq_screen
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn);


-- ข้อ 9) ovst_doctor_sign: ลงชื่อที่ห้องไหนบ้าง (ใช้กำหนดรหัสห้องตรวจแพทย์ของ รพ.)
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT rtrim(d.depcode) AS depcode, k.department,
       COUNT(DISTINCT d.vn) AS visits_signed,
       COUNT(*) AS signs
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
JOIN ovst_doctor_sign d ON d.vn = o.vn
LEFT JOIN kskdepartment k ON rtrim(k.depcode) = rtrim(d.depcode)
WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)
GROUP BY rtrim(d.depcode), k.department
ORDER BY visits_signed DESC
LIMIT 40;


-- ข้อ 10) ตารางแบบเก่า service_time (service1-20): ช่องไหนมีเวลาจริง (ไม่ใช่ 00:00:00)
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT COUNT(*) AS visits_with_row,
       COUNT(NULLIF(st.service20, '00:00:00'::time)) AS s20_register,
       COUNT(NULLIF(st.service4,  '00:00:00'::time)) AS s4_call_screen,
       COUNT(NULLIF(st.service11, '00:00:00'::time)) AS s11_screen_done,
       COUNT(NULLIF(st.service5,  '00:00:00'::time)) AS s5_doctor_begin,
       COUNT(NULLIF(st.service12, '00:00:00'::time)) AS s12_doctor_rx,
       COUNT(NULLIF(st.service6,  '00:00:00'::time)) AS s6_rx_key,
       COUNT(NULLIF(st.service16, '00:00:00'::time)) AS s16_rx_pay
FROM p
JOIN ovst o ON o.vstdate BETWEEN p.d1 AND p.d2
JOIN service_time st ON st.vn = o.vn;


-- ข้อ 11) นัดหมาย: จำนวนนัดต่อวัน และจำนวนที่มาตามนัด (มี visit วันเดียวกัน)
--   ใช้ hn จับคู่ภายในคิวรี่เท่านั้น ผลลัพธ์เป็นตัวเลขรวม
WITH p AS (SELECT CURRENT_DATE - 7 AS d1, CURRENT_DATE - 1 AS d2)
SELECT a.nextdate,
       COUNT(*) AS appointments,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM ovst o WHERE o.hn = a.hn AND o.vstdate = a.nextdate)) AS arrived
FROM p
JOIN oapp a ON a.nextdate BETWEEN p.d1 AND p.d2
GROUP BY a.nextdate
ORDER BY a.nextdate;
