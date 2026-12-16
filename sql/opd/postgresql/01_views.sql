-- =====================================================================
-- View กลาง OPD (HOSxP บน PostgreSQL)  รุ่น opd-1
-- สร้าง view dhs_opd_visit_v1: 1 แถว = 1 visit ของ OPD (ไม่รวม ER)
--
-- ผู้รัน: DBA ของ รพ. (ต้องมีสิทธิ์ CREATE VIEW)
-- หลังสร้างเสร็จ ให้สิทธิ์ agent อ่านอย่างเดียว:
--   GRANT SELECT ON dhs_opd_visit_v1 TO agent_user;
-- (PostgreSQL: view อ่านตารางต้นทางด้วยสิทธิ์ของเจ้าของ view
--  ให้ DBA เป็นผู้สร้าง และให้ agent มีสิทธิ์ SELECT เฉพาะ view)
--
-- กฎการเขียน view (ห้ามแก้ส่วนนี้):
--   1. ห้าม GROUP BY / DISTINCT / UNION / LIMIT ในระดับบนของ view
--      ไม่อย่างนั้นจะกรองวันที่ได้ไม่ดี ต้องอ่านทั้งตาราง
--   2. ค่าจากตารางลูกให้ใช้ subquery ทีละคอลัมน์ (ผูกด้วย vn)
--      ห้ามใช้ derived table ที่ GROUP BY ทั้งตาราง
--   3. ชื่อคอลัมน์และชนิดข้อมูลต้องตรงกับ sql/opd/README.md ทุก รพ.
--
-- จุดที่ รพ. ปรับได้ (มีคำว่า [ปรับได้] กำกับ):
--   visit_path, is_cancelled, lab_order_at, lab_report_at, doctor_code
--   และแหล่งเวลาถ้า รพ. ใช้ระบบคิวของตัวเอง
-- =====================================================================

CREATE OR REPLACE VIEW dhs_opd_visit_v1 AS
SELECT
    o.vn                                   AS vn,              -- ใช้ภายใน รพ. เท่านั้น
    o.vstdate                              AS vstdate,
    (o.vstdate + o.vsttime)               AS arrive_at,
    o.main_dep                             AS main_dep,
    k.department                           AS main_dep_name,
    o.spclty                               AS spclty,
    sp.name                                AS spclty_name,

    -- [ปรับได้] เส้นทางที่ผู้ป่วยเดิน (ไม่ใช่แผนก): exam = ตั้งใจให้พบแพทย์ (ค่าเริ่มต้น)
    -- รพ. ที่มีนัดเจาะ lab ล่วงหน้า / รับบริการอย่างเดียว เปลี่ยนเป็น CASE ได้ เช่น
    --   CASE WHEN o.main_dep IN ('xxx') THEN 'lab_only' ELSE 'exam' END
    -- ค่าที่ใช้ตอนนี้: exam / lab_only / service_only (NULL = unknown) ดู sql/opd/README.md ข้อ 3.1
    -- ตัวพิมพ์เล็ก a-z และ _ ไม่เกิน 15 ตัว
    -- (ถ้า visit มีเวลาพบแพทย์ คิวรี่สรุปจะถือเป็น exam ให้เอง)
    'exam'::varchar                        AS visit_path,

    CASE WHEN EXISTS (SELECT 1 FROM oapp a
                      WHERE a.hn = o.hn AND a.nextdate = o.vstdate)
         THEN 1 ELSE 0 END                 AS is_appointment,

    -- [ปรับได้] ยังไม่ทราบวิธีระบุ visit ที่ยกเลิกใน HOSxP
    0                                      AS is_cancelled,

    (SELECT MIN(s.service_begin_datetime) FROM ovst_service_time s
      WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-SCREEN') AS screen_begin_at,
    COALESCE(
      (SELECT MAX(s.service_end_datetime) FROM ovst_service_time s
        WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-SCREEN'),
      (SELECT MIN(q.screen_date + q.screen_time) FROM pq_screen q
        WHERE q.vn = o.vn))                                   AS screen_end_at,

    -- [ปรับได้] ยังไม่ยืนยันตาราง lab_head
    CAST(NULL AS timestamp)                 AS lab_order_at,
    CAST(NULL AS timestamp)                 AS lab_report_at,

    COALESCE(
      (SELECT MIN(s.service_begin_datetime) FROM ovst_service_time s
        WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-DOCTOR'),
      (SELECT MIN(d.sign_datetime) FROM ovst_doctor_sign d
        WHERE d.vn = o.vn))                                   AS doctor_begin_at,
    (SELECT MAX(s.service_end_datetime) FROM ovst_service_time s
      WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-DOCTOR') AS doctor_end_at,
    (SELECT MAX(s.service_end_datetime) FROM ovst_service_time s
      WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-RX-DISPENSE') AS rx_end_at,
    (SELECT MAX(s.service_end_datetime) FROM ovst_service_time s
      WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-FINANCE') AS finance_end_at,

    -- [ปรับได้] ยังไม่ได้เลือกแหล่งรหัสแพทย์
    CAST(NULL AS varchar(20))                 AS doctor_code,

    CASE
      WHEN EXISTS (SELECT 1 FROM ovst_service_time s
                   WHERE s.vn = o.vn AND s.ovst_service_time_type_code = 'OPD-DOCTOR'
                     AND s.service_begin_datetime IS NOT NULL) THEN 'timer'::varchar
      WHEN EXISTS (SELECT 1 FROM ovst_doctor_sign d
                   WHERE d.vn = o.vn AND d.sign_datetime IS NOT NULL) THEN 'sign'::varchar
    END                                    AS doctor_time_source,

    -- มีเวลาจากปุ่มจับเวลา OPD อย่างน้อย 1 จุด (ใช้ดูความครบของข้อมูล)
    CASE WHEN EXISTS (SELECT 1 FROM ovst_service_time s
                      WHERE s.vn = o.vn AND s.ovst_service_time_type_code LIKE 'OPD-%')
         THEN 1 ELSE 0 END                 AS has_timer
FROM ovst o
LEFT JOIN kskdepartment k ON k.depcode = o.main_dep
LEFT JOIN spclty sp       ON sp.spclty = o.spclty
WHERE NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn);

