-- =====================================================================
-- DEMO PART 2.3: Data Retrieval Stored Procedures (1.0 pt)
-- File: tests/demo/demo_2_3_retrieval.sql
-- Owners: Hung-D (sp_SearchProducts - M8) & Huy (sp_GetTopSellingShops - M11)
-- Covers:
--   * sp_SearchProducts: keyword + price range + in-stock + sort,
--     3-level recursive Category CTE, out-of-stock filter, pagination
--   * sp_GetTopSellingShops: GROUP BY + HAVING revenue threshold
--     comparison, TopN <= 0 default edge case
--   * Input validation error handling for both procedures
--   * 100% Read-Only (no data mutations)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- A. sp_SearchProducts (Hung-D)
-- ---------------------------------------------------------------------

-- Q-01 (Valid): Keyword 'Phone' + Price 1M..30M + InStockOnly = 1 + price_asc
SELECT '=== Q-01: sp_SearchProducts (Keyword=Phone, 1M..30M, InStock, price_asc) ===' AS Demo_Step;
CALL sp_SearchProducts('Phone', NULL, 1000000, 30000000, 1, 'price_asc', 1, 10);

-- Q-02 (Valid): 3-Level Recursive Category CTE (Category_ID = 1 -> 4,5 -> 8,9)
SELECT '=== Q-02: sp_SearchProducts (Recursive Category_ID = 1 -> 1,4,5,8,9, price_desc) ===' AS Demo_Step;
CALL sp_SearchProducts(NULL, 1, NULL, NULL, 0, 'price_desc', 1, 10);

-- Q-03 (Edge): InStockOnly toggle on Category 6 (Product 14 has Stock = 0)
SELECT '=== Q-03a: Category 6 with InStockOnly = 0 (includes Stock=0 Product 14) ===' AS Demo_Step;
CALL sp_SearchProducts(NULL, 6, NULL, NULL, 0, 'price_asc', 1, 10);

SELECT '=== Q-03b: Category 6 with InStockOnly = 1 (excludes Stock=0 Product 14) ===' AS Demo_Step;
CALL sp_SearchProducts(NULL, 6, NULL, NULL, 1, 'price_asc', 1, 10);

-- Q-04 (Edge): Pagination (Page 2, PageSize 5) with Total_Count window column
SELECT '=== Q-04: sp_SearchProducts Pagination (Page 2, PageSize 5) ===' AS Demo_Step;
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'price_desc', 2, 5);

-- ---------------------------------------------------------------------
-- B. sp_GetTopSellingShops (Huy) — GROUP BY + HAVING
-- ---------------------------------------------------------------------

-- Q-05 (Valid): All 2026 delivered shops (MinRevenue = 0 -> includes Seller 10)
SELECT '=== Q-05: sp_GetTopSellingShops 2026 (MinRevenue = 0) ===' AS Demo_Step;
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 0, 0, 10);

-- Q-06 (Valid): Same range with HAVING MinRevenue = 10,000,000 (filters out smaller shops)
SELECT '=== Q-06: sp_GetTopSellingShops 2026 (HAVING MinRevenue >= 10,000,000) ===' AS Demo_Step;
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 10000000, 1, 10);

-- Q-07 (Edge): TopN <= 0 defaults safely to 10 (all dates)
SELECT '=== Q-07: sp_GetTopSellingShops Edge Case (NULL dates, TopN = 0 -> default 10) ===' AS Demo_Step;
CALL sp_GetTopSellingShops(NULL, NULL, NULL, NULL, 0);

-- ---------------------------------------------------------------------
-- C. Validation Error Handling (Both Retrieval Procedures)
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS _demo_ret_err;
CREATE TEMPORARY TABLE _demo_ret_err (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    DBMS_Error  VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart23Errors;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart23Errors()
BEGIN
    DECLARE v_err VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    -- Q-08 (Error): sp_SearchProducts MinPrice > MaxPrice
    SET v_err = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10);
    INSERT INTO _demo_ret_err VALUES (
        'Q-08', 'ERROR: sp_SearchProducts MinPrice > MaxPrice',
        IF(v_err = 'Minimum price cannot exceed maximum price.', 'PASS', 'FAIL'), v_err
    );

    -- Q-09 (Error): sp_SearchProducts Page < 1
    SET v_err = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', 0, 10);
    INSERT INTO _demo_ret_err VALUES (
        'Q-09', 'ERROR: sp_SearchProducts Page = 0 (< 1)',
        IF(v_err = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'), v_err
    );

    -- Q-10 (Error): sp_GetTopSellingShops FromDate > ToDate
    SET v_err = 'NO ERROR';
    CALL sp_GetTopSellingShops('2026-12-31', '2026-01-01', NULL, NULL, 10);
    INSERT INTO _demo_ret_err VALUES (
        'Q-10', 'ERROR: sp_GetTopSellingShops FromDate > ToDate',
        IF(v_err = 'FromDate cannot be later than ToDate.', 'PASS', 'FAIL'), v_err
    );

    -- Q-11 (Error): sp_GetTopSellingShops negative MinRevenue
    SET v_err = 'NO ERROR';
    CALL sp_GetTopSellingShops(NULL, NULL, -1, NULL, 10);
    INSERT INTO _demo_ret_err VALUES (
        'Q-11', 'ERROR: sp_GetTopSellingShops negative MinRevenue (-1)',
        IF(v_err <> 'NO ERROR', 'PASS', 'FAIL'), v_err
    );
END$$

DELIMITER ;

CALL sp_DemoPart23Errors();
DROP PROCEDURE IF EXISTS sp_DemoPart23Errors;

SELECT Case_ID, Test_Case, Status, DBMS_Error FROM _demo_ret_err;
DROP TEMPORARY TABLE IF EXISTS _demo_ret_err;
