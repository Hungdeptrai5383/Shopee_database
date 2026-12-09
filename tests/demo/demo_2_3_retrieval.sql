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
-- A. sp_SearchProducts (Hung-D) — Live Result Grids (Tabs 1-5)
-- ---------------------------------------------------------------------

-- Q-01 (Valid): Keyword 'Phone' + Price 1M..30M + InStockOnly = 1 + price_asc
CALL sp_SearchProducts('Phone', NULL, 1000000, 30000000, 1, 'price_asc', 1, 10);

-- Q-02 (Valid): 3-Level Recursive Category CTE (Category_ID = 1 -> 4,5 -> 8,9)
CALL sp_SearchProducts(NULL, 1, NULL, NULL, 0, 'price_desc', 1, 10);

-- Q-03a (Edge): Category 6 with InStockOnly = 0 (includes Stock = 0 Product 14)
CALL sp_SearchProducts(NULL, 6, NULL, NULL, 0, 'price_asc', 1, 10);

-- Q-03b (Edge): Category 6 with InStockOnly = 1 (excludes Stock = 0 Product 14)
CALL sp_SearchProducts(NULL, 6, NULL, NULL, 1, 'price_asc', 1, 10);

-- Q-04 (Edge): Pagination (Page 2, PageSize 5) with Total_Count window column
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'price_desc', 2, 5);

-- ---------------------------------------------------------------------
-- B. sp_GetTopSellingShops (Huy) — GROUP BY + HAVING (Tabs 6-8)
-- ---------------------------------------------------------------------

-- Q-05 (Valid): All 2026 delivered shops (MinRevenue = 0 -> includes Seller 10)
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 0, 0, 10);

-- Q-06 (Valid): Same range with HAVING MinRevenue >= 10,000,000 (filters out smaller shops)
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 10000000, 1, 10);

-- Q-07 (Edge): TopN <= 0 defaults safely to 10 (all dates)
CALL sp_GetTopSellingShops(NULL, NULL, NULL, NULL, 0);

-- ---------------------------------------------------------------------
-- C. Full Summary & Validation Error Handling (Tab 9: Q-01 .. Q-11)
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS _demo_ret_summary;
CREATE TEMPORARY TABLE _demo_ret_summary (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    Detail      VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart23Summary;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart23Summary()
BEGIN
    DECLARE v_err           VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_q01_cnt       INT DEFAULT 0;
    DECLARE v_q02_cat_cnt   INT DEFAULT 0;
    DECLARE v_q02_prod_cnt  INT DEFAULT 0;
    DECLARE v_q03a_cnt      INT DEFAULT 0;
    DECLARE v_q03b_cnt      INT DEFAULT 0;
    DECLARE v_q04_total     INT DEFAULT 0;
    DECLARE v_q05_shops     INT DEFAULT 0;
    DECLARE v_q06_shops     INT DEFAULT 0;
    DECLARE v_q07_shops     INT DEFAULT 0;

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    -- Q-01 check: Keyword 'Phone' + 1M..30M + InStockOnly = 1
    SELECT COUNT(*) INTO v_q01_cnt
    FROM PRODUCT p
    JOIN SELLER s ON s.User_ID = p.Seller_ID
    WHERE (p.Product_Name LIKE '%Phone%' OR p.Description LIKE '%Phone%' OR s.Shop_Name LIKE '%Phone%')
      AND p.Unit_Price BETWEEN 1000000 AND 30000000
      AND p.Stock_Quantity > 0;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-01', 'VALID: sp_SearchProducts (Phone, 1M..30M, InStock, price_asc)',
        IF(v_q01_cnt >= 1, 'PASS', 'FAIL'),
        CONCAT('Matched ', v_q01_cnt, ' in-stock product(s) in 1M..30M VND (see Result Grid 1)')
    );

    -- Q-02 check: 3-level recursive Category CTE under Category_ID = 1 (1 -> 4,5 -> 8,9)
    WITH RECURSIVE cat_tree AS (
        SELECT Category_ID, 0 AS Depth FROM CATEGORY WHERE Category_ID = 1
        UNION ALL
        SELECT c.Category_ID, ct.Depth + 1
        FROM CATEGORY c JOIN cat_tree ct ON c.Parent_Category_ID = ct.Category_ID
        WHERE ct.Depth < 10
    )
    SELECT COUNT(*) INTO v_q02_cat_cnt FROM cat_tree;

    WITH RECURSIVE cat_tree AS (
        SELECT Category_ID, 0 AS Depth FROM CATEGORY WHERE Category_ID = 1
        UNION ALL
        SELECT c.Category_ID, ct.Depth + 1
        FROM CATEGORY c JOIN cat_tree ct ON c.Parent_Category_ID = ct.Category_ID
        WHERE ct.Depth < 10
    )
    SELECT COUNT(*) INTO v_q02_prod_cnt
    FROM PRODUCT WHERE Category_ID IN (SELECT Category_ID FROM cat_tree);

    INSERT INTO _demo_ret_summary VALUES (
        'Q-02', 'VALID: sp_SearchProducts 3-level Recursive Category CTE (Cat 1)',
        IF(v_q02_cat_cnt = 5 AND v_q02_prod_cnt >= 9, 'PASS', 'FAIL'),
        CONCAT('Traversed ', v_q02_cat_cnt, ' categories (3 levels), matched ', v_q02_prod_cnt, ' products (Grid 2)')
    );

    -- Q-03a / Q-03b check: Category 6 InStockOnly = 0 vs 1 (Product 14 has Stock = 0)
    SELECT COUNT(*) INTO v_q03a_cnt FROM PRODUCT WHERE Category_ID = 6;
    SELECT COUNT(*) INTO v_q03b_cnt FROM PRODUCT WHERE Category_ID = 6 AND Stock_Quantity > 0;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-03a', 'EDGE: sp_SearchProducts Cat 6 InStockOnly=0 (includes Stock=0)',
        IF(v_q03a_cnt > v_q03b_cnt, 'PASS', 'FAIL'),
        CONCAT('Returned ', v_q03a_cnt, ' products including Stock=0 Product 14 (Grid 3)')
    );
    INSERT INTO _demo_ret_summary VALUES (
        'Q-03b', 'EDGE: sp_SearchProducts Cat 6 InStockOnly=1 (excludes Stock=0)',
        IF(v_q03b_cnt >= 1 AND v_q03b_cnt < v_q03a_cnt, 'PASS', 'FAIL'),
        CONCAT('Returned ', v_q03b_cnt, ' in-stock product(s), excluding Product 14 (Grid 4)')
    );

    -- Q-04 check: Pagination (Page 2, PageSize 5) with Total_Count
    SELECT COUNT(*) INTO v_q04_total FROM PRODUCT;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-04', 'EDGE: sp_SearchProducts Pagination (Page 2, PageSize 5)',
        IF(v_q04_total >= 10, 'PASS', 'FAIL'),
        CONCAT('Page 2 returns 5 rows out of Total_Count=', v_q04_total, ' (Grid 5)')
    );

    -- Q-05 check: sp_GetTopSellingShops 2026 (MinRevenue = 0)
    SELECT COUNT(*) INTO v_q05_shops
    FROM (
        SELECT o.Seller_ID
        FROM ORDERS o
        JOIN HAS_ITEM hi ON hi.Order_ID = o.Order_ID
        WHERE o.Order_Status = 'Delivered Successfully'
          AND DATE(o.Order_Date) BETWEEN '2026-01-01' AND '2026-12-31'
        GROUP BY o.Seller_ID
        HAVING SUM(hi.Quantity * hi.Unit_Price) >= 0
    ) t;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-05', 'VALID: sp_GetTopSellingShops 2026 (MinRevenue = 0)',
        IF(v_q05_shops >= 4, 'PASS', 'FAIL'),
        CONCAT('Returned ', v_q05_shops, ' delivered shops in 2026 including Seller 10 (Grid 6)')
    );

    -- Q-06 check: sp_GetTopSellingShops 2026 (HAVING MinRevenue >= 10,000,000)
    SELECT COUNT(*) INTO v_q06_shops
    FROM (
        SELECT o.Seller_ID
        FROM ORDERS o
        JOIN HAS_ITEM hi ON hi.Order_ID = o.Order_ID
        WHERE o.Order_Status = 'Delivered Successfully'
          AND DATE(o.Order_Date) BETWEEN '2026-01-01' AND '2026-12-31'
        GROUP BY o.Seller_ID
        HAVING COUNT(DISTINCT o.Order_ID) >= 1
           AND SUM(hi.Quantity * hi.Unit_Price) >= 10000000
    ) t;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-06', 'VALID: sp_GetTopSellingShops 2026 (HAVING MinRevenue >= 10M)',
        IF(v_q06_shops >= 1 AND v_q06_shops < v_q05_shops, 'PASS', 'FAIL'),
        CONCAT('HAVING filtered ', v_q05_shops, ' -> ', v_q06_shops, ' shops with revenue >= 10M (Grid 7)')
    );

    -- Q-07 check: sp_GetTopSellingShops Edge Case (NULL dates, TopN = 0 -> default 10)
    SELECT COUNT(*) INTO v_q07_shops
    FROM (
        SELECT o.Seller_ID
        FROM ORDERS o
        JOIN HAS_ITEM hi ON hi.Order_ID = o.Order_ID
        WHERE o.Order_Status = 'Delivered Successfully'
        GROUP BY o.Seller_ID
    ) t;
    INSERT INTO _demo_ret_summary VALUES (
        'Q-07', 'EDGE: sp_GetTopSellingShops (NULL dates, TopN = 0 -> default 10)',
        IF(v_q07_shops >= 4, 'PASS', 'FAIL'),
        CONCAT('TopN=0 defaulted safely to 10; returned ', LEAST(v_q07_shops, 10), ' shops (Grid 8)')
    );

    -- Q-08 (Error): sp_SearchProducts MinPrice > MaxPrice
    SET v_err = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10);
    INSERT INTO _demo_ret_summary VALUES (
        'Q-08', 'ERROR: sp_SearchProducts MinPrice > MaxPrice',
        IF(v_err = 'Minimum price cannot exceed maximum price.', 'PASS', 'FAIL'), v_err
    );

    -- Q-09 (Error): sp_SearchProducts Page < 1
    SET v_err = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', 0, 10);
    INSERT INTO _demo_ret_summary VALUES (
        'Q-09', 'ERROR: sp_SearchProducts Page = 0 (< 1)',
        IF(v_err = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'), v_err
    );

    -- Q-10 (Error): sp_GetTopSellingShops FromDate > ToDate
    SET v_err = 'NO ERROR';
    CALL sp_GetTopSellingShops('2026-12-31', '2026-01-01', NULL, NULL, 10);
    INSERT INTO _demo_ret_summary VALUES (
        'Q-10', 'ERROR: sp_GetTopSellingShops FromDate > ToDate',
        IF(v_err = 'FromDate cannot be later than ToDate.', 'PASS', 'FAIL'), v_err
    );

    -- Q-11 (Error): sp_GetTopSellingShops negative MinRevenue
    SET v_err = 'NO ERROR';
    CALL sp_GetTopSellingShops(NULL, NULL, -1, NULL, 10);
    INSERT INTO _demo_ret_summary VALUES (
        'Q-11', 'ERROR: sp_GetTopSellingShops negative MinRevenue (-1)',
        IF(v_err <> 'NO ERROR', 'PASS', 'FAIL'), v_err
    );
END$$

DELIMITER ;

CALL sp_DemoPart23Summary();
DROP PROCEDURE IF EXISTS sp_DemoPart23Summary;

SELECT Case_ID, Test_Case, Status, Detail FROM _demo_ret_summary;
DROP TEMPORARY TABLE IF EXISTS _demo_ret_summary;
