-- =====================================================================
-- DEMO PART 1: Schema, Seed Data & Table-Level Constraints (3.0 pts)
-- File: tests/demo/demo_1_schema_data.sql
-- Covers:
--   * All 19 InnoDB base tables & row counts (>= 5 rows per table)
--   * Data richness: 3-level Category tree, multi-role users,
--     total participation, derived Age via v_user_age
--   * Table-level CHECK, UNIQUE, FK constraint enforcement (rolled back)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- A. 19 Base Tables & Row Count Verification (>= 5 rows per table)
-- ---------------------------------------------------------------------
SELECT Table_Name,
       Row_Count,
       IF(Row_Count >= 5, 'OK (>= 5)', 'LOW (< 5)') AS Min_Rows_Check
FROM (
    SELECT 'USER'              AS Table_Name, COUNT(*) AS Row_Count FROM USER
    UNION ALL SELECT 'BUYER',             COUNT(*) FROM BUYER
    UNION ALL SELECT 'SELLER',            COUNT(*) FROM SELLER
    UNION ALL SELECT 'SHIPPER',           COUNT(*) FROM SHIPPER
    UNION ALL SELECT 'ADMINISTRATOR',     COUNT(*) FROM ADMINISTRATOR
    UNION ALL SELECT 'SELLER_PHONE',      COUNT(*) FROM SELLER_PHONE
    UNION ALL SELECT 'CATEGORY',          COUNT(*) FROM CATEGORY
    UNION ALL SELECT 'PRODUCT',           COUNT(*) FROM PRODUCT
    UNION ALL SELECT 'PRODUCT_IMAGE',     COUNT(*) FROM PRODUCT_IMAGE
    UNION ALL SELECT 'PROMOTION',         COUNT(*) FROM PROMOTION
    UNION ALL SELECT 'CART',              COUNT(*) FROM CART
    UNION ALL SELECT 'CONTAINS',          COUNT(*) FROM CONTAINS
    UNION ALL SELECT 'ORDERS',            COUNT(*) FROM ORDERS
    UNION ALL SELECT 'HAS_ITEM',          COUNT(*) FROM HAS_ITEM
    UNION ALL SELECT 'USE_VOUCHER',       COUNT(*) FROM USE_VOUCHER
    UNION ALL SELECT 'DELIVERY_TRACKING', COUNT(*) FROM DELIVERY_TRACKING
    UNION ALL SELECT 'REVIEW',            COUNT(*) FROM REVIEW
    UNION ALL SELECT 'AUDIT_LOG',         COUNT(*) FROM AUDIT_LOG
    UNION ALL SELECT 'INSPECT',           COUNT(*) FROM INSPECT
) AS counts;

-- ---------------------------------------------------------------------
-- B. Structural & Data Integrity Checks (Total Participation, 3-Level Tree)
-- ---------------------------------------------------------------------
WITH RECURSIVE cat_tree AS (
    SELECT Category_ID, 0 AS Depth FROM CATEGORY WHERE Category_ID = 1
    UNION ALL
    SELECT c.Category_ID, ct.Depth + 1
    FROM CATEGORY c
    JOIN cat_tree ct ON c.Parent_Category_ID = ct.Category_ID
)
SELECT Check_Item, Status, Detail
FROM (
    SELECT '1. 19 InnoDB base tables with PK' AS Check_Item,
           IF((SELECT COUNT(*) FROM information_schema.tables
               WHERE table_schema = 'shopee_vn' AND table_type = 'BASE TABLE' AND engine = 'InnoDB') = 19,
              'PASS', 'FAIL') AS Status,
           CONCAT('InnoDB tables = ',
                  (SELECT COUNT(*) FROM information_schema.tables
                   WHERE table_schema = 'shopee_vn' AND table_type = 'BASE TABLE' AND engine = 'InnoDB')) AS Detail
    UNION ALL
    SELECT '2. Derived Age via view v_user_age (no Age column)',
           IF((SELECT COUNT(*) FROM information_schema.columns
               WHERE table_schema = 'shopee_vn' AND table_name = 'USER' AND column_name = 'Age') = 0
              AND (SELECT COUNT(*) FROM v_user_age) = (SELECT COUNT(*) FROM USER),
              'PASS', 'FAIL'),
           CONCAT('Sample User 1 Age = ', (SELECT Age FROM v_user_age WHERE User_ID = 1))
    UNION ALL
    SELECT '3. 3-level Category tree under ID = 1 (1 -> 4,5 -> 8,9)',
           IF((SELECT COUNT(*) FROM cat_tree) = 5 AND (SELECT MAX(Depth) FROM cat_tree) = 2,
              'PASS', 'FAIL'),
           CONCAT('nodes = ', (SELECT COUNT(*) FROM cat_tree), ', max_depth = ', (SELECT MAX(Depth) FROM cat_tree))
    UNION ALL
    SELECT '4. Multi-role users (Overlapping specialization)',
           IF((SELECT COUNT(*) FROM USER u
               WHERE ((u.User_ID IN (SELECT User_ID FROM BUYER))
                    + (u.User_ID IN (SELECT User_ID FROM SELLER))
                    + (u.User_ID IN (SELECT User_ID FROM SHIPPER))
                    + (u.User_ID IN (SELECT User_ID FROM ADMINISTRATOR))) >= 2) >= 3,
              'PASS', 'FAIL'),
           'Users 7,8 (Buyer+Seller) and User 13 (Buyer+Shipper)'
    UNION ALL
    SELECT '5. Total participation: every USER has >= 1 role & >= 1 AUDIT_LOG',
           IF((SELECT COUNT(*) FROM USER u
               WHERE u.User_ID NOT IN (SELECT User_ID FROM BUYER)
                 AND u.User_ID NOT IN (SELECT User_ID FROM SELLER)
                 AND u.User_ID NOT IN (SELECT User_ID FROM SHIPPER)
                 AND u.User_ID NOT IN (SELECT User_ID FROM ADMINISTRATOR)) = 0
              AND (SELECT COUNT(*) FROM USER u
                   WHERE NOT EXISTS (SELECT 1 FROM AUDIT_LOG al WHERE al.User_ID = u.User_ID)) = 0,
              'PASS', 'FAIL'),
           'orphan_users = 0, unaudited_users = 0'
    UNION ALL
    SELECT '6. Total participation: BUYER 1:1 CART, PRODUCT -> IMAGE & INSPECT',
           IF((SELECT COUNT(*) FROM BUYER b WHERE NOT EXISTS (SELECT 1 FROM CART c WHERE c.Buyer_ID = b.User_ID)) = 0
              AND (SELECT COUNT(*) FROM PRODUCT p
                   WHERE NOT EXISTS (SELECT 1 FROM PRODUCT_IMAGE pi WHERE pi.Product_ID = p.Product_ID)
                      OR NOT EXISTS (SELECT 1 FROM INSPECT i WHERE i.Product_ID = p.Product_ID)) = 0,
              'PASS', 'FAIL'),
           CONCAT('BUYER=', (SELECT COUNT(*) FROM BUYER), ', CART=', (SELECT COUNT(*) FROM CART))
) AS integrity_checks;

-- ---------------------------------------------------------------------
-- C. Table-Level CHECK / UNIQUE / FK Constraint Demos (Rolled Back)
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS _demo_part1_log;
CREATE TEMPORARY TABLE _demo_part1_log (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    DBMS_Result VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart1Constraints;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart1Constraints()
BEGIN
    DECLARE v_err VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    START TRANSACTION;

    -- S-01 (Error): USER age < 15 at account creation (chk_users_age15)
    SET v_err = 'NO ERROR';
    INSERT INTO USER (Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At)
    VALUES ('young.demo@test.vn', REPEAT('a', 32), 'Be', 'Nho', 'TP. HCM', '2012-01-01', '2025-01-01 08:00:00');
    INSERT INTO _demo_part1_log VALUES (
        'S-01', 'CHECK: USER age < 15 at Created_At rejected',
        IF(v_err LIKE '%chk_users_age15%', 'PASS', 'FAIL'), v_err
    );

    -- S-02 (Error): SELLER_PHONE invalid format (chk_phone_format)
    SET v_err = 'NO ERROR';
    INSERT INTO SELLER_PHONE (User_ID, Phone_Number) VALUES (7, '12345');
    INSERT INTO _demo_part1_log VALUES (
        'S-02', 'CHECK: Invalid Vietnamese phone "12345" rejected',
        IF(v_err LIKE '%chk_phone_format%', 'PASS', 'FAIL'), v_err
    );

    -- S-03 (Error): PRODUCT Unit_Price <= 0 (chk_product_price)
    SET v_err = 'NO ERROR';
    INSERT INTO PRODUCT (Product_Name, Unit_Price, Stock_Quantity, Seller_ID, Category_ID)
    VALUES ('Free Phone Demo', 0, 5, 7, 1);
    INSERT INTO _demo_part1_log VALUES (
        'S-03', 'CHECK: PRODUCT Unit_Price = 0 rejected',
        IF(v_err LIKE '%chk_product_price%', 'PASS', 'FAIL'), v_err
    );

    -- S-04 (Error): Duplicate Product_Name for same Seller (uq_product_seller_name)
    SET v_err = 'NO ERROR';
    INSERT INTO PRODUCT (Product_Name, Unit_Price, Stock_Quantity, Seller_ID, Category_ID)
    VALUES ('iPhone 15 Pro Max 256GB VN/A', 29990000, 10, 7, 8);
    INSERT INTO _demo_part1_log VALUES (
        'S-04', 'UNIQUE: Duplicate Product_Name per Seller rejected',
        IF(v_err LIKE '%uq_product_seller_name%', 'PASS', 'FAIL'), v_err
    );

    -- S-05 (Error): PROMOTION End_Date < Start_Date (chk_promo_dates)
    SET v_err = 'NO ERROR';
    INSERT INTO PROMOTION (Program_Name, Discount_Percentage, Max_Discount_Value, Start_Date, End_Date)
    VALUES ('Invalid Date Promo', 10.00, 50000, '2026-06-10', '2026-06-01');
    INSERT INTO _demo_part1_log VALUES (
        'S-05', 'CHECK: PROMOTION End_Date < Start_Date rejected',
        IF(v_err LIKE '%chk_promo_dates%', 'PASS', 'FAIL'), v_err
    );

    -- S-06 (Error): ORDERS self-purchase Buyer_ID = Seller_ID (chk_orders_self)
    SET v_err = 'NO ERROR';
    INSERT INTO ORDERS (Order_Date, Delivery_Address, Payment_Method, Buyer_ID, Seller_ID)
    VALUES ('2026-11-20 10:00:00', 'Self-purchase test', 'COD', 7, 7);
    INSERT INTO _demo_part1_log VALUES (
        'S-06', 'CHECK: Self-purchase (Buyer 7 = Seller 7) rejected',
        IF(v_err LIKE '%chk_orders_self%', 'PASS', 'FAIL'), v_err
    );

    -- S-07 (Error): REVIEW Rating_Stars out of 1..5 (chk_review_stars)
    SET v_err = 'NO ERROR';
    INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
    VALUES (1, 8, 6, 'Six stars invalid');
    INSERT INTO _demo_part1_log VALUES (
        'S-07', 'CHECK: REVIEW Rating_Stars = 6 rejected',
        IF(v_err LIKE '%chk_review_stars%', 'PASS', 'FAIL'), v_err
    );

    -- S-08 (Error): FK violation — non-existent Category_ID (fk_product_category)
    SET v_err = 'NO ERROR';
    INSERT INTO PRODUCT (Product_Name, Unit_Price, Stock_Quantity, Seller_ID, Category_ID)
    VALUES ('Orphan Category Product', 100000, 5, 7, 999);
    INSERT INTO _demo_part1_log VALUES (
        'S-08', 'FK: Non-existent Category_ID = 999 rejected',
        IF(v_err LIKE '%fk_product_category%', 'PASS', 'FAIL'), v_err
    );

    -- S-09 (Edge/Valid): USER age exactly 15 at Created_At accepted
    SET v_err = 'NO ERROR';
    INSERT INTO USER (Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At)
    VALUES ('age15.demo@test.vn', REPEAT('a', 32), 'Du', 'Tuoi', 'TP. HCM', '2010-01-01', '2025-01-01 08:00:00');
    INSERT INTO _demo_part1_log VALUES (
        'S-09', 'EDGE VALID: USER age exactly 15 at Created_At accepted',
        IF(v_err = 'NO ERROR', 'PASS', 'FAIL'),
        IF(v_err = 'NO ERROR', 'Inserted successfully (rolled back)', v_err)
    );

    ROLLBACK;
END$$

DELIMITER ;

CALL sp_DemoPart1Constraints();
DROP PROCEDURE IF EXISTS sp_DemoPart1Constraints;

SELECT Case_ID, Test_Case, Status, DBMS_Result FROM _demo_part1_log;
DROP TEMPORARY TABLE IF EXISTS _demo_part1_log;
