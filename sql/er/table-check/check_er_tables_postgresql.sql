-- ============================================================================
-- ตรวจตาราง ER ก่อนทำ view dhs_er_visit_v1  (HOSxP XE PostgreSQL)
-- อ่านอย่างเดียว ไม่แก้ข้อมูล · รันทีละข้อ (ข้อไหน error ให้จดข้อความ error มาด้วย แล้วข้ามไปข้อต่อไป)
-- ส่งผลทุกข้อกลับ สสจ. (ภาพหน้าจอหรือ export ก็ได้) · ไม่มีข้อมูลรายคน ยกเว้นข้อ 6 ที่มีแค่ vn / an
-- ============================================================================

-- ข้อ 1: ชนิดคอลัมน์ของ er_regist (ดูว่าเวลาเป็น timestamp หรือ time)
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'er_regist'
ORDER BY ordinal_position;

-- ข้อ 2: ตารางรหัสระดับความรุนแรง (เทียบว่าทุก รพ. เหมือนกันไหม)
SELECT * FROM er_emergency_type;
SELECT * FROM er_emergency_level;

-- ข้อ 3: ระดับความรุนแรงที่ลงจริง 30 วันล่าสุด (แถวที่เป็น NULL ทั้งคู่ = ไม่ได้ลงระดับ)
SELECT er_emergency_type, er_emergency_level_id, COUNT(*) AS n
FROM er_regist
WHERE vstdate >= CURRENT_DATE - 30
GROUP BY er_emergency_type, er_emergency_level_id
ORDER BY n DESC;

-- ข้อ 4: ประเภทการจำหน่ายออกจาก ER (หาว่าเลขไหนคือ Admit / Refer / กลับบ้าน / เสียชีวิต)
SELECT * FROM er_dch_type;
SELECT e.er_dch_type, COUNT(*) AS n, COUNT(i.an) AS has_ipt
FROM er_regist e
LEFT JOIN ipt i ON i.vn = e.vn
WHERE e.vstdate >= CURRENT_DATE - 30
GROUP BY e.er_dch_type
ORDER BY n DESC;

-- ข้อ 5: ความครบของจุดเวลา 30 วันล่าสุด
SELECT COUNT(*)                     AS er_visits,
       COUNT(enter_er_time)         AS has_enter_er_time,
       COUNT(triage_datetime)       AS has_triage_datetime,
       COUNT(*) FILTER (WHERE time_to_triage_second > 0) AS has_time_to_triage,
       COUNT(finish_time)           AS has_finish_time
FROM er_regist
WHERE vstdate >= CURRENT_DATE - 30;

-- ข้อ 6: Lab ของเคส ER ที่ Admit ผูกกับ vn เดิม หรือย้ายไปผูกกับ an
SELECT e.vn, i.an,
       (SELECT COUNT(*) FROM lab_head l WHERE l.vn = e.vn) AS lab_by_vn,
       (SELECT COUNT(*) FROM lab_head l WHERE l.vn = i.an) AS lab_by_an
FROM er_regist e
JOIN ipt i ON i.vn = e.vn
WHERE e.vstdate >= CURRENT_DATE - 7
LIMIT 20;

-- ข้อ 7: ปุ่มจับเวลาที่กดกับ visit ER 30 วันล่าสุด
SELECT t.ovst_service_time_type_code, COUNT(*) AS n,
       COUNT(t.service_begin_datetime) AS has_begin,
       COUNT(t.service_end_datetime)   AS has_end
FROM ovst_service_time t
JOIN er_regist e ON e.vn = t.vn
WHERE e.vstdate >= CURRENT_DATE - 30
GROUP BY t.ovst_service_time_type_code
ORDER BY n DESC;

-- ข้อ 8: index ที่ view ER ต้องใช้
SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE tablename IN ('er_regist', 'ipt', 'lab_head', 'ovst_service_time')
ORDER BY tablename, indexname;

-- ข้อ 9: รุ่นฐานข้อมูล
SELECT version() AS db_version;
