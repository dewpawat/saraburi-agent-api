-- =====================================================================
-- คิวรี่สรุป OPD จาก view กลาง (PostgreSQL)  รุ่น opd-2
-- ไฟล์นี้สร้างจาก app/sql/opd.py ด้วย sql/opd/make_summary.py (คิวรี่ 1 และ 2 คือคิวรี่เดียวกับที่ agent รันจริง)
-- ห้ามแก้ไฟล์นี้ด้วยมือ ให้แก้ที่ app/sql/opd.py แล้วสร้างใหม่
--
-- อ่านจาก dhs_opd_visit_v1 อย่างเดียว ผลเป็นตัวเลขสรุป ไม่มี HN / VN / ชื่อผู้ป่วย
-- ใช้วันนี้ (CURRENT_DATE) ถ้าจะดูวันอื่น แทน CURRENT_DATE ด้วย DATE 'YYYY-MM-DD'
-- (ยกเว้นคิวรี่ 2 สถานะ ซึ่งใช้ได้กับวันนี้เท่านั้น)
-- ขอให้จดเวลาที่ใช้รันของคิวรี่ 2 ด้วย (agent จะเรียกทุก 5 นาที)
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. ตรวจ view  (view_rows = view_distinct_vn = ovst_opd_rows)
-- ---------------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM dhs_opd_visit_v1 WHERE vstdate = CURRENT_DATE) AS view_rows,
    (SELECT COUNT(DISTINCT vn) FROM dhs_opd_visit_v1 WHERE vstdate = CURRENT_DATE) AS view_distinct_vn,
    (SELECT COUNT(*) FROM ovst o
      WHERE o.vstdate = CURRENT_DATE
        AND NOT EXISTS (SELECT 1 FROM er_regist e WHERE e.vn = o.vn)) AS ovst_opd_rows,
    CURRENT_DATE AS db_today;


-- ---------------------------------------------------------------------
-- 1. เวลารอคอย (POST /api/v1/opd/WaitSummary)
--    1 แถว = ชั่วโมง x ช่วงเวลา x ทางเดิน x ห้อง x แผนก
--    ระดับ รพ. / ห้อง / แผนก / รายชั่วโมง ได้จากการ SUM แถวเหล่านี้
--    ค่าเฉลี่ย = {step}_sum / {step}_n
-- ---------------------------------------------------------------------
SELECT
    arrive_hour,
    period,
    path AS visit_path,
    CASE WHEN is_appointment = 1 THEN 1 ELSE 0 END AS is_appointment,
    COALESCE(NULLIF(TRIM(main_dep), ''), 'UNK') AS main_dep,
    MAX(main_dep_name) AS main_dep_name,
    COALESCE(NULLIF(TRIM(spclty), ''), 'UNK') AS spclty,
    MAX(spclty_name) AS spclty_name,
    COUNT(*) AS visits,
    SUM(CASE WHEN is_cancelled = 1 THEN 1 ELSE 0 END) AS visits_cancelled,
    SUM(CASE WHEN is_appointment = 1 THEN 1 ELSE 0 END) AS visits_appointment,
    ROUND(CAST(SUM(CASE WHEN s_wait_screen BETWEEN 0 AND 43200 THEN s_wait_screen END) / 60.0 AS numeric), 2) AS wait_screen_sum,
    SUM(CASE WHEN s_wait_screen BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_screen_n,
    SUM(CASE WHEN s_wait_screen < 0 OR s_wait_screen > 43200 THEN 1 ELSE 0 END) AS wait_screen_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_screen BETWEEN 0 AND 43200 THEN s_screen END) / 60.0 AS numeric), 2) AS screen_sum,
    SUM(CASE WHEN s_screen BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS screen_n,
    SUM(CASE WHEN s_screen < 0 OR s_screen > 43200 THEN 1 ELSE 0 END) AS screen_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_wait_doctor BETWEEN 0 AND 43200 THEN s_wait_doctor END) / 60.0 AS numeric), 2) AS wait_doctor_sum,
    SUM(CASE WHEN s_wait_doctor BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_doctor_n,
    SUM(CASE WHEN s_wait_doctor < 0 OR s_wait_doctor > 43200 THEN 1 ELSE 0 END) AS wait_doctor_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_doctor BETWEEN 0 AND 43200 THEN s_doctor END) / 60.0 AS numeric), 2) AS doctor_sum,
    SUM(CASE WHEN s_doctor BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS doctor_n,
    SUM(CASE WHEN s_doctor < 0 OR s_doctor > 43200 THEN 1 ELSE 0 END) AS doctor_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_wait_rx BETWEEN 0 AND 43200 THEN s_wait_rx END) / 60.0 AS numeric), 2) AS wait_rx_sum,
    SUM(CASE WHEN s_wait_rx BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_rx_n,
    SUM(CASE WHEN s_wait_rx < 0 OR s_wait_rx > 43200 THEN 1 ELSE 0 END) AS wait_rx_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_lab BETWEEN 0 AND 43200 THEN s_lab END) / 60.0 AS numeric), 2) AS lab_sum,
    SUM(CASE WHEN s_lab BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS lab_n,
    SUM(CASE WHEN s_lab < 0 OR s_lab > 43200 THEN 1 ELSE 0 END) AS lab_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_total BETWEEN 0 AND 43200 THEN s_total END) / 60.0 AS numeric), 2) AS total_sum,
    SUM(CASE WHEN s_total BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS total_n,
    SUM(CASE WHEN s_total < 0 OR s_total > 43200 THEN 1 ELSE 0 END) AS total_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_total_complete BETWEEN 0 AND 43200 AND s_wait_screen BETWEEN 0 AND 43200 AND s_screen BETWEEN 0 AND 43200 AND s_wait_doctor BETWEEN 0 AND 43200 AND s_doctor BETWEEN 0 AND 43200 AND s_wait_rx BETWEEN 0 AND 43200 THEN s_total_complete END) / 60.0 AS numeric), 2) AS total_complete_sum,
    SUM(CASE WHEN s_total_complete BETWEEN 0 AND 43200 AND s_wait_screen BETWEEN 0 AND 43200 AND s_screen BETWEEN 0 AND 43200 AND s_wait_doctor BETWEEN 0 AND 43200 AND s_doctor BETWEEN 0 AND 43200 AND s_wait_rx BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS total_complete_n,
    SUM(CASE WHEN s_total_complete < 0 OR s_total_complete > 43200 THEN 1 ELSE 0 END) AS total_complete_n_out_of_range,
    SUM(CASE WHEN doctor_time_source = 'sign' THEN 1 ELSE 0 END) AS doctor_from_sign_n
FROM (
    SELECT x.*,
           CASE WHEN doctor_begin_at IS NOT NULL THEN 'exam'
                ELSE COALESCE(visit_path, 'unknown') END AS path,
           CASE WHEN arrive_at IS NULL THEN 'unknown'
                WHEN CAST(arrive_at AS time) < TIME '12:00' THEN 'morning'
                WHEN CAST(arrive_at AS time) < TIME '16:30' THEN 'afternoon'
                ELSE 'off_hours' END AS period,
           COALESCE(CAST(EXTRACT(HOUR FROM arrive_at) AS int), -1) AS arrive_hour,
           CASE WHEN is_cancelled = 1 THEN 'cancelled'
                WHEN rx_end_at IS NOT NULL OR finance_end_at IS NOT NULL THEN 'completed'
                WHEN doctor_end_at IS NOT NULL THEN 'waiting_rx'
                WHEN doctor_begin_at IS NOT NULL THEN 'in_exam'
                WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 'waiting_lab'
                WHEN screen_end_at IS NOT NULL THEN 'waiting_doctor'
                WHEN screen_begin_at IS NOT NULL THEN 'in_screen'
                ELSE 'waiting_screen' END AS status,
           CASE WHEN arrive_at IS NOT NULL AND screen_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_begin_at - arrive_at))) END AS s_wait_screen,
           CASE WHEN screen_begin_at IS NOT NULL AND screen_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_end_at - screen_begin_at))) END AS s_screen,
           CASE WHEN screen_end_at IS NOT NULL AND doctor_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_begin_at - screen_end_at))) END AS s_wait_doctor,
           CASE WHEN doctor_begin_at IS NOT NULL AND doctor_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam') AND doctor_time_source = 'timer'
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_end_at - doctor_begin_at))) END AS s_doctor,
           CASE WHEN doctor_end_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - doctor_end_at))) END AS s_wait_rx,
           CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (lab_report_at - lab_order_at))) END AS s_lab,
           CASE WHEN arrive_at IS NOT NULL AND COALESCE(rx_end_at, finance_end_at) IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (COALESCE(rx_end_at, finance_end_at) - arrive_at))) END AS s_total,
           CASE WHEN arrive_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - arrive_at))) END AS s_total_complete
    FROM (
            SELECT vstdate, arrive_at, main_dep, main_dep_name, spclty, spclty_name, visit_path AS visit_path, is_appointment, is_cancelled, screen_begin_at, screen_end_at, lab_order_at, lab_report_at, doctor_begin_at, doctor_end_at, rx_end_at, finance_end_at, doctor_code, doctor_time_source AS doctor_time_source, has_timer
            FROM dhs_opd_visit_v1
            WHERE vstdate = CURRENT_DATE
            OFFSET 0
         ) x
) v
GROUP BY arrive_hour, period, path, CASE WHEN is_appointment = 1 THEN 1 ELSE 0 END, COALESCE(NULLIF(TRIM(main_dep), ''), 'UNK'), COALESCE(NULLIF(TRIM(spclty), ''), 'UNK')
ORDER BY arrive_hour, period, visit_path, is_appointment, main_dep, spclty;


-- ---------------------------------------------------------------------
-- 1 (ตรวจ). ระดับ รพ. แยกช่วงเวลา  แถวที่ period ว่าง = ทั้งวัน
-- ---------------------------------------------------------------------
SELECT
    period,
    COUNT(*) AS visits,
    ROUND(CAST(SUM(CASE WHEN s_wait_screen BETWEEN 0 AND 43200 THEN s_wait_screen END) / 60.0 AS numeric), 2) AS wait_screen_sum,
    SUM(CASE WHEN s_wait_screen BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_screen_n,
    SUM(CASE WHEN s_wait_screen < 0 OR s_wait_screen > 43200 THEN 1 ELSE 0 END) AS wait_screen_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_screen BETWEEN 0 AND 43200 THEN s_screen END) / 60.0 AS numeric), 2) AS screen_sum,
    SUM(CASE WHEN s_screen BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS screen_n,
    SUM(CASE WHEN s_screen < 0 OR s_screen > 43200 THEN 1 ELSE 0 END) AS screen_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_wait_doctor BETWEEN 0 AND 43200 THEN s_wait_doctor END) / 60.0 AS numeric), 2) AS wait_doctor_sum,
    SUM(CASE WHEN s_wait_doctor BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_doctor_n,
    SUM(CASE WHEN s_wait_doctor < 0 OR s_wait_doctor > 43200 THEN 1 ELSE 0 END) AS wait_doctor_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_doctor BETWEEN 0 AND 43200 THEN s_doctor END) / 60.0 AS numeric), 2) AS doctor_sum,
    SUM(CASE WHEN s_doctor BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS doctor_n,
    SUM(CASE WHEN s_doctor < 0 OR s_doctor > 43200 THEN 1 ELSE 0 END) AS doctor_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_wait_rx BETWEEN 0 AND 43200 THEN s_wait_rx END) / 60.0 AS numeric), 2) AS wait_rx_sum,
    SUM(CASE WHEN s_wait_rx BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS wait_rx_n,
    SUM(CASE WHEN s_wait_rx < 0 OR s_wait_rx > 43200 THEN 1 ELSE 0 END) AS wait_rx_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_lab BETWEEN 0 AND 43200 THEN s_lab END) / 60.0 AS numeric), 2) AS lab_sum,
    SUM(CASE WHEN s_lab BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS lab_n,
    SUM(CASE WHEN s_lab < 0 OR s_lab > 43200 THEN 1 ELSE 0 END) AS lab_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_total BETWEEN 0 AND 43200 THEN s_total END) / 60.0 AS numeric), 2) AS total_sum,
    SUM(CASE WHEN s_total BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS total_n,
    SUM(CASE WHEN s_total < 0 OR s_total > 43200 THEN 1 ELSE 0 END) AS total_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_total_complete BETWEEN 0 AND 43200 AND s_wait_screen BETWEEN 0 AND 43200 AND s_screen BETWEEN 0 AND 43200 AND s_wait_doctor BETWEEN 0 AND 43200 AND s_doctor BETWEEN 0 AND 43200 AND s_wait_rx BETWEEN 0 AND 43200 THEN s_total_complete END) / 60.0 AS numeric), 2) AS total_complete_sum,
    SUM(CASE WHEN s_total_complete BETWEEN 0 AND 43200 AND s_wait_screen BETWEEN 0 AND 43200 AND s_screen BETWEEN 0 AND 43200 AND s_wait_doctor BETWEEN 0 AND 43200 AND s_doctor BETWEEN 0 AND 43200 AND s_wait_rx BETWEEN 0 AND 43200 THEN 1 ELSE 0 END) AS total_complete_n,
    SUM(CASE WHEN s_total_complete < 0 OR s_total_complete > 43200 THEN 1 ELSE 0 END) AS total_complete_n_out_of_range,
    SUM(CASE WHEN doctor_time_source = 'sign' THEN 1 ELSE 0 END) AS doctor_from_sign_n
FROM (
    SELECT x.*,
           CASE WHEN doctor_begin_at IS NOT NULL THEN 'exam'
                ELSE COALESCE(visit_path, 'unknown') END AS path,
           CASE WHEN arrive_at IS NULL THEN 'unknown'
                WHEN CAST(arrive_at AS time) < TIME '12:00' THEN 'morning'
                WHEN CAST(arrive_at AS time) < TIME '16:30' THEN 'afternoon'
                ELSE 'off_hours' END AS period,
           COALESCE(CAST(EXTRACT(HOUR FROM arrive_at) AS int), -1) AS arrive_hour,
           CASE WHEN is_cancelled = 1 THEN 'cancelled'
                WHEN rx_end_at IS NOT NULL OR finance_end_at IS NOT NULL THEN 'completed'
                WHEN doctor_end_at IS NOT NULL THEN 'waiting_rx'
                WHEN doctor_begin_at IS NOT NULL THEN 'in_exam'
                WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 'waiting_lab'
                WHEN screen_end_at IS NOT NULL THEN 'waiting_doctor'
                WHEN screen_begin_at IS NOT NULL THEN 'in_screen'
                ELSE 'waiting_screen' END AS status,
           CASE WHEN arrive_at IS NOT NULL AND screen_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_begin_at - arrive_at))) END AS s_wait_screen,
           CASE WHEN screen_begin_at IS NOT NULL AND screen_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_end_at - screen_begin_at))) END AS s_screen,
           CASE WHEN screen_end_at IS NOT NULL AND doctor_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_begin_at - screen_end_at))) END AS s_wait_doctor,
           CASE WHEN doctor_begin_at IS NOT NULL AND doctor_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam') AND doctor_time_source = 'timer'
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_end_at - doctor_begin_at))) END AS s_doctor,
           CASE WHEN doctor_end_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - doctor_end_at))) END AS s_wait_rx,
           CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (lab_report_at - lab_order_at))) END AS s_lab,
           CASE WHEN arrive_at IS NOT NULL AND COALESCE(rx_end_at, finance_end_at) IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (COALESCE(rx_end_at, finance_end_at) - arrive_at))) END AS s_total,
           CASE WHEN arrive_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - arrive_at))) END AS s_total_complete
    FROM (
            SELECT vstdate, arrive_at, main_dep, main_dep_name, spclty, spclty_name, visit_path AS visit_path, is_appointment, is_cancelled, screen_begin_at, screen_end_at, lab_order_at, lab_report_at, doctor_begin_at, doctor_end_at, rx_end_at, finance_end_at, doctor_code, doctor_time_source AS doctor_time_source, has_timer
            FROM dhs_opd_visit_v1
            WHERE vstdate = CURRENT_DATE
            OFFSET 0
         ) x
) v
GROUP BY ROLLUP (period);


-- ---------------------------------------------------------------------
-- 2. สถานะ ณ ขณะนี้ (POST /api/v1/opd/StatusSnapshot)
--    agent รวมแถวของแพทย์คนละคนเข้าด้วยกัน และส่งแค่จำนวนแพทย์ ไม่ส่งรหัสแพทย์
-- ---------------------------------------------------------------------
SELECT
    MAX(vstdate) AS vstdate,
    path AS visit_path,
    COALESCE(NULLIF(TRIM(main_dep), ''), 'UNK') AS main_dep,
    MAX(main_dep_name) AS main_dep_name,
    COALESCE(NULLIF(TRIM(spclty), ''), 'UNK') AS spclty,
    MAX(spclty_name) AS spclty_name,
    doctor_code,
    COUNT(*) AS total,
    SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled,
    SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS completed,
    SUM(CASE WHEN status = 'waiting_rx' THEN 1 ELSE 0 END) AS waiting_rx,
    SUM(CASE WHEN status = 'in_exam' THEN 1 ELSE 0 END) AS in_exam,
    SUM(CASE WHEN status = 'waiting_lab' THEN 1 ELSE 0 END) AS waiting_lab,
    SUM(CASE WHEN status = 'waiting_doctor' THEN 1 ELSE 0 END) AS waiting_doctor,
    SUM(CASE WHEN status = 'in_screen' THEN 1 ELSE 0 END) AS in_screen,
    SUM(CASE WHEN status = 'waiting_screen' THEN 1 ELSE 0 END) AS waiting_screen,
    SUM(has_timer) AS has_timer_n
FROM (
    SELECT x.*,
           CASE WHEN doctor_begin_at IS NOT NULL THEN 'exam'
                ELSE COALESCE(visit_path, 'unknown') END AS path,
           CASE WHEN arrive_at IS NULL THEN 'unknown'
                WHEN CAST(arrive_at AS time) < TIME '12:00' THEN 'morning'
                WHEN CAST(arrive_at AS time) < TIME '16:30' THEN 'afternoon'
                ELSE 'off_hours' END AS period,
           COALESCE(CAST(EXTRACT(HOUR FROM arrive_at) AS int), -1) AS arrive_hour,
           CASE WHEN is_cancelled = 1 THEN 'cancelled'
                WHEN rx_end_at IS NOT NULL OR finance_end_at IS NOT NULL THEN 'completed'
                WHEN doctor_end_at IS NOT NULL THEN 'waiting_rx'
                WHEN doctor_begin_at IS NOT NULL THEN 'in_exam'
                WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 'waiting_lab'
                WHEN screen_end_at IS NOT NULL THEN 'waiting_doctor'
                WHEN screen_begin_at IS NOT NULL THEN 'in_screen'
                ELSE 'waiting_screen' END AS status,
           CASE WHEN arrive_at IS NOT NULL AND screen_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_begin_at - arrive_at))) END AS s_wait_screen,
           CASE WHEN screen_begin_at IS NOT NULL AND screen_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_end_at - screen_begin_at))) END AS s_screen,
           CASE WHEN screen_end_at IS NOT NULL AND doctor_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_begin_at - screen_end_at))) END AS s_wait_doctor,
           CASE WHEN doctor_begin_at IS NOT NULL AND doctor_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam') AND doctor_time_source = 'timer'
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_end_at - doctor_begin_at))) END AS s_doctor,
           CASE WHEN doctor_end_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - doctor_end_at))) END AS s_wait_rx,
           CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (lab_report_at - lab_order_at))) END AS s_lab,
           CASE WHEN arrive_at IS NOT NULL AND COALESCE(rx_end_at, finance_end_at) IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (COALESCE(rx_end_at, finance_end_at) - arrive_at))) END AS s_total,
           CASE WHEN arrive_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - arrive_at))) END AS s_total_complete
    FROM (
            SELECT vstdate, arrive_at, main_dep, main_dep_name, spclty, spclty_name, visit_path AS visit_path, is_appointment, is_cancelled, screen_begin_at, screen_end_at, lab_order_at, lab_report_at, doctor_begin_at, doctor_end_at, rx_end_at, finance_end_at, doctor_code, doctor_time_source AS doctor_time_source, has_timer
            FROM dhs_opd_visit_v1
            WHERE vstdate = CURRENT_DATE
            OFFSET 0
         ) x
) v
GROUP BY path, COALESCE(NULLIF(TRIM(main_dep), ''), 'UNK'), COALESCE(NULLIF(TRIM(spclty), ''), 'UNK'), doctor_code;


-- ---------------------------------------------------------------------
-- 2 (ตรวจ). ระดับ รพ. พร้อม 3 กลุ่ม (ตรวจเสร็จ / รอคิว / ยกเลิก)
--    total = ผลรวม 8 สถานะ = grp_done + grp_waiting + grp_cancelled
-- ---------------------------------------------------------------------
SELECT
    COUNT(*) AS total,
    SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled,
    SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS completed,
    SUM(CASE WHEN status = 'waiting_rx' THEN 1 ELSE 0 END) AS waiting_rx,
    SUM(CASE WHEN status = 'in_exam' THEN 1 ELSE 0 END) AS in_exam,
    SUM(CASE WHEN status = 'waiting_lab' THEN 1 ELSE 0 END) AS waiting_lab,
    SUM(CASE WHEN status = 'waiting_doctor' THEN 1 ELSE 0 END) AS waiting_doctor,
    SUM(CASE WHEN status = 'in_screen' THEN 1 ELSE 0 END) AS in_screen,
    SUM(CASE WHEN status = 'waiting_screen' THEN 1 ELSE 0 END) AS waiting_screen,
    SUM(CASE WHEN status IN ('completed','waiting_rx') THEN 1 ELSE 0 END) AS grp_done,
    SUM(CASE WHEN status IN ('waiting_screen','in_screen','waiting_doctor','waiting_lab','in_exam') THEN 1 ELSE 0 END) AS grp_waiting,
    SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS grp_cancelled,
    COUNT(DISTINCT doctor_code) AS doctors_on_duty,
    SUM(has_timer) AS has_timer_n
FROM (
    SELECT x.*,
           CASE WHEN doctor_begin_at IS NOT NULL THEN 'exam'
                ELSE COALESCE(visit_path, 'unknown') END AS path,
           CASE WHEN arrive_at IS NULL THEN 'unknown'
                WHEN CAST(arrive_at AS time) < TIME '12:00' THEN 'morning'
                WHEN CAST(arrive_at AS time) < TIME '16:30' THEN 'afternoon'
                ELSE 'off_hours' END AS period,
           COALESCE(CAST(EXTRACT(HOUR FROM arrive_at) AS int), -1) AS arrive_hour,
           CASE WHEN is_cancelled = 1 THEN 'cancelled'
                WHEN rx_end_at IS NOT NULL OR finance_end_at IS NOT NULL THEN 'completed'
                WHEN doctor_end_at IS NOT NULL THEN 'waiting_rx'
                WHEN doctor_begin_at IS NOT NULL THEN 'in_exam'
                WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 'waiting_lab'
                WHEN screen_end_at IS NOT NULL THEN 'waiting_doctor'
                WHEN screen_begin_at IS NOT NULL THEN 'in_screen'
                ELSE 'waiting_screen' END AS status,
           CASE WHEN arrive_at IS NOT NULL AND screen_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_begin_at - arrive_at))) END AS s_wait_screen,
           CASE WHEN screen_begin_at IS NOT NULL AND screen_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (screen_end_at - screen_begin_at))) END AS s_screen,
           CASE WHEN screen_end_at IS NOT NULL AND doctor_begin_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_begin_at - screen_end_at))) END AS s_wait_doctor,
           CASE WHEN doctor_begin_at IS NOT NULL AND doctor_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam') AND doctor_time_source = 'timer'
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_end_at - doctor_begin_at))) END AS s_doctor,
           CASE WHEN doctor_end_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - doctor_end_at))) END AS s_wait_rx,
           CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (lab_report_at - lab_order_at))) END AS s_lab,
           CASE WHEN arrive_at IS NOT NULL AND COALESCE(rx_end_at, finance_end_at) IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (COALESCE(rx_end_at, finance_end_at) - arrive_at))) END AS s_total,
           CASE WHEN arrive_at IS NOT NULL AND rx_end_at IS NOT NULL AND (doctor_begin_at IS NOT NULL OR visit_path = 'exam')
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - arrive_at))) END AS s_total_complete
    FROM (
            SELECT vstdate, arrive_at, main_dep, main_dep_name, spclty, spclty_name, visit_path AS visit_path, is_appointment, is_cancelled, screen_begin_at, screen_end_at, lab_order_at, lab_report_at, doctor_begin_at, doctor_end_at, rx_end_at, finance_end_at, doctor_code, doctor_time_source AS doctor_time_source, has_timer
            FROM dhs_opd_visit_v1
            WHERE vstdate = CURRENT_DATE
            OFFSET 0
         ) x
) v;
