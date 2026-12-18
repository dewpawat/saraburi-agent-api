-- ============================================================================
-- ตรวจตาราง ER ก่อนทำ view dhs_er_visit_v1  (HOSxP MySQL / MariaDB)
-- อ่านอย่างเดียว ไม่แก้ข้อมูล · รันทีละข้อ (ข้อไหน error ให้จดข้อความ error มาด้วย แล้วข้ามไปข้อต่อไป)
-- ส่งผลทุกข้อกลับ สสจ. (ภาพหน้าจอหรือ export ก็ได้) · ไม่มีข้อมูลรายคน ยกเว้นข้อ 6 ที่มีแค่ vn / an
-- ============================================================================

-- ข้อ 1: ชนิดคอลัมน์ของ er_regist (ดูว่าเวลาเป็น DATETIME หรือ TIME)
SELECT column_name, data_type, column_type
FROM information_schema.columns
WHERE table_schema = DATABASE() AND table_name = 'er_regist'
ORDER BY ordinal_position;

-- ข้อ 2: ตารางรหัสระดับความรุนแรง (เทียบว่าทุก รพ. เหมือนกันไหม)
SELECT * FROM er_emergency_type;
SELECT * FROM er_emergency_level;

-- ข้อ 3: ระดับความรุนแรงที่ลงจริง 30 วันล่าสุด (แถวที่เป็น NULL ทั้งคู่ = ไม่ได้ลงระดับ)
SELECT er_emergency_type, er_emergency_level_id, COUNT(*) AS n
FROM er_regist
WHERE vstdate >= CURDATE() - INTERVAL 30 DAY
GROUP BY er_emergency_type, er_emergency_level_id
ORDER BY n DESC;

-- ข้อ 4: ประเภทการจำหน่ายออกจาก ER (หาว่าเลขไหนคือ Admit / Refer / กลับบ้าน / เสียชีวิต)
SELECT * FROM er_dch_type;
SELECT e.er_dch_type, COUNT(*) AS n, SUM(i.an IS NOT NULL) AS has_ipt
FROM er_regist e
LEFT JOIN ipt i ON i.vn = e.vn
WHERE e.vstdate >= CURDATE() - INTERVAL 30 DAY
GROUP BY e.er_dch_type
ORDER BY n DESC;

-- ข้อ 5: ความครบของจุดเวลา 30 วันล่าสุด (กี่ % ของ visit ER ที่มีค่า)
SELECT COUNT(*)                                    AS er_visits,
       SUM(enter_er_time IS NOT NULL)              AS has_enter_er_time,
       SUM(triage_datetime IS NOT NULL)            AS has_triage_datetime,
       SUM(time_to_triage_second IS NOT NULL AND time_to_triage_second > 0) AS has_time_to_triage,
       SUM(finish_time IS NOT NULL)                AS has_finish_time
FROM er_regist
WHERE vstdate >= CURDATE() - INTERVAL 30 DAY;

-- ข้อ 6: Lab ของเคส ER ที่ Admit ผูกกับ vn เดิม หรือย้ายไปผูกกับ an
SELECT e.vn, i.an,
       (SELECT COUNT(*) FROM lab_head l WHERE l.vn = e.vn) AS lab_by_vn,
       (SELECT COUNT(*) FROM lab_head l WHERE l.vn = i.an) AS lab_by_an
FROM er_regist e
JOIN ipt i ON i.vn = e.vn
WHERE e.vstdate >= CURDATE() - INTERVAL 7 DAY
LIMIT 20;

-- ข้อ 7: ปุ่มจับเวลาที่กดกับ visit ER 30 วันล่าสุด (หาจุด แพทย์เริ่มรักษา / จ่ายยา)
SELECT t.ovst_service_time_type_code, COUNT(*) AS n,
       SUM(t.service_begin_datetime IS NOT NULL) AS has_begin,
       SUM(t.service_end_datetime IS NOT NULL)   AS has_end
FROM ovst_service_time t
JOIN er_regist e ON e.vn = t.vn
WHERE e.vstdate >= CURDATE() - INTERVAL 30 DAY
GROUP BY t.ovst_service_time_type_code
ORDER BY n DESC;

-- ข้อ 8: index ที่ view ER ต้องใช้
SELECT table_name, index_name, column_name
FROM information_schema.statistics
WHERE table_schema = DATABASE()
  AND ((table_name = 'er_regist' AND column_name IN ('vn', 'vstdate'))
    OR (table_name IN ('ipt', 'lab_head', 'ovst_service_time') AND column_name = 'vn'))
ORDER BY table_name, index_name;

-- ข้อ 9: รุ่นฐานข้อมูล
SELECT VERSION() AS db_version;
