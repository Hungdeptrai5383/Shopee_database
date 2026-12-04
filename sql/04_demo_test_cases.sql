-- =====================================================================
-- 04_demo_test_cases.sql | Owner: Huy | Plan: M15
-- Live demonstration cases for retrieval procedure and stored functions.
-- Each object has valid input, validation-failure and edge/boundary cases.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;
-- ---------------------------------------------------------------------
-- sp_SearchProducts (Hung-D)
-- ---------------------------------------------------------------------

-- Valid case: product search with price range, in-stock filter, sort & pagination.
CALL sp_SearchProducts(
    'Phone', NULL, 1000000, 30000000, 1, 'price_asc', 1, 10
);

-- ---------------------------------------------------------------------
-- sp_GetTopSellingShops (Huy)
-- ---------------------------------------------------------------------

-- Valid case: return the top three delivered-sales shops in 2026.
-- Expected: a result set sorted by Gross_Revenue descending.
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 0, 0, 3);

-- Validation failure: start date later than end date.
-- Expected: SIGNAL 45000 with "FromDate cannot be later than ToDate."
-- Validation failure: negative revenue threshold.
-- Expected: SIGNAL 45000 with "Minimum thresholds cannot be negative."
-- Edge case: TopN is zero, so the procedure applies the default of 10.
CALL sp_GetTopSellingShops(NULL, NULL, NULL, NULL, 0);

-- ---------------------------------------------------------------------
-- fn_CalculateBuyerTier
-- ---------------------------------------------------------------------

-- Valid cases: calculate tiers for the seeded buyers.
-- Expected: buyer 1 = Platinum, buyer 2 = Gold, buyer 3 = Silver, buyer 4 = Member.
SELECT 1 AS Buyer_ID, fn_CalculateBuyerTier(1) AS Calculated_Tier;
SELECT 2 AS Buyer_ID, fn_CalculateBuyerTier(2) AS Calculated_Tier;
SELECT 3 AS Buyer_ID, fn_CalculateBuyerTier(3) AS Calculated_Tier;
SELECT 4 AS Buyer_ID, fn_CalculateBuyerTier(4) AS Calculated_Tier;

-- Validation failure: an unknown buyer ID must raise SIGNAL 45000.
-- Expected: "Buyer ID does not exist."
-- Edge case: a buyer with no delivered orders remains "Member".
SELECT fn_CalculateBuyerTier(5) AS Buyer_5_Tier;

-- Boundary condition: membership-tier thresholds can be demonstrated in a
-- temporary scalar result without modifying the buyer's stored tier.
SELECT
    5000000 AS Silver_Minimum,
    20000000 AS Gold_Minimum,
    50000000 AS Platinum_Minimum,
    10 AS Platinum_Minimum_Order_Count;

-- ---------------------------------------------------------------------
-- fn_CalculateProductNetRevenue
-- ---------------------------------------------------------------------

-- Valid cases: product 8 includes voucher discounts, and product 1 uses a
-- capped voucher. Both results are calculated from ORDERS.Total_Amount.
-- Expected: product 8 = 56,515,500 VND; product 1 = 28,990,000 VND.
SELECT fn_CalculateProductNetRevenue(8, 2026) AS Product_8_Net_Revenue;
SELECT fn_CalculateProductNetRevenue(1, 2026) AS Product_1_Net_Revenue;

-- Validation failure: unknown product ID.
-- Expected: "Product ID does not exist."
-- Validation failure: year outside the supported range.
-- Expected: "Year must be between 2000 and 2100."
-- Edge case: no delivered sales exist for product 1 in 2025.
SELECT fn_CalculateProductNetRevenue(1, 2025) AS Product_1_2025_Revenue;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_DemoValidationFailures$$

CREATE PROCEDURE sp_DemoValidationFailures()
BEGIN
    DECLARE v_Message VARCHAR(255) DEFAULT 'NO ERROR';

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_Message = MESSAGE_TEXT;
    END;

    SET v_Message = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10);
    SELECT 'sp_SearchProducts MinPrice > MaxPrice' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (1011, 3, 999999, 16490000);
    SELECT 'Trigger 2.2.1 insufficient stock rejection' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    CALL sp_GetTopSellingShops('2026-12-31', '2026-01-01', NULL, NULL, 10);
    SELECT 'sp_GetTopSellingShops invalid date range' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    CALL sp_GetTopSellingShops(NULL, NULL, -1, NULL, 10);
    SELECT 'sp_GetTopSellingShops negative threshold' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateBuyerTier(999999);
    SELECT 'fn_CalculateBuyerTier invalid Buyer_ID' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(999999, 2026);
    SELECT 'fn_CalculateProductNetRevenue invalid Product_ID' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(1, 1999);
    SELECT 'fn_CalculateProductNetRevenue invalid year' AS Test_Case,
           v_Message AS Result;
END$$

DELIMITER ;

CALL sp_DemoValidationFailures();

DROP PROCEDURE IF EXISTS sp_DemoValidationFailures;
