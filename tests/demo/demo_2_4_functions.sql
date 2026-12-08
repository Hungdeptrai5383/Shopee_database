-- =====================================================================
-- DEMO PART 2.4: Stored Functions with Cursors & Loops (1.0 pt)
-- File: tests/demo/demo_2_4_functions.sql
-- Owner: Huy (M12: fn_CalculateBuyerTier, M13: fn_CalculateProductNetRevenue)
-- Covers:
--   * fn_CalculateBuyerTier: all 4 membership tiers (Platinum, Gold,
--     Silver, Member) verified against stored BUYER.Membership_Tier
--   * fn_CalculateProductNetRevenue: multi-order, capped voucher,
--     multi-item prorated voucher, historical expired voucher, zero-sales year
--   * Input validation error handling for invalid IDs & out-of-range year
--   * 100% Read-Only (no data mutations)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- A. fn_CalculateBuyerTier (Cursor + LOOP) — All 4 Tiers
--    Rules: Platinum (>=50M & >=10 delivered), Gold (>=20M),
--           Silver (>=5M), Member (<5M)
-- ---------------------------------------------------------------------
-- F-01: fn_CalculateBuyerTier (Buyers 1..4 -> Platinum, Gold, Silver, Member)
SELECT 'F-01'                                 AS Case_ID,
       b.User_ID                              AS Buyer_ID,
       CONCAT(u.Last_Name, ' ', u.First_Name) AS Buyer_Name,
       COUNT(o.Order_ID)                      AS Delivered_Orders,
       COALESCE(SUM(o.Total_Amount), 0)       AS Total_Delivered_Spend,
       b.Membership_Tier                      AS Stored_Tier,
       fn_CalculateBuyerTier(b.User_ID)       AS Calculated_Tier,
       IF(b.Membership_Tier = fn_CalculateBuyerTier(b.User_ID), 'MATCH', 'MISMATCH') AS Tier_Check
FROM BUYER b
JOIN USER u ON u.User_ID = b.User_ID
LEFT JOIN ORDERS o
       ON o.Buyer_ID = b.User_ID
      AND o.Order_Status = 'Delivered Successfully'
WHERE b.User_ID BETWEEN 1 AND 4
GROUP BY b.User_ID, u.Last_Name, u.First_Name, b.Membership_Tier
ORDER BY b.User_ID;

-- ---------------------------------------------------------------------
-- B. fn_CalculateProductNetRevenue (Cursor + REPEAT) — Multi-Scenario
-- ---------------------------------------------------------------------
-- F-02: fn_CalculateProductNetRevenue (Capped, Prorated, Historical, Zero-Sales)
SELECT Case_ID,
       Product_ID,
       Sales_Year,
       Scenario,
       Net_Revenue_VND,
       Expected_VND,
       IF(Net_Revenue_VND = Expected_VND, 'PASS', 'FAIL') AS Status
FROM (
    SELECT 'F-02a' AS Case_ID, 8 AS Product_ID, 2026 AS Sales_Year,
           '10 delivered orders with vouchers' AS Scenario,
           fn_CalculateProductNetRevenue(8, 2026) AS Net_Revenue_VND,
           56515500 AS Expected_VND
    UNION ALL
    SELECT 'F-02b', 1, 2026,
           'Single order with capped voucher (15% max 1M)',
           fn_CalculateProductNetRevenue(1, 2026),
           28990000
    UNION ALL
    SELECT 'F-02c', 5, 2026,
           'Multi-item order with prorated voucher discount',
           fn_CalculateProductNetRevenue(5, 2026),
           7935017
    UNION ALL
    SELECT 'F-02d', 12, 2024,
           'Historical 2024 order using then-valid (now expired) promo',
           fn_CalculateProductNetRevenue(12, 2024),
           1000000
    UNION ALL
    SELECT 'F-02e', 1, 2025,
           'EDGE: Valid product with zero delivered sales in 2025',
           fn_CalculateProductNetRevenue(1, 2025),
           0
) AS rev_demo;

-- ---------------------------------------------------------------------
-- C. Validation Error Handling (Both Functions)
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS _demo_fn_err;
CREATE TEMPORARY TABLE _demo_fn_err (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    DBMS_Error  VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart24Errors;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart24Errors()
BEGIN
    DECLARE v_err  VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_tier VARCHAR(10);
    DECLARE v_rev  DECIMAL(15,0);

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    -- F-03 (Error): Invalid Buyer_ID
    SET v_err = 'NO ERROR';
    SELECT fn_CalculateBuyerTier(999999) INTO v_tier;
    INSERT INTO _demo_fn_err VALUES (
        'F-03', 'ERROR: fn_CalculateBuyerTier(999999) — non-existent Buyer',
        IF(v_err = 'Buyer ID does not exist.', 'PASS', 'FAIL'), v_err
    );

    -- F-04 (Error): Invalid Product_ID
    SET v_err = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(999999, 2026) INTO v_rev;
    INSERT INTO _demo_fn_err VALUES (
        'F-04', 'ERROR: fn_CalculateProductNetRevenue(999999, 2026) — non-existent Product',
        IF(v_err = 'Product ID does not exist.', 'PASS', 'FAIL'), v_err
    );

    -- F-05 (Error): Out-of-range year (< 2000)
    SET v_err = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(1, 1999) INTO v_rev;
    INSERT INTO _demo_fn_err VALUES (
        'F-05', 'ERROR: fn_CalculateProductNetRevenue(1, 1999) — invalid year',
        IF(v_err = 'Year must be between 2000 and 2100.', 'PASS', 'FAIL'), v_err
    );
END$$

DELIMITER ;

CALL sp_DemoPart24Errors();
DROP PROCEDURE IF EXISTS sp_DemoPart24Errors;

SELECT Case_ID, Test_Case, Status, DBMS_Error FROM _demo_fn_err;
DROP TEMPORARY TABLE IF EXISTS _demo_fn_err;
