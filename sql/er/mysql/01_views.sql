-- =====================================================================
-- View กลาง ER (HOSxP บน MySQL / MariaDB)  รุ่น er-1   ** โครงตั้งต้น ให้ รพ. ปรับ **
-- สร้าง view dhs_er_visit_v1: 1 แถว = 1 visit ที่มีแถวใน er_regist
-- ความหมายของทุกคอลัมน์และค่าที่ใช้ได้: sql/er/README.md
--
-- ผู้รัน: DBA ของ รพ. (ต้องมีสิทธิ์ CREATE VIEW)
-- หลังสร้างเสร็จ ให้สิทธิ์ agent อ่านอย่างเดียว:
--   GRANT SELECT ON hos.dhs_er_visit_v1 TO 'agent_user'@'%';
--
-- กฎการเขียน view (ห้ามแก้ส่วนนี้):
--   1. ห้าม GROUP BY / DISTINCT / UNION / LIMIT ใน view
--   2. ค่าจากตารางลูกให้ใช้ subquery ทีละคอลัมน์ (ผูกด้วย vn)
--   3. ห้ามเปลี่ยนชื่อคอลัมน์ ลำดับ หรือชนิดข้อมูล ปรับได้เฉพาะ "วิธีหาค่า"
--   4. ค่าข้อความคงที่ให้ครอบด้วย CAST(... AS CHAR(n)) กัน "Illegal mix of collations"
--   5. ไม่มีข้อมูล = NULL  ห้ามใส่ค่าสมมติ (เช่น 0 นาที, ระดับ 5)
--
-- จุดที่ รพ. ต้องดู / ปรับ มีคำว่า [ปรับได้] กำกับ
--   ก่อนปรับ ให้รัน sql/er/table-check/check_er_tables_mysql.sql แล้วดูข้อที่อ้างไว้
--
-- ชนิดของเวลาใน er_regist (table-check ข้อ 1):
--   โครงนี้ถือว่า enter_er_time / triage_datetime / finish_time เป็น DATETIME
--   ถ้า รพ. ไหนเป็น TIME (มีแต่เวลา) ให้ใช้บรรทัดทางเลือกที่เขียนไว้ใต้คอลัมน์นั้น
-- =====================================================================

CREATE OR REPLACE
  ALGORITHM = MERGE
  SQL SECURITY INVOKER
VIEW dhs_er_visit_v1 AS
SELECT
    -- 1. เลข visit (ใช้ภายใน รพ. เท่านั้น ไม่ส่งออก)
    e.vn                                                AS vn,

    -- 2. วันที่เข้า ER (agent กรอง WHERE vstdate = :d ต้องมี index er_regist.vstdate)
    e.vstdate                                           AS vstdate,

    -- 3. เข้า ER  [ปรับได้]
    --    ไม่มี enter_er_time ใช้เวลาเปิด visit แทน
    --    ถ้า enter_er_time เป็น TIME:  TIMESTAMP(e.vstdate, e.enter_er_time)
    COALESCE(e.enter_er_time,
             TIMESTAMP(o.vstdate, o.vsttime))           AS arrive_at,

    -- 4. ระดับคัดแยก 1-5, ไม่ได้ลงระดับ = NULL  [ปรับได้] (table-check ข้อ 2-3)
    --    ใช้ er_emergency_level_id ก่อน ถ้าว่างแปลงจาก er_emergency_type
    --    ตารางแปลงด้านล่างมาจากคิวรี่ One ER ยกเว้น 3 -> 5 ที่ สสจ. เดา ให้เทียบกับตาราง er_emergency_type ของ รพ.
    --    ห้ามมี ELSE 5  (คนไม่ได้ลงระดับต้องเป็น NULL)
    COALESCE(
      CASE WHEN e.er_emergency_level_id BETWEEN 1 AND 5 THEN e.er_emergency_level_id END,
      CASE e.er_emergency_type
           WHEN 5 THEN 1
           WHEN 1 THEN 2
           WHEN 2 THEN 3
           WHEN 4 THEN 4
           WHEN 3 THEN 5
      END)                                              AS triage_level,

    -- 5. คัดแยก  [ปรับได้] (table-check ข้อ 5)
    --    ไม่มี triage_datetime แต่มี time_to_triage_second > 0 ใช้ เข้า ER + วินาทีนั้น
    --    ห้ามใช้ opdscreen (เวลาซักประวัติ OPD ไม่ใช่เวลาคัดแยก ER)
    --    ถ้าเป็น TIME:  TIMESTAMP(e.vstdate, e.triage_datetime)
    COALESCE(
      e.triage_datetime,
      CASE WHEN e.time_to_triage_second > 0
           THEN e.enter_er_time + INTERVAL e.time_to_triage_second SECOND END
    )                                                   AS triage_at,

    -- 6. แพทย์เริ่มรักษา  [ปรับได้] (table-check ข้อ 7)  ยังไม่รู้แหล่ง ใส่ NULL ไว้
    --    ตัวอย่าง ถ้า ER กดปุ่มจับเวลา (เปลี่ยน 'ER-DOCTOR' เป็นรหัสจริงของ รพ.):
    --      (SELECT MIN(s.service_begin_datetime) FROM ovst_service_time s
    --        WHERE s.vn = e.vn AND s.ovst_service_time_type_code = 'ER-DOCTOR')
    --    หรือเวลาลงชื่อแพทย์ครั้งแรก:
    --      (SELECT MIN(d.sign_datetime) FROM ovst_doctor_sign d WHERE d.vn = e.vn)
    CAST(NULL AS DATETIME)                              AS doctor_begin_at,

    -- 7-8. Lab  [ปรับได้] (table-check ข้อ 6)  ยังไม่ยืนยันตาราง/คอลัมน์ ใส่ NULL ไว้
    --    ใช้แหล่งเดียวกับ lab_order_at / lab_report_at ของ view OPD
    --    สั่งครั้งแรก = MIN(...) ผลออกครบ = MAX(...) ผูกด้วย vn
    --    ถ้าผล Lab ของเคส admit ย้ายไปผูกกับ an ให้หาจากทั้ง e.vn และ an ของ ipt
    CAST(NULL AS DATETIME)                              AS lab_order_at,
    CAST(NULL AS DATETIME)                              AS lab_report_at,

    -- 9. จ่ายยาเสร็จ  [ปรับได้] (table-check ข้อ 7)  ไม่มีก็ปล่อย NULL ไม่กระทบเกณฑ์
    --      (SELECT MAX(s.service_end_datetime) FROM ovst_service_time s
    --        WHERE s.vn = e.vn AND s.ovst_service_time_type_code = 'ER-RX')
    CAST(NULL AS DATETIME)                              AS rx_end_at,

    -- 10. ออกจาก ER  [ปรับได้] (table-check ข้อ 1, 5)
    --    ถ้า finish_time เป็น TIME (ต้องเผื่อข้ามเที่ยงคืน):
    --      CASE WHEN e.finish_time IS NULL THEN NULL
    --           WHEN e.finish_time >= TIME(e.enter_er_time) THEN TIMESTAMP(e.vstdate, e.finish_time)
    --           ELSE TIMESTAMP(e.vstdate + INTERVAL 1 DAY, e.finish_time) END
    e.finish_time                                       AS er_end_at,

    -- 11. ผลการจำหน่าย  [ปรับได้] (table-check ข้อ 4)
    --    ค่าที่ใช้ได้: home / admit / refer / death / other  ยังไม่จำหน่าย = NULL
    --    ใส่รหัส er_dch_type ของ รพ. ให้ครบ (3 = admit มาจากคิวรี่ One ER ที่เหลือต้องเติม)
    --    มีแถวใน ipt ที่ vn เดียวกัน ถือเป็น admit เสมอ
    CAST(CASE
      WHEN EXISTS (SELECT 1 FROM ipt i WHERE i.vn = e.vn) THEN 'admit'
      WHEN e.er_dch_type IS NULL                          THEN NULL
      WHEN e.er_dch_type = 3                              THEN 'admit'
      -- WHEN e.er_dch_type = ? THEN 'home'
      -- WHEN e.er_dch_type = ? THEN 'refer'
      -- WHEN e.er_dch_type = ? THEN 'death'
      ELSE 'other'
    END AS CHAR(10))                                    AS disposition,

    -- 12. รับไว้เป็นผู้ป่วยใน (เวลาออก AN)
    (SELECT MIN(TIMESTAMP(i.regdate, i.regtime)) FROM ipt i
      WHERE i.vn = e.vn)                                AS admit_at,

    -- 13. มีการกดปุ่มจับเวลาอย่างน้อย 1 จุด (ใช้ดูความครบของข้อมูล)  [ปรับได้]
    --    ถ้า ER มีรหัสปุ่มของตัวเอง ให้กรองเฉพาะรหัส ER เช่น AND s.ovst_service_time_type_code LIKE 'ER-%'
    --    ถ้า ER ไม่ใช้ปุ่มเลย ใส่ 0
    CASE WHEN EXISTS (SELECT 1 FROM ovst_service_time s WHERE s.vn = e.vn)
         THEN 1 ELSE 0 END                              AS has_timer
FROM er_regist e
LEFT JOIN ovst o ON o.vn = e.vn;

-- ---------------------------------------------------------------------
-- ตรวจหลังสร้าง (เปลี่ยนวันที่ได้)  3 ตัวแรกต้องเท่ากัน และ level_total ต้องเท่ากับ view_rows
-- ---------------------------------------------------------------------
-- SELECT
--   (SELECT COUNT(*)           FROM dhs_er_visit_v1 WHERE vstdate = CURDATE() - INTERVAL 1 DAY) AS view_rows,
--   (SELECT COUNT(DISTINCT vn) FROM dhs_er_visit_v1 WHERE vstdate = CURDATE() - INTERVAL 1 DAY) AS view_distinct_vn,
--   (SELECT COUNT(*)           FROM er_regist       WHERE vstdate = CURDATE() - INTERVAL 1 DAY) AS er_regist_rows,
--   (SELECT SUM(triage_level IS NOT NULL) + SUM(triage_level IS NULL)
--                              FROM dhs_er_visit_v1 WHERE vstdate = CURDATE() - INTERVAL 1 DAY) AS level_total;
