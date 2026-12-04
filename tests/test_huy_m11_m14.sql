-- Regression checks for Huy's M11-M14 SQL deliverables.
-- Prerequisite: run scripts/run_all.ps1 (or scripts/run_all.sh) first.

USE shopee_vn;
SET NAMES utf8mb4;

DROP PROCEDURE IF EXISTS sp_TestHuyM11M14;

DELIMITER $$

CREATE PROCEDURE sp_TestHuyM11M14()
BEGIN
    DECLARE v_Count INT DEFAULT 0;
    DECLARE v_Tier VARCHAR(10);
    DECLARE v_Revenue DECIMAL(15,0);
    DECLARE v_Error VARCHAR(255) DEFAULT 'NO ERROR';

    SELECT COUNT(*) INTO v_Count
    FROM ORDERS
    WHERE Order_ID BETWEEN 1001 AND 1014
      AND Order_Status = 'Delivered Successfully';
    IF v_Count <> 14 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: expected 14 delivered orders.';
    END IF;

    SELECT COUNT(*) INTO v_Count
    FROM HAS_ITEM hi
    JOIN ORDERS o ON o.Order_ID = hi.Order_ID
    WHERE hi.Order_ID BETWEEN 1001 AND 1014
      AND hi.Product_ID IN (15, 16);
    IF v_Count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: reserved products 15/16 were used.';
    END IF;

    SELECT COUNT(*) INTO v_Count
    FROM HAS_ITEM hi
    JOIN ORDERS o ON o.Order_ID = hi.Order_ID
    JOIN PRODUCT p ON p.Product_ID = hi.Product_ID
    WHERE hi.Order_ID BETWEEN 1001 AND 1014
      AND p.Seller_ID <> o.Seller_ID;
    IF v_Count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: order seller does not own its item.';
    END IF;

    SELECT fn_CalculateBuyerTier(1) INTO v_Tier;
    IF v_Tier <> 'Platinum' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: buyer 1 should be Platinum.';
    END IF;

    SELECT fn_CalculateBuyerTier(2) INTO v_Tier;
    IF v_Tier <> 'Gold' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: buyer 2 should be Gold.';
    END IF;

    SELECT fn_CalculateBuyerTier(3) INTO v_Tier;
    IF v_Tier <> 'Silver' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: buyer 3 should be Silver.';
    END IF;

    SELECT fn_CalculateBuyerTier(4) INTO v_Tier;
    IF v_Tier <> 'Member' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: buyer 4 should be Member.';
    END IF;

    SELECT fn_CalculateProductNetRevenue(8, 2026) INTO v_Revenue;
    IF v_Revenue <> 56515500 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: product 8 net revenue mismatch.';
    END IF;

    SELECT fn_CalculateProductNetRevenue(1, 2026) INTO v_Revenue;
    IF v_Revenue <> 28990000 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: capped-voucher revenue mismatch.';
    END IF;

    SELECT fn_CalculateProductNetRevenue(1, 2025) INTO v_Revenue;
    IF v_Revenue <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: revenue without yearly sales should be zero.';
    END IF;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        END;
        CALL sp_GetTopSellingShops('2026-12-31', '2026-01-01', NULL, NULL, 10);
    END;
    IF v_Error <> 'FromDate cannot be later than ToDate.' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: M11 date-range validation mismatch.';
    END IF;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        END;
        SELECT fn_CalculateBuyerTier(999999) INTO v_Tier;
    END;
    IF v_Error <> 'Buyer ID does not exist.' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: M12 missing-buyer validation mismatch.';
    END IF;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        END;
        SELECT fn_CalculateProductNetRevenue(999999, 2026) INTO v_Revenue;
    END;
    IF v_Error <> 'Product ID does not exist.' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: M13 missing-product validation mismatch.';
    END IF;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        END;
        SELECT fn_CalculateProductNetRevenue(1, 1999) INTO v_Revenue;
    END;
    IF v_Error <> 'Year must be between 2000 and 2100.' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy test failed: M13 year validation mismatch.';
    END IF;

    SELECT 'PASS' AS Result, 'Huy M11-M14 regression checks passed' AS Detail;
END$$

DELIMITER ;

CALL sp_TestHuyM11M14();
DROP PROCEDURE IF EXISTS sp_TestHuyM11M14;
