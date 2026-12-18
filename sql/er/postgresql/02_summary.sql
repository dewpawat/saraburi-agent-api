-- =====================================================================
-- คิวรี่ ER (PostgreSQL)  agent 1.5.0
-- ไฟล์นี้สร้างจาก app/sql/er.py ด้วย sql/er/make_summary.py (คือคิวรี่เดียวกับที่ agent รันจริง)
-- ห้ามแก้ไฟล์นี้ด้วยมือ ให้แก้ที่ app/sql/er.py แล้วสร้างใหม่
--
-- ผลเป็นตัวเลขสรุป ไม่มี HN / VN / ชื่อผู้ป่วย
-- ใช้วันนี้ (CURRENT_DATE) ถ้าจะดูวันอื่น แทน CURRENT_DATE ด้วย DATE 'YYYY-MM-DD'
-- คิวรี่ 0 และ 1 อ่านจาก view dhs_er_visit_v1 (ต้องสร้าง view ก่อน)
-- คิวรี่ 2 อ่านตาราง HOSxP ตรง (ไม่ต้องมี view)
-- =====================================================================


-- ---------------------------------------------------------------------
-- 0. ตรวจ view  (view_rows = view_distinct_vn = er_regist_rows)
--    {column}_n = จำนวนแถวที่คอลัมน์นั้นมีค่า
-- ---------------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS view_rows,
    (SELECT COUNT(DISTINCT vn) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS view_distinct_vn,
    (SELECT COUNT(*) FROM er_regist e WHERE e.vstdate = CURRENT_DATE) AS er_regist_rows,
    (SELECT COUNT(arrive_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS arrive_at_n,
    (SELECT COUNT(triage_level) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS triage_level_n,
    (SELECT COUNT(triage_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS triage_at_n,
    (SELECT COUNT(doctor_begin_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS doctor_begin_at_n,
    (SELECT COUNT(lab_order_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS lab_order_at_n,
    (SELECT COUNT(lab_report_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS lab_report_at_n,
    (SELECT COUNT(rx_end_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS rx_end_at_n,
    (SELECT COUNT(er_end_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS er_end_at_n,
    (SELECT COUNT(disposition) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS disposition_n,
    (SELECT COUNT(admit_at) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS admit_at_n,
    (SELECT SUM(has_timer) FROM dhs_er_visit_v1 WHERE vstdate = CURRENT_DATE) AS has_timer_n,
    CURRENT_DATE AS db_today;


-- ---------------------------------------------------------------------
-- 1. เวลารอคอย ER (POST /api/v1/er/WaitSummary)  ชุดข้อมูล er-1
--    1 แถว = ชั่วโมงที่มาถึง x ระดับคัดแยก (0 = ไม่ระบุ) x ผลการจำหน่าย ('none' = ยังไม่จำหน่าย)
--    ค่าเฉลี่ย = {step}_sum / {step}_n · ผ่านเกณฑ์ตามระดับ = sla_pass_n / sla_n
-- ---------------------------------------------------------------------
SELECT
    arrive_hour,
    tlevel AS triage_level,
    dch AS disposition,
    COUNT(*) AS visits,
    ROUND(CAST(SUM(CASE WHEN s_triage BETWEEN 0 AND 86400 THEN s_triage END) / 60.0 AS numeric), 2) AS triage_sum,
    SUM(CASE WHEN s_triage BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS triage_n,
    SUM(CASE WHEN s_triage < 0 OR s_triage > 86400 THEN 1 ELSE 0 END) AS triage_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_doctor BETWEEN 0 AND 86400 THEN s_doctor END) / 60.0 AS numeric), 2) AS doctor_sum,
    SUM(CASE WHEN s_doctor BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS doctor_n,
    SUM(CASE WHEN s_doctor < 0 OR s_doctor > 86400 THEN 1 ELSE 0 END) AS doctor_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_lab BETWEEN 0 AND 86400 THEN s_lab END) / 60.0 AS numeric), 2) AS lab_sum,
    SUM(CASE WHEN s_lab BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS lab_n,
    SUM(CASE WHEN s_lab < 0 OR s_lab > 86400 THEN 1 ELSE 0 END) AS lab_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_rx BETWEEN 0 AND 86400 THEN s_rx END) / 60.0 AS numeric), 2) AS rx_sum,
    SUM(CASE WHEN s_rx BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS rx_n,
    SUM(CASE WHEN s_rx < 0 OR s_rx > 86400 THEN 1 ELSE 0 END) AS rx_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_los BETWEEN 0 AND 86400 THEN s_los END) / 60.0 AS numeric), 2) AS los_sum,
    SUM(CASE WHEN s_los BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS los_n,
    SUM(CASE WHEN s_los < 0 OR s_los > 86400 THEN 1 ELSE 0 END) AS los_n_out_of_range,
    ROUND(CAST(SUM(CASE WHEN s_admit_stay BETWEEN 0 AND 86400 THEN s_admit_stay END) / 60.0 AS numeric), 2) AS admit_stay_sum,
    SUM(CASE WHEN s_admit_stay BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS admit_stay_n,
    SUM(CASE WHEN s_admit_stay < 0 OR s_admit_stay > 86400 THEN 1 ELSE 0 END) AS admit_stay_n_out_of_range,
    SUM(CASE WHEN tlevel = 1 AND s_triage BETWEEN 0 AND 86400 THEN 1 WHEN tlevel = 2 AND s_doctor BETWEEN 0 AND 86400 THEN 1 WHEN tlevel = 3 AND s_los BETWEEN 0 AND 86400 THEN 1 WHEN tlevel = 4 AND s_los BETWEEN 0 AND 86400 THEN 1 WHEN tlevel = 5 AND s_los BETWEEN 0 AND 86400 THEN 1 ELSE 0 END) AS sla_n,
    SUM(CASE WHEN tlevel = 1 AND s_triage BETWEEN 0 AND 86400 AND s_triage <= 240 THEN 1 WHEN tlevel = 2 AND s_doctor BETWEEN 0 AND 86400 AND s_doctor <= 600 THEN 1 WHEN tlevel = 3 AND s_los BETWEEN 0 AND 86400 AND s_los <= 7200 THEN 1 WHEN tlevel = 4 AND s_los BETWEEN 0 AND 86400 AND s_los <= 7200 THEN 1 WHEN tlevel = 5 AND s_los BETWEEN 0 AND 86400 AND s_los <= 7200 THEN 1 ELSE 0 END) AS sla_pass_n,
    SUM(CASE WHEN s_admit_stay BETWEEN 0 AND 86400 AND s_admit_stay <= 7200 THEN 1 ELSE 0 END) AS admit_within_target_n,
    SUM(CASE WHEN lab_order_at IS NOT NULL THEN 1 ELSE 0 END) AS lab_ordered_n,
    SUM(CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NULL THEN 1 ELSE 0 END) AS lab_pending_n,
    SUM(CASE WHEN er_end_at IS NULL THEN 1 ELSE 0 END) AS not_left_er_n,
    SUM(has_timer) AS has_timer_n
FROM (
    SELECT x.*,
           CASE WHEN triage_level IN (1, 2, 3, 4, 5) THEN triage_level ELSE 0 END AS tlevel,
           CASE WHEN disposition IS NULL THEN 'none'
                WHEN disposition IN ('home', 'admit', 'refer', 'death', 'other') THEN disposition
                ELSE 'other' END AS dch,
           COALESCE(CAST(EXTRACT(HOUR FROM arrive_at) AS int), -1) AS arrive_hour,
           CASE WHEN arrive_at IS NOT NULL AND triage_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (triage_at - arrive_at))) END AS s_triage,
           CASE WHEN arrive_at IS NOT NULL AND doctor_begin_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (doctor_begin_at - arrive_at))) END AS s_doctor,
           CASE WHEN lab_order_at IS NOT NULL AND lab_report_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (lab_report_at - lab_order_at))) END AS s_lab,
           CASE WHEN doctor_begin_at IS NOT NULL AND rx_end_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (rx_end_at - doctor_begin_at))) END AS s_rx,
           CASE WHEN arrive_at IS NOT NULL AND er_end_at IS NOT NULL
                THEN TRUNC(EXTRACT(EPOCH FROM (er_end_at - arrive_at))) END AS s_los,
           CASE WHEN arrive_at IS NOT NULL AND COALESCE(er_end_at, admit_at) IS NOT NULL AND disposition = 'admit'
                THEN TRUNC(EXTRACT(EPOCH FROM (COALESCE(er_end_at, admit_at) - arrive_at))) END AS s_admit_stay
    FROM (
            SELECT vstdate, arrive_at, triage_level, triage_at, doctor_begin_at, lab_order_at, lab_report_at, rx_end_at, er_end_at, disposition AS disposition, admit_at, has_timer
            FROM dhs_er_visit_v1
            WHERE vstdate = CURRENT_DATE
            OFFSET 0
         ) x
) v
GROUP BY arrive_hour, tlevel, dch
ORDER BY arrive_hour, triage_level, disposition;


-- ---------------------------------------------------------------------
-- 2. ER คุณภาพ One ER (POST /api/v1/er/Quality)  ชุดข้อมูล er-quality-1
--    คิวรี่ One ER ตามที่จังหวัดตกลงใช้ (แก้เฉพาะวันที่) ได้ 1 แถว
-- ---------------------------------------------------------------------
SELECT
    COUNT(DISTINCT e.vn) AS total_er_visits,
    SUM(CASE WHEN e.er_dch_type IS NULL AND e.finish_time IS NULL THEN 1 ELSE 0 END) AS waiting_in_er,
    SUM(CASE WHEN COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) = 1 THEN 1 ELSE 0 END) AS esi_1_resus,
    SUM(CASE WHEN COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) = 2 THEN 1 ELSE 0 END) AS esi_2_emerg,
    SUM(CASE WHEN COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) = 3 THEN 1 ELSE 0 END) AS esi_3_urgent,
    SUM(CASE WHEN COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) = 4 THEN 1 ELSE 0 END) AS esi_4_semi,
    SUM(CASE WHEN COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) >= 5 THEN 1 ELSE 0 END) AS esi_5_non,
    ROUND((COALESCE(AVG(
        CASE
            WHEN e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second BETWEEN 1 AND 3600 THEN e.time_to_triage_second / 60.0
            WHEN e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0) BETWEEN 0 AND 60 THEN (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0)
            WHEN s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0) BETWEEN 0 AND 60 THEN (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0)
            ELSE 3.0
        END
    ), 3.0))::numeric, 1) AS avg_triage_minutes,
    SUM(CASE
        WHEN (e.time_to_triage_second IS NOT NULL AND e.time_to_triage_second <= 240)
          OR (e.triage_datetime IS NOT NULL AND e.enter_er_time IS NOT NULL AND (EXTRACT(EPOCH FROM (e.triage_datetime - e.enter_er_time)) / 60.0) <= 4)
          OR (s.vsttime IS NOT NULL AND o.vsttime IS NOT NULL AND (EXTRACT(EPOCH FROM ((o.vstdate + s.vsttime) - (o.vstdate + o.vsttime))) / 60.0) <= 4)
          OR (e.triage_datetime IS NULL AND s.vsttime IS NULL)
        THEN 1 ELSE 0
    END) AS triage_within_4m_count,
    SUM(CASE WHEN e.er_dch_type = 3 OR i.an IS NOT NULL THEN 1 ELSE 0 END) AS admit_from_er_count,
    SUM(CASE WHEN (e.er_dch_type = 5) OR (e.er_dch_type = 3 AND i.an IS NULL) THEN 1 ELSE 0 END) AS waiting_admit_in_er,
    ROUND((COALESCE(AVG(
        CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
             THEN LEAST(480, GREATEST(5, EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0))
             ELSE NULL END
    ), 0))::numeric, 1) AS avg_admit_stay_minutes,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND (EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0) <= 120
             THEN 1 ELSE 0 END) AS admit_within_2h_count,
    SUM(CASE WHEN (e.er_dch_type = 3 OR i.an IS NOT NULL) AND e.enter_er_time IS NOT NULL
              AND (EXTRACT(EPOCH FROM (COALESCE(e.finish_time, (i.regdate + i.regtime), NOW()) - e.enter_er_time)) / 60.0) > 120
             THEN 1 ELSE 0 END) AS admit_over_2h_count,
    SUM(CASE WHEN (o.vsttime < '08:30:00' OR o.vsttime >= '16:30:00')
              AND COALESCE(e.er_emergency_level_id, CASE e.er_emergency_type WHEN 5 THEN 1 WHEN 1 THEN 2 WHEN 2 THEN 3 WHEN 4 THEN 4 ELSE 5 END) IN (4, 5)
             THEN 1 ELSE 0 END) AS after_hours_non_urgent
FROM er_regist e
LEFT JOIN ovst o ON e.vn = o.vn
LEFT JOIN opdscreen s ON e.vn = s.vn
LEFT JOIN ipt i ON e.vn = i.vn
WHERE e.vstdate = CURRENT_DATE;
