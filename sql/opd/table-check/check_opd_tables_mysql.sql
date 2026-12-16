-- ============================================================================
-- ตรวจความพร้อมของตาราง HOSxP สำหรับ Dashboard ระยะเวลารอคอย OPD
-- ฉบับ MySQL / MariaDB
--
-- * อ่านอย่างเดียว (SELECT เท่านั้น) ไม่สร้าง ไม่แก้ ไม่ลบอะไรในฐาน
-- * ผลลัพธ์เป็นตัวเลขสรุป ไม่มี HN / VN / CID / ชื่อผู้ป่วย
-- * ดูข้อมูลย้อนหลัง 7 วัน (ไม่รวมวันนี้) แก้ได้ที่ SET ด้านล่าง
-- * แนะนำให้รันนอกเวลาเร่งด่วน และรันทีละข้อ
--   ถ้าข้อไหนขึ้น error ว่าไม่มีตาราง/คอลัมน์ ให้จดไว้แล้วข้ามไปข้อถัดไปได้เลย
-- ============================================================================

SET @d1 = CURDATE() - INTERVAL 7 DAY;
SET @d2 = CURDATE() - INTERVAL 1 DAY;


-- ข้อ 0) รุ่นฐานข้อมูล และวันที่ visit ล่าสุดในฐาน
--   ถ้า last_vstdate เก่ากว่า date_to แปลว่าฐานนี้เป็นฐานสำเนา/สำรองที่ไม่เป็นปัจจุบัน
--   ให้แก้ SET @d1 / @d2 ให้เป็นช่วง 7 วันก่อน last_vstdate แล้วรันใหม่
SELECT VERSION() AS db_version, DATABASE() AS db_name, @d1 AS date_from, @d2 AS date_to,
       (SELECT MAX(vstdate) FROM ovst) AS last_vstdate;


-- ข้อ 1) มีตารางที่ต้องใช้ครบไหม (approx_rows เป็นค่าประมาณ)
SELECT t.tbl AS table_name,
       CASE WHEN i.table_name IS NULL THEN 'ไม่มี' ELSE 'มี' END AS found,
       i.table_rows AS approx_rows,
       t.purpose
FROM (
          SELECT 'ovst' AS tbl, 'visit หลัก (จำเป็น)' AS purpose
UNION ALL SELECT 'ovst_service_time', 'ปุ่มจับเวลาแต่ละจุด (จำเป็น)'
UNION ALL SELECT 'pq_screen', 'เวลาส่งคิวจากจุดซักประวัติ'
UNION ALL SELECT 'ovst_doctor_sign', 'เวลาลงชื่อแพทย์ (สำรองเวลาพบแพทย์)'
UNION ALL SELECT 'er_regist', 'ใช้ตัด ER ออก'
UNION ALL SELECT 'kskdepartment', 'ชื่อห้องบริการ'
UNION ALL SELECT 'spclty', 'ชื่อแผนก'
UNION ALL SELECT 'oapp', 'นัดหมาย'
UNION ALL SELECT 'clinic', 'ชื่อคลินิกนัด'
UNION ALL SELECT 'service_time', 'แบบเก่า service1-20 (ใช้เทียบ)'
UNION ALL SELECT 'opdscreen', 'ซักประวัติ (ใช้เทียบ)'
UNION ALL SELECT 'ovst_queue', 'คิว (ใช้เทียบ)'
UNION ALL SELECT 'rx_operator', 'ห้องยา (ใช้เทียบ)'
) t
LEFT JOIN information_schema.tables i
       ON i.table_schema = DATABASE() AND i.table_name = t.tbl;


-- ข้อ 2) มีคอลัมน์ที่ต้องใช้ครบไหม
SELECT c.tbl AS table_name, c.col AS column_name,
       CASE WHEN i.column_name IS NULL THEN 'ไม่มี' ELSE 'มี' END AS found,
       i.column_type AS column_type
FROM (
          SELECT 'ovst' AS tbl, 'vn' AS col
UNION ALL SELECT 'ovst', 'vstdate'
UNION ALL SELECT 'ovst', 'vsttime'
UNION ALL SELECT 'ovst', 'main_dep'
UNION ALL SELECT 'ovst', 'cur_dep'
UNION ALL SELECT 'ovst', 'spclty'
UNION ALL SELECT 'ovst_service_time', 'vn'
UNION ALL SELECT 'ovst_service_time', 'ovst_service_time_type_code'
UNION ALL SELECT 'ovst_service_time', 'service_begin_datetime'
UNION ALL SELECT 'ovst_service_time', 'service_end_datetime'
UNION ALL SELECT 'pq_screen', 'vn'
UNION ALL SELECT 'pq_screen', 'screen_date'
UNION ALL SELECT 'pq_screen', 'screen_time'
UNION ALL SELECT 'ovst_doctor_sign', 'vn'
UNION ALL SELECT 'ovst_doctor_sign', 'depcode'
UNION ALL SELECT 'ovst_doctor_sign', 'sign_datetime'
UNION ALL SELECT 'er_regist', 'vn'
UNION ALL SELECT 'kskdepartment', 'depcode'
UNION ALL SELECT 'kskdepartment', 'department'
UNION ALL SELECT 'spclty', 'spclty'
UNION ALL SELECT 'spclty', 'name'
UNION ALL SELECT 'oapp', 'oapp_id'
UNION ALL SELECT 'oapp', 'nextdate'
UNION ALL SELECT 'oapp', 'clinic'
UNION ALL SELECT 'oapp', 'hn'
UNION ALL SELECT 'ovst', 'hn'
UNION ALL SELECT 'clinic', 'clinic'
UNION ALL SELECT 'clinic', 'name'
) c
LEFT JOIN information_schema.columns i
       ON i.table_schema = DATABASE() AND i.table_name = c.tbl AND i.column_name = c.col
ORDER BY c.tbl, c.col;


-- ข้อ 3) มี index ที่คอลัมน์ vn / vstdate ไหม (ถ้าไม่มี การดึงข้อมูลจะช้า)
SELECT table_name AS table_name, index_name AS index_name, column_name AS column_name, seq_in_index AS seq_in_index
FROM information_schema.statistics
WHERE table_schema = DATABASE()
  AND (   (table_name IN ('ovst_service_time', 'pq_screen', 'ovst_doctor_sign', 'er_regist', 'service_time') AND column_name = 'vn')
       OR (table_name = 'ovst' AND column_name IN ('vn', 'vstdate'))
       OR (table_name = 'oapp' AND column_name = 'nextdate'))
ORDER BY table_name, index_name, seq_in_index;


-- ข้อ 4) จำนวน visit ต่อวัน แยก OPD / ER (ใช้เป็นตัวหาร)
SELECT o.vstdate,
       COUNT(*) AS all_visits,
       SUM(EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS er_visits,
       SUM(NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS opd_visits
FROM ovst o
WHERE o.vstdate BETWEEN @d1 AND @d2
GROUP BY o.vstdate
ORDER BY o.vstdate;


-- ข้อ 5) ปุ่มจับเวลา ovst_service_time: รหัสไหนถูกใช้จริง และบันทึกครบแค่ไหน
--   pct_of_visits = ร้อยละของ visit ทั้งหมดในช่วงวันที่ ที่มีรหัสนี้
--   n_end_before_begin = แถวที่เวลาจบก่อนเวลาเริ่ม (ข้อมูลผิดปกติ)
SELECT s.ovst_service_time_type_code AS type_code,
       COUNT(DISTINCT s.vn) AS visits_with_type,
       ROUND(100 * COUNT(DISTINCT s.vn) / NULLIF((SELECT COUNT(*) FROM ovst o2 WHERE o2.vstdate BETWEEN @d1 AND @d2), 0), 1) AS pct_of_visits,
       COUNT(*) AS rows_total,
       SUM(s.service_begin_datetime IS NOT NULL) AS n_begin,
       SUM(s.service_end_datetime IS NOT NULL) AS n_end,
       SUM(s.service_end_datetime < s.service_begin_datetime) AS n_end_before_begin,
       ROUND(AVG(CASE WHEN s.service_end_datetime >= s.service_begin_datetime
                      THEN TIMESTAMPDIFF(MINUTE, s.service_begin_datetime, s.service_end_datetime) END), 1) AS avg_duration_min
FROM ovst o
JOIN ovst_service_time s ON s.vn = o.vn
WHERE o.vstdate BETWEEN @d1 AND @d2
GROUP BY s.ovst_service_time_type_code
ORDER BY visits_with_type DESC;


-- ข้อ 6) ครบ 5 ขั้นตอนกี่ visit (เฉพาะ OPD ไม่นับ ER) จาก ovst_service_time
SELECT COUNT(*) AS opd_visits,
       SUM(x.scr_b IS NOT NULL) AS has_screen_begin,
       SUM(x.scr_e IS NOT NULL) AS has_screen_end,
       SUM(x.doc_b IS NOT NULL) AS has_doctor_begin,
       SUM(x.doc_e IS NOT NULL) AS has_doctor_end,
       SUM(x.rx_e  IS NOT NULL) AS has_rx_dispense_end,
       SUM(x.fin_e IS NOT NULL) AS has_finance_end,
       SUM(x.scr_b IS NOT NULL AND x.doc_b IS NOT NULL AND x.doc_e IS NOT NULL
           AND (x.rx_e IS NOT NULL OR x.fin_e IS NOT NULL)) AS has_all_steps
FROM ovst o
LEFT JOIN (
    SELECT s.vn,
           MIN(CASE WHEN s.ovst_service_time_type_code = 'OPD-SCREEN'      THEN s.service_begin_datetime END) AS scr_b,
           MAX(CASE WHEN s.ovst_service_time_type_code = 'OPD-SCREEN'      THEN s.service_end_datetime   END) AS scr_e,
           MIN(CASE WHEN s.ovst_service_time_type_code = 'OPD-DOCTOR'      THEN s.service_begin_datetime END) AS doc_b,
           MAX(CASE WHEN s.ovst_service_time_type_code = 'OPD-DOCTOR'      THEN s.service_end_datetime   END) AS doc_e,
           MAX(CASE WHEN s.ovst_service_time_type_code = 'OPD-RX-DISPENSE' THEN s.service_end_datetime   END) AS rx_e,
           MAX(CASE WHEN s.ovst_service_time_type_code = 'OPD-FINANCE'     THEN s.service_end_datetime   END) AS fin_e
    FROM ovst o2
    JOIN ovst_service_time s ON s.vn = o2.vn
    WHERE o2.vstdate BETWEEN @d1 AND @d2
    GROUP BY s.vn
) x ON x.vn = o.vn
WHERE o.vstdate BETWEEN @d1 AND @d2
  AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn);


-- ข้อ 7) ห้องบริการ (main_dep) ไหนกดปุ่มจับเวลาแพทย์ (OPD-DOCTOR) บ้าง
--   ใช้ดูว่าห้องตรวจไหนใช้ปุ่มจับเวลา ห้องไหนไม่ใช้
SELECT o.main_dep, k.department,
       COUNT(*) AS opd_visits,
       SUM(EXISTS (SELECT 1 FROM ovst_service_time s
                   WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-DOCTOR'
                     AND s.service_begin_datetime IS NOT NULL)) AS has_doctor_timer,
       SUM(EXISTS (SELECT 1 FROM ovst_service_time s
                   WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-SCREEN'
                     AND s.service_begin_datetime IS NOT NULL)) AS has_screen_timer
FROM ovst o
LEFT JOIN kskdepartment k ON k.depcode = o.main_dep
WHERE o.vstdate BETWEEN @d1 AND @d2
  AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)
GROUP BY o.main_dep, k.department
ORDER BY opd_visits DESC
LIMIT 40;


-- ข้อ 8) pq_screen: visit ที่มีเวลาส่งคิวจากจุดซักประวัติ
SELECT COUNT(*) AS opd_visits,
       SUM(EXISTS (SELECT 1 FROM pq_screen q
                   WHERE q.vn = o.vn AND q.screen_date IS NOT NULL AND q.screen_time IS NOT NULL)) AS has_pq_screen
FROM ovst o
WHERE o.vstdate BETWEEN @d1 AND @d2
  AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn);


-- ข้อ 9) ovst_doctor_sign: ลงชื่อที่ห้องไหนบ้าง (ใช้กำหนดรหัสห้องตรวจแพทย์ของ รพ.)
SELECT d.depcode, k.department,
       COUNT(DISTINCT d.vn) AS visits_signed,
       COUNT(*) AS signs
FROM ovst o
JOIN ovst_doctor_sign d ON d.vn = o.vn
LEFT JOIN kskdepartment k ON k.depcode = d.depcode
WHERE o.vstdate BETWEEN @d1 AND @d2
  AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)
GROUP BY d.depcode, k.department
ORDER BY visits_signed DESC
LIMIT 40;


-- ข้อ 10) ตารางแบบเก่า service_time (service1-20): ช่องไหนมีเวลาจริง (ไม่ใช่ 00:00:00)
--   ใช้เทียบกับ ovst_service_time ว่า รพ. บันทึกเวลาไว้ที่ไหน
SELECT COUNT(*) AS visits_with_row,
       SUM(NULLIF(st.service20, '00:00:00') IS NOT NULL) AS s20_register,
       SUM(NULLIF(st.service4,  '00:00:00') IS NOT NULL) AS s4_call_screen,
       SUM(NULLIF(st.service11, '00:00:00') IS NOT NULL) AS s11_screen_done,
       SUM(NULLIF(st.service5,  '00:00:00') IS NOT NULL) AS s5_doctor_begin,
       SUM(NULLIF(st.service12, '00:00:00') IS NOT NULL) AS s12_doctor_rx,
       SUM(NULLIF(st.service6,  '00:00:00') IS NOT NULL) AS s6_rx_key,
       SUM(NULLIF(st.service16, '00:00:00') IS NOT NULL) AS s16_rx_pay
FROM ovst o
JOIN service_time st ON st.vn = o.vn
WHERE o.vstdate BETWEEN @d1 AND @d2;


-- ข้อ 11) นัดหมาย: จำนวนนัดต่อวัน และจำนวนที่มาตามนัด (มี visit วันเดียวกัน)
--   ใช้ hn จับคู่ภายในคิวรี่เท่านั้น ผลลัพธ์เป็นตัวเลขรวม
SELECT a.nextdate,
       COUNT(*) AS appointments,
       SUM(EXISTS (SELECT 1 FROM ovst o WHERE o.hn = a.hn AND o.vstdate = a.nextdate)) AS arrived
FROM oapp a
WHERE a.nextdate BETWEEN @d1 AND @d2
GROUP BY a.nextdate
ORDER BY a.nextdate;
