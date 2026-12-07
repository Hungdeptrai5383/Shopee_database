-- =====================================================================
-- tests/test_hung.sql  |  Verification suite for Hung-P's parts
--   M1  01_create_tables.sql        (every PK / FK / UNIQUE / CHECK, view)
--   M2  02b_triggers_order_derived  (all 18 order-side triggers + 5 helpers)
--
-- HOW TO RUN (needs 01 + 02 already loaded; 03 data is NOT needed):
--   mysql -u root -p --default-character-set=utf8mb4 < tests/test_hung.sql
--
-- WARNING: this script TRUNCATEs every table in shopee_vn to get a known
-- state. Re-run scripts/run_all.ps1 afterwards to restore the sample data.
--
-- Output: 3 result sets at the end
--   1. every test with PASS / FAIL (+ the real DB error that was caught)
--   2. summary (passed / failed / total)
--   3. only the failures (empty when everything is green)
--
-- The suite is DBMS-error driven: negative tests run the statement through
-- a helper that catches the error and compares it with the expected
-- constraint / trigger message, so one failing test never stops the run.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- 0. Clean slate (all 19 tables)
-- ---------------------------------------------------------------------
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE INSPECT;
TRUNCATE TABLE AUDIT_LOG;
TRUNCATE TABLE REVIEW;
TRUNCATE TABLE DELIVERY_TRACKING;
TRUNCATE TABLE USE_VOUCHER;
TRUNCATE TABLE HAS_ITEM;
TRUNCATE TABLE ORDERS;
TRUNCATE TABLE CONTAINS;
TRUNCATE TABLE CART;
TRUNCATE TABLE PROMOTION;
TRUNCATE TABLE PRODUCT_IMAGE;
TRUNCATE TABLE PRODUCT;
TRUNCATE TABLE CATEGORY;
TRUNCATE TABLE SELLER_PHONE;
TRUNCATE TABLE ADMINISTRATOR;
TRUNCATE TABLE SHIPPER;
TRUNCATE TABLE SELLER;
TRUNCATE TABLE BUYER;
TRUNCATE TABLE USER;
SET FOREIGN_KEY_CHECKS = 1;

DROP TEMPORARY TABLE IF EXISTS t_results;
CREATE TEMPORARY TABLE t_results (
  Seq      INT AUTO_INCREMENT PRIMARY KEY,
  Section  VARCHAR(30),
  Test     VARCHAR(160),
  Result   VARCHAR(4),
  Detail   VARCHAR(400),
  Err_No   INT NULL
);


DROP PROCEDURE IF EXISTS sp_T_ok;
DROP PROCEDURE IF EXISTS sp_T_expect_error;
DROP PROCEDURE IF EXISTS sp_T_run;
DROP PROCEDURE IF EXISTS sp_T_order;
DROP PROCEDURE IF EXISTS sp_T_item;
DROP PROCEDURE IF EXISTS sp_T_deliver;

DELIMITER $$

-- Record the result of a boolean assertion (NULL counts as FAIL)
CREATE PROCEDURE sp_T_ok(IN p_section VARCHAR(30), IN p_test VARCHAR(160),
                         IN p_cond BOOLEAN, IN p_detail VARCHAR(400))
BEGIN
  INSERT INTO t_results (Section, Test, Result, Detail)
  VALUES (p_section, p_test, IF(p_cond, 'PASS', 'FAIL'), p_detail);
END$$

-- The statement MUST fail, and the error text must match p_like
CREATE PROCEDURE sp_T_expect_error(IN p_section VARCHAR(30), IN p_test VARCHAR(160),
                                   IN p_sql TEXT, IN p_like VARCHAR(200))
BEGIN
  DECLARE v_msg   TEXT DEFAULT NULL;
  DECLARE v_errno INT  DEFAULT NULL;
  DECLARE v_m     TEXT DEFAULT NULL;
  DECLARE v_e     INT  DEFAULT NULL;
  -- GET DIAGNOSTICS must be the FIRST statement in the handler (any other
  -- statement, even an IF, clears the diagnostics area); keep the first error only.
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_m = MESSAGE_TEXT, v_e = MYSQL_ERRNO;
    IF v_msg IS NULL THEN
      SET v_msg = v_m, v_errno = v_e;
    END IF;
  END;

  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;

  INSERT INTO t_results (Section, Test, Result, Detail, Err_No)
  VALUES (p_section, p_test,
          IF(v_msg IS NOT NULL AND v_msg LIKE p_like, 'PASS', 'FAIL'),
          CONCAT('expected like [', p_like, '] got [', IFNULL(LEFT(v_msg, 220), 'NO ERROR'), ']'),
          v_errno);
END$$

-- The statement MUST succeed
CREATE PROCEDURE sp_T_run(IN p_section VARCHAR(30), IN p_test VARCHAR(160), IN p_sql TEXT)
BEGIN
  DECLARE v_msg   TEXT DEFAULT NULL;
  DECLARE v_errno INT  DEFAULT NULL;
  DECLARE v_m     TEXT DEFAULT NULL;
  DECLARE v_e     INT  DEFAULT NULL;
  -- GET DIAGNOSTICS must be the FIRST statement in the handler (any other
  -- statement, even an IF, clears the diagnostics area); keep the first error only.
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_m = MESSAGE_TEXT, v_e = MYSQL_ERRNO;
    IF v_msg IS NULL THEN
      SET v_msg = v_m, v_errno = v_e;
    END IF;
  END;

  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;

  INSERT INTO t_results (Section, Test, Result, Detail, Err_No)
  VALUES (p_section, p_test, IF(v_msg IS NULL, 'PASS', 'FAIL'),
          IFNULL(LEFT(v_msg, 300), 'executed without error'), v_errno);
END$$

-- Fixture helpers (errors propagate: they must always succeed)
CREATE PROCEDURE sp_T_order(IN p_id INT, IN p_buyer INT, IN p_seller INT,
                            IN p_redeem INT, IN p_date DATETIME)
BEGIN
  INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address,
                      Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES (p_id, p_date, 'Pending', '162 Nguyen Hue, District 1, HCMC', 'COD',
          p_redeem, p_buyer, p_seller);
END$$

CREATE PROCEDURE sp_T_item(IN p_order INT, IN p_product INT, IN p_qty INT, IN p_price DECIMAL(15,0))
BEGIN
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
  VALUES (p_order, p_product, p_qty, p_price);
END$$

-- Pending -> Processing -> In Transit -> (tracking Delivered) -> Delivered Successfully
CREATE PROCEDURE sp_T_deliver(IN p_order INT, IN p_ts DATETIME)
BEGIN
  UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = p_order;
  UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = p_order;
  INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
  VALUES (p_order, 'Delivered', p_ts, 'Handed to buyer', 4);
  UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = p_order;
END$$

DELIMITER ;

-- =====================================================================
-- 1. Fixtures
--    users: 1 buyer(Active) 2 buyer(Banned) 3 seller 4 shipper 5 admin
--           6 buyer(Active) 7 buyer+seller 8 seller
-- =====================================================================
INSERT INTO USER (User_ID, Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At, Account_Status) VALUES
  (1, 'buyer.one@test.vn',   REPEAT('a', 32), 'Minh',  'Nguyen', 'Ho Chi Minh City', '2000-01-01', '2025-01-01 10:00:00', 'Active'),
  (2, 'buyer.banned@test.vn',REPEAT('b', 32), 'Lan',   'Tran',   'Ho Chi Minh City', '2000-05-10', '2025-01-01 10:00:00', 'Banned'),
  (3, 'seller.one@test.vn',  REPEAT('c', 32), 'Huy',   'Pham',   'Ho Chi Minh City', '1998-03-15', '2025-01-01 10:00:00', 'Active'),
  (4, 'shipper@test.vn',     REPEAT('d', 32), 'Tuan',  'Le',     'Ho Chi Minh City', '1997-07-20', '2025-01-01 10:00:00', 'Active'),
  (5, 'admin@test.vn',       REPEAT('e', 32), 'Hung',  'Dao',    'Ho Chi Minh City', '1996-02-02', '2025-01-01 10:00:00', 'Active'),
  (6, 'buyer.three@test.vn', REPEAT('f', 32), 'Thao',  'Bui',    'Ho Chi Minh City', '1999-09-09', '2025-01-01 10:00:00', 'Active'),
  (7, 'multi.role@test.vn',  REPEAT('g', 32), 'Kien',  'Hoang',  'Ho Chi Minh City', '1995-04-04', '2025-01-01 10:00:00', 'Active'),
  (8, 'seller.two@test.vn',  REPEAT('h', 32), 'Yen',   'Vo',     'Ho Chi Minh City', '1994-06-06', '2025-01-01 10:00:00', 'Active');

INSERT INTO BUYER (User_ID, Membership_Tier, Reward_Points) VALUES (1,'Member',0),(2,'Member',0),(6,'Member',0),(7,'Member',0);
INSERT INTO SELLER (User_ID, Shop_Name, Activation_Date) VALUES
  (3, 'T Tech Shop',  '2025-01-02'),
  (7, 'T Multi Shop', '2025-01-02'),
  (8, 'T Second Shop','2025-01-02');
INSERT INTO SHIPPER (User_ID, Vehicle_Type, Service_Area) VALUES (4, 'Motorbike', 'District 1');
INSERT INTO ADMINISTRATOR (User_ID, Security_Level) VALUES (5, 5);

INSERT INTO CATEGORY (Category_ID, Category_Name, Parent_Category_ID) VALUES (1, 'Electronics', NULL), (2, 'Keyboards', 1);

INSERT INTO PRODUCT (Product_ID, Product_Name, Unit_Price, Stock_Quantity, Seller_ID, Category_ID) VALUES
  (1, 'Keyboard', 1000000, 1000, 3, 2),
  (2, 'Mouse',     250000, 1000, 3, 2),
  (3, 'Cable',      20000, 1000, 3, 2),
  (4, 'Seller2 item',100000, 1000, 8, 2);

INSERT INTO PROMOTION (Promotion_ID, Program_Name, Discount_Percentage, Max_Discount_Value, Start_Date, End_Date) VALUES
  (1, '10% cap 80k',        10.00,    80000, '2026-01-01', '2026-12-31'),
  (2, '50% cap 50k',        50.00,    50000, '2026-01-01', '2026-12-31'),
  (3, 'Expired',            20.00,   100000, '2025-01-01', '2025-02-01'),
  (4, '100% no cap',       100.00, 99999999, '2026-01-01', '2026-12-31'),
  (5, 'Future',             12.00,   200000, '2027-01-01', '2027-12-31'),
  (6, 'One-day 10% cap 50k',10.00,    50000, '2026-06-01', '2026-06-01');

-- Order 100: a delivered 5,000,000 VND order -> buyer 1 legitimately holds 500 points
CALL sp_T_order(100, 1, 3, 0, '2026-05-01 10:00:00');
CALL sp_T_item(100, 1, 5, 1000000);
CALL sp_T_deliver(100, '2026-05-03 12:00:00');

-- =====================================================================
-- 2. M1 - schema: tables, view, constraints
-- =====================================================================
CALL sp_T_ok('M1 schema', 'All 19 base tables exist',
  (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'shopee_vn' AND table_type = 'BASE TABLE') = 19,
  CONCAT('tables=', (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'shopee_vn' AND table_type = 'BASE TABLE')));

CALL sp_T_ok('M1 schema', 'All tables use InnoDB',
  (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'shopee_vn' AND table_type = 'BASE TABLE' AND engine <> 'InnoDB') = 0,
  'engine check');

CALL sp_T_ok('M1 schema', 'Every table has a primary key',
  (SELECT COUNT(*) FROM information_schema.tables t
    WHERE t.table_schema = 'shopee_vn' AND t.table_type = 'BASE TABLE'
      AND NOT EXISTS (SELECT 1 FROM information_schema.table_constraints c
                       WHERE c.table_schema = t.table_schema AND c.table_name = t.table_name
                         AND c.constraint_type = 'PRIMARY KEY')) = 0,
  'tables without PK = 0');

CALL sp_T_ok('M1 schema', 'No Age column stored on USER (derived via view)',
  (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = 'shopee_vn' AND table_name = 'USER' AND column_name = 'Age') = 0,
  'Age is derived');

CALL sp_T_ok('M1 schema', 'View v_user_age computes Age from Date_Of_Birth',
  (SELECT Age FROM v_user_age WHERE User_ID = 1) = TIMESTAMPDIFF(YEAR, '2000-01-01', CURDATE()),
  CONCAT('age=', (SELECT Age FROM v_user_age WHERE User_ID = 1)));

-- ---- USER ----
CALL sp_T_expect_error('M1 USER', 'Duplicate Email rejected',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('buyer.one@test.vn',REPEAT('a',32),'A','B','HCMC','2000-01-01','2025-01-01')",
  '%uq_users_email%');
CALL sp_T_expect_error('M1 USER', 'Malformed Email rejected',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('bad@@mail',REPEAT('a',32),'A','B','HCMC','2000-01-01','2025-01-01')",
  '%chk_users_email%');
CALL sp_T_expect_error('M1 USER', 'Password shorter than a hash (32) rejected',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('p1@test.vn','short','A','B','HCMC','2000-01-01','2025-01-01')",
  '%chk_users_pwd%');
CALL sp_T_expect_error('M1 USER', 'Blank First_Name rejected',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('p2@test.vn',REPEAT('a',32),'   ','B','HCMC','2000-01-01','2025-01-01')",
  '%chk_users_names%');
CALL sp_T_expect_error('M1 USER', 'Age 14 at account creation rejected (constraint 10)',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('p3@test.vn',REPEAT('a',32),'A','B','HCMC','2011-01-02','2025-01-01')",
  '%chk_users_age15%');
CALL sp_T_run('M1 USER', 'Age exactly 15 at account creation accepted (boundary)',
  "INSERT INTO USER (User_ID,Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES (50,'p4@test.vn',REPEAT('a',32),'A','B','HCMC','2010-01-01','2025-01-01')");
CALL sp_T_expect_error('M1 USER', 'Unknown Account_Status rejected',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At,Account_Status) VALUES ('p5@test.vn',REPEAT('a',32),'A','B','HCMC','2000-01-01','2025-01-01','Vip')",
  '%chk_users_status%');
CALL sp_T_expect_error('M1 USER', 'NULL City rejected (NOT NULL)',
  "INSERT INTO USER (Email,Password,First_Name,Last_Name,City,Date_Of_Birth,Created_At) VALUES ('p6@test.vn',REPEAT('a',32),'A','B',NULL,'2000-01-01','2025-01-01')",
  '%City%');

-- ---- role subclasses ----
CALL sp_T_expect_error('M1 BUYER', 'Unknown Membership_Tier rejected',
  "INSERT INTO BUYER (User_ID,Membership_Tier,Reward_Points) VALUES (5,'Diamond',0)", '%chk_buyer_tier%');
CALL sp_T_expect_error('M1 BUYER', 'Negative Reward_Points rejected',
  "INSERT INTO BUYER (User_ID,Membership_Tier,Reward_Points) VALUES (5,'Member',-1)", '%chk_buyer_points%');
CALL sp_T_expect_error('M1 BUYER', 'BUYER must reference an existing USER (FK)',
  "INSERT INTO BUYER (User_ID) VALUES (999)", '%fk_buyer_user%');
CALL sp_T_expect_error('M1 BUYER', 'One BUYER row per user (PK)',
  "INSERT INTO BUYER (User_ID) VALUES (1)", '%Duplicate entry%');
CALL sp_T_expect_error('M1 SELLER', 'Duplicate Shop_Name rejected',
  "INSERT INTO SELLER (User_ID,Shop_Name,Activation_Date) VALUES (5,'T Tech Shop','2025-01-01')", '%uq_seller_shop%');
CALL sp_T_expect_error('M1 SELLER', 'Blank Shop_Name rejected',
  "INSERT INTO SELLER (User_ID,Shop_Name,Activation_Date) VALUES (5,'  ','2025-01-01')", '%chk_seller_shop%');
CALL sp_T_expect_error('M1 ADMIN', 'Security_Level 6 rejected',
  "INSERT INTO ADMINISTRATOR (User_ID,Security_Level) VALUES (1,6)", '%chk_admin_level%');
CALL sp_T_expect_error('M1 ADMIN', 'Security_Level 0 rejected',
  "INSERT INTO ADMINISTRATOR (User_ID,Security_Level) VALUES (1,0)", '%chk_admin_level%');
CALL sp_T_run('M1 ADMIN', 'Security_Level 1 accepted (boundary)',
  "INSERT INTO ADMINISTRATOR (User_ID,Security_Level) VALUES (1,1)");
CALL sp_T_expect_error('M1 SHIPPER', 'SHIPPER must reference an existing USER (FK)',
  "INSERT INTO SHIPPER (User_ID,Vehicle_Type,Service_Area) VALUES (999,'Van','D1')", '%fk_shipper_user%');

-- ---- SELLER_PHONE ----
CALL sp_T_expect_error('M1 PHONE', 'Phone "12345" rejected',
  "INSERT INTO SELLER_PHONE VALUES (3,'12345')", '%chk_phone_format%');
CALL sp_T_expect_error('M1 PHONE', 'Phone with 8 digits after the 0 rejected',
  "INSERT INTO SELLER_PHONE VALUES (3,'090123456')", '%chk_phone_format%');
CALL sp_T_run('M1 PHONE', 'Phone 0901234567 accepted',
  "INSERT INTO SELLER_PHONE VALUES (3,'0901234567')");
CALL sp_T_run('M1 PHONE', 'Phone +84901234567 accepted',
  "INSERT INTO SELLER_PHONE VALUES (3,'+84901234567')");
CALL sp_T_expect_error('M1 PHONE', 'Phone must belong to a SELLER (FK)',
  "INSERT INTO SELLER_PHONE VALUES (1,'0901234568')", '%fk_phone_seller%');

-- ---- CATEGORY ----
CALL sp_T_expect_error('M1 CATEGORY', 'Blank Category_Name rejected',
  "INSERT INTO CATEGORY (Category_Name) VALUES ('  ')", '%chk_category_name%');
CALL sp_T_expect_error('M1 CATEGORY', 'Missing parent category rejected (self FK)',
  "INSERT INTO CATEGORY (Category_Name,Parent_Category_ID) VALUES ('Orphan',999)", '%fk_category_parent%');
CALL sp_T_expect_error('M1 CATEGORY', 'Deleting a category that has children is blocked (RESTRICT)',
  "DELETE FROM CATEGORY WHERE Category_ID = 1", '%fk_category_parent%');

-- ---- PRODUCT ----
CALL sp_T_expect_error('M1 PRODUCT', 'Unit_Price = 0 rejected (constraint 3)',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('Free',0,1,3,1)", '%chk_product_price%');
CALL sp_T_expect_error('M1 PRODUCT', 'Negative Stock_Quantity rejected',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('Neg',1,-1,3,1)", '%chk_product_stock%');
CALL sp_T_expect_error('M1 PRODUCT', 'Avg_Rating 6 rejected',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Avg_Rating,Seller_ID,Category_ID) VALUES ('Rated',1,1,6,3,1)", '%chk_product_rating%');
CALL sp_T_expect_error('M1 PRODUCT', 'Duplicate product name for the same seller rejected',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('Keyboard',1,1,3,1)", '%uq_product_seller_name%');
CALL sp_T_run('M1 PRODUCT', 'Same product name for a DIFFERENT seller accepted',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('Keyboard',1,1,8,1)");
CALL sp_T_expect_error('M1 PRODUCT', 'Unknown category rejected (FK)',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('X',1,1,3,999)", '%fk_product_category%');
CALL sp_T_expect_error('M1 PRODUCT', 'Seller must be a SELLER, not any user (FK)',
  "INSERT INTO PRODUCT (Product_Name,Unit_Price,Stock_Quantity,Seller_ID,Category_ID) VALUES ('X',1,1,4,1)", '%fk_product_seller%');
CALL sp_T_expect_error('M1 PRODUCT', 'Deleting a product referenced by an order item is blocked',
  "DELETE FROM PRODUCT WHERE Product_ID = 1", '%fk_hasitem_product%');
CALL sp_T_expect_error('M1 PRODUCT', 'Deleting a seller that owns products is blocked',
  "DELETE FROM SELLER WHERE User_ID = 3", '%fk_product_seller%');
CALL sp_T_expect_error('M1 PRODUCT_IMAGE', 'Image must reference an existing product (FK)',
  "INSERT INTO PRODUCT_IMAGE VALUES (999,'https://x/y.png')", '%fk_image_product%');

-- ---- PROMOTION ----
CALL sp_T_expect_error('M1 PROMOTION', 'Discount_Percentage 101 rejected',
  "INSERT INTO PROMOTION (Program_Name,Discount_Percentage,Max_Discount_Value,Start_Date,End_Date) VALUES ('p',101,1,'2026-01-01','2026-01-02')", '%chk_promo_pct%');
CALL sp_T_expect_error('M1 PROMOTION', 'Negative Discount_Percentage rejected',
  "INSERT INTO PROMOTION (Program_Name,Discount_Percentage,Max_Discount_Value,Start_Date,End_Date) VALUES ('p',-1,1,'2026-01-01','2026-01-02')", '%chk_promo_pct%');
CALL sp_T_expect_error('M1 PROMOTION', 'Negative Max_Discount_Value rejected',
  "INSERT INTO PROMOTION (Program_Name,Discount_Percentage,Max_Discount_Value,Start_Date,End_Date) VALUES ('p',10,-1,'2026-01-01','2026-01-02')", '%chk_promo_max%');
CALL sp_T_expect_error('M1 PROMOTION', 'End_Date before Start_Date rejected (constraint 7)',
  "INSERT INTO PROMOTION (Program_Name,Discount_Percentage,Max_Discount_Value,Start_Date,End_Date) VALUES ('p',10,1,'2026-02-01','2026-01-01')", '%chk_promo_dates%');
CALL sp_T_run('M1 PROMOTION', 'Percentage 0 and 100 are valid boundaries',
  "INSERT INTO PROMOTION (Program_Name,Discount_Percentage,Max_Discount_Value,Start_Date,End_Date) VALUES ('zero',0,0,'2026-01-01','2026-01-01'),('full',100,1,'2026-01-01','2026-01-01')");

-- ---- CART / CONTAINS ----
CALL sp_T_expect_error('M1 CART', 'Second cart for the same buyer rejected (UNIQUE)',
  "INSERT INTO CART (Buyer_ID) VALUES (1)", '%uq_cart_buyer%');
CALL sp_T_expect_error('M1 CART', 'Cart must belong to a BUYER (FK)',
  "INSERT INTO CART (Buyer_ID) VALUES (3)", '%fk_cart_buyer%');
CALL sp_T_expect_error('M1 CART', 'Update_At earlier than Creation_Date rejected',
  "UPDATE CART SET Update_At = '2000-01-01 00:00:00' WHERE Buyer_ID = 1", '%chk_cart_dates%');
CALL sp_T_expect_error('M1 CONTAINS', 'Cart item Quantity 0 rejected',
  "INSERT INTO CONTAINS (Cart_ID,Product_ID,Quantity) VALUES ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 1),1,0)", '%chk_contains_qty%');
CALL sp_T_run('M1 CONTAINS', 'Cart item Quantity 1 accepted',
  "INSERT INTO CONTAINS (Cart_ID,Product_ID,Quantity) VALUES ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 1),1,1)");

-- ---- ORDERS (trigger runs first for status; CHECKs for the rest) ----
CALL sp_T_expect_error('M1 ORDERS', 'Buyer = Seller rejected (constraint 1)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',7,7)", '%chk_orders_self%');
CALL sp_T_expect_error('M1 ORDERS', 'Unknown Payment_Method rejected',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','Cash',1,3)", '%chk_orders_payment%');
CALL sp_T_expect_error('M1 ORDERS', 'Negative Points_Redeemed rejected',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Points_Redeemed,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',-1,1,3)", '%chk_orders_redeem%');
CALL sp_T_expect_error('M1 ORDERS', 'Order must reference an existing BUYER (FK)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',999,3)", '%fk_orders_buyer%');
CALL sp_T_expect_error('M1 ORDERS', 'Order seller must be a SELLER (FK)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',1,4)", '%fk_orders_seller%');
CALL sp_T_expect_error('M1 ORDERS', 'NULL Delivery_Address rejected (NOT NULL)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01',NULL,'COD',1,3)", '%Delivery_Address%');

-- ---- HAS_ITEM ----
CALL sp_T_expect_error('M1 HAS_ITEM', 'Item Quantity 0 rejected',
  "INSERT INTO HAS_ITEM VALUES (100,2,0,250000)", '%chk_hasitem_qty%');
CALL sp_T_expect_error('M1 HAS_ITEM', 'Item Unit_Price 0 rejected',
  "INSERT INTO HAS_ITEM VALUES (100,2,1,0)", '%chk_hasitem_price%');
CALL sp_T_expect_error('M1 HAS_ITEM', 'Same product twice in one order rejected (PK)',
  "INSERT INTO HAS_ITEM VALUES (100,1,1,1000000)", '%Duplicate entry%');
CALL sp_T_expect_error('M1 HAS_ITEM', 'Item must reference an existing product (FK)',
  "INSERT INTO HAS_ITEM VALUES (100,999,1,1000)", '%fk_hasitem_product%');
CALL sp_T_expect_error('M1 ORDERS', 'Deleting an order that has items is blocked (history is immutable)',
  "DELETE FROM ORDERS WHERE Order_ID = 100", '%fk_hasitem_order%');

-- ---- DELIVERY_TRACKING / REVIEW / AUDIT_LOG / INSPECT ----
CALL sp_T_expect_error('M1 TRACKING', 'Unknown Delivery_Status rejected',
  "INSERT INTO DELIVERY_TRACKING (Order_ID,Delivery_Status,Status_Timestamp,Shipper_ID) VALUES (100,'Lost','2026-05-04 10:00:00',4)", '%chk_track_status%');
CALL sp_T_expect_error('M1 TRACKING', 'Tracking shipper must be a SHIPPER (FK)',
  "INSERT INTO DELIVERY_TRACKING (Order_ID,Delivery_Status,Status_Timestamp,Shipper_ID) VALUES (100,'Picked Up','2026-05-04 10:00:00',1)", '%fk_track_shipper%');
CALL sp_T_expect_error('M1 REVIEW', 'Rating_Stars 0 rejected',
  "INSERT INTO REVIEW (Buyer_ID,Product_ID,Rating_Stars) VALUES (1,1,0)", '%chk_review_stars%');
CALL sp_T_expect_error('M1 REVIEW', 'Rating_Stars 6 rejected',
  "INSERT INTO REVIEW (Buyer_ID,Product_ID,Rating_Stars) VALUES (1,1,6)", '%chk_review_stars%');
CALL sp_T_run('M1 REVIEW', 'Rating_Stars 5 accepted (buyer 1 received product 1)',
  "INSERT INTO REVIEW (Buyer_ID,Product_ID,Rating_Stars,Comment_Text) VALUES (1,1,5,'Great')");
CALL sp_T_expect_error('M1 AUDIT', 'Blank audit Action rejected',
  "INSERT INTO AUDIT_LOG (User_ID,Action,Admin_ID) VALUES (1,'  ',5)", '%chk_auditlog_action%');
CALL sp_T_expect_error('M1 AUDIT', 'Audit performer must be an ADMINISTRATOR (FK)',
  "INSERT INTO AUDIT_LOG (User_ID,Action,Admin_ID) VALUES (1,'Warn',3)", '%fk_auditlog_admin%');
CALL sp_T_run('M1 AUDIT', 'Valid audit entry accepted',
  "INSERT INTO AUDIT_LOG (User_ID,Action,Reason,Admin_ID) VALUES (1,'Review','Routine check',5)");
CALL sp_T_expect_error('M1 INSPECT', 'Inspected product must exist (FK)',
  "INSERT INTO INSPECT VALUES (5,999)", '%fk_inspect_product%');
CALL sp_T_run('M1 INSPECT', 'Valid inspect row accepted',
  "INSERT INTO INSPECT VALUES (5,1)");

-- =====================================================================
-- 3. M2 - structure: all objects exist and are ordered correctly
-- =====================================================================
CALL sp_T_ok('M2 structure', 'All 18 M2 triggers exist',
  (SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema = 'shopee_vn' AND trigger_name IN (
     'trg_buyer_ai_create_cart','trg_orders_bi_validate','trg_orders_bu_validate','trg_orders_bu_derive',
     'trg_orders_ai_points','trg_orders_au_points','trg_orders_ad_points',
     'trg_hasitem_ai_total','trg_hasitem_au_total','trg_hasitem_ad_total',
     'trg_voucher_bi','trg_voucher_bu','trg_voucher_bd',
     'trg_voucher_ai_total','trg_voucher_au_total','trg_voucher_ad_total',
     'trg_tracking_bi_validate','trg_tracking_bu_validate')) = 18,
  'expected 18');

CALL sp_T_ok('M2 structure', 'Derive trigger fires AFTER validate trigger (dependency order)',
  (SELECT d.action_order FROM information_schema.triggers d WHERE d.trigger_schema = 'shopee_vn' AND d.trigger_name = 'trg_orders_bu_derive')
  > (SELECT v.action_order FROM information_schema.triggers v WHERE v.trigger_schema = 'shopee_vn' AND v.trigger_name = 'trg_orders_bu_validate'),
  'FOLLOWS trg_orders_bu_validate');

CALL sp_T_ok('M2 structure', 'Helper routines exist (2 functions + 3 procedures)',
  (SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema = 'shopee_vn' AND routine_name IN
     ('fn_OrderSubtotal','fn_OrderVoucherDiscount','sp_RecalcBuyerPoints','sp_CheckTrackingTimestamp','sp_CheckVoucherUsage')) = 5,
  'expected 5');

-- =====================================================================
-- 4. M2 - trg_buyer_ai_create_cart (total participation BUYER -> CART)
-- =====================================================================
CALL sp_T_ok('M2 cart', 'Every seeded buyer got exactly one cart',
  (SELECT COUNT(*) FROM CART) = 4
  AND (SELECT COUNT(*) FROM BUYER b WHERE NOT EXISTS (SELECT 1 FROM CART c WHERE c.Buyer_ID = b.User_ID)) = 0,
  CONCAT('carts=', (SELECT COUNT(*) FROM CART)));

INSERT INTO USER (User_ID, Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At) VALUES
  (9, 'new.buyer@test.vn', REPEAT('i', 32), 'Nam', 'Do', 'HCMC', '2001-01-01', '2025-01-01 10:00:00');
INSERT INTO BUYER (User_ID) VALUES (9);
CALL sp_T_ok('M2 cart', 'Inserting a BUYER auto-creates its CART',
  (SELECT COUNT(*) FROM CART WHERE Buyer_ID = 9) = 1, 'cart for buyer 9');

DELETE FROM USER WHERE User_ID = 9;
CALL sp_T_ok('M2 cart', 'Deleting the USER cascades BUYER and CART',
  (SELECT COUNT(*) FROM BUYER WHERE User_ID = 9) = 0 AND (SELECT COUNT(*) FROM CART WHERE Buyer_ID = 9) = 0,
  'cascade');

-- =====================================================================
-- 5. M2 - derived Total_Amount (order 101: items + vouchers, step by step)
-- =====================================================================
CALL sp_T_order(101, 1, 3, 0, '2026-06-01 10:00:00');
CALL sp_T_ok('M2 total', 'New order with no items starts at Total_Amount 0',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 0, 'total=0');

CALL sp_T_item(101, 1, 1, 1000000);
CALL sp_T_ok('M2 total', 'HAS_ITEM insert -> Total_Amount = 1,000,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1000000, 'subtotal');

CALL sp_T_item(101, 2, 2, 250000);
CALL sp_T_ok('M2 total', 'Second item -> subtotal 1,500,000 (fn_OrderSubtotal)',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1500000 AND fn_OrderSubtotal(101) = 1500000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (101, 1);
CALL sp_T_ok('M2 total', 'Voucher 10% capped: min(150,000, 80,000) -> total 1,420,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1420000 AND fn_OrderVoucherDiscount(101) = 80000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (101, 2);
CALL sp_T_ok('M2 total', 'Second voucher 50% capped at 50,000 -> discounts add up to 130,000, total 1,370,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1370000 AND fn_OrderVoucherDiscount(101) = 130000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

UPDATE HAS_ITEM SET Quantity = 1 WHERE Order_ID = 101 AND Product_ID = 2;
CALL sp_T_ok('M2 total', 'HAS_ITEM update (qty 2->1) recomputes: 1,250,000 - 130,000 = 1,120,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1120000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

DELETE FROM USE_VOUCHER WHERE Order_ID = 101 AND Promotion_ID = 2;
CALL sp_T_ok('M2 total', 'USE_VOUCHER delete recomputes: 1,250,000 - 80,000 = 1,170,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 1170000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

DELETE FROM HAS_ITEM WHERE Order_ID = 101 AND Product_ID = 2;
CALL sp_T_ok('M2 total', 'HAS_ITEM delete recomputes: 1,000,000 - 80,000 = 920,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 920000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

DELETE FROM HAS_ITEM WHERE Order_ID = 101 AND Product_ID = 1;
CALL sp_T_ok('M2 total', 'Deleting the last item -> Total_Amount back to 0 and discount to 0',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101) = 0 AND fn_OrderVoucherDiscount(101) = 0,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 101)));

-- sum of vouchers is capped at the subtotal (order 103)
CALL sp_T_order(103, 6, 3, 0, '2026-06-02 10:00:00');
CALL sp_T_item(103, 1, 1, 1000000);
INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (103, 4);
INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (103, 2);
CALL sp_T_ok('M2 total', 'Voucher sum capped at subtotal (100% + 50k) -> discount 1,000,000, total 0',
  fn_OrderVoucherDiscount(103) = 1000000 AND (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 103) = 0,
  CONCAT('disc=', fn_OrderVoucherDiscount(103), ' total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 103)));

-- moving an item between orders refreshes BOTH orders
CALL sp_T_order(120, 6, 3, 0, '2026-06-11 10:00:00');
CALL sp_T_order(121, 6, 3, 0, '2026-06-11 11:00:00');
CALL sp_T_item(120, 3, 1, 20000);
UPDATE HAS_ITEM SET Order_ID = 121 WHERE Order_ID = 120 AND Product_ID = 3;
CALL sp_T_ok('M2 total', 'Moving an item to another order recomputes both orders',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 120) = 0 AND (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 121) = 20000,
  CONCAT('o120=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 120), ' o121=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 121)));

-- =====================================================================
-- 6. M2 - ORDERS BEFORE INSERT validation
-- =====================================================================
CALL sp_T_expect_error('M2 order insert', 'New order must start as Pending',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Order_Status,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','Delivered Successfully','a','COD',1,3)",
  '%must start as Pending%');

INSERT INTO ORDERS (Order_ID, Order_Date, Delivery_Address, Payment_Method, Total_Amount, Points_Earned, Buyer_ID, Seller_ID)
VALUES (112, '2026-06-03 10:00:00', 'a', 'COD', 999, 9, 6, 3);
CALL sp_T_ok('M2 order insert', 'Client-supplied Total_Amount / Points_Earned are forced to 0',
  (SELECT Total_Amount + Points_Earned FROM ORDERS WHERE Order_ID = 112) = 0, 'derived values reset');

CALL sp_T_expect_error('M2 order insert', 'Banned buyer cannot redeem points',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Points_Redeemed,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',50,2,3)",
  '%Active buyer account%');
CALL sp_T_expect_error('M2 order insert', 'Cannot redeem more points than the buyer holds (501 > 500)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Points_Redeemed,Buyer_ID,Seller_ID) VALUES (900,'2026-06-01','a','COD',501,1,3)",
  '%exceeds%');
CALL sp_T_run('M2 order insert', 'Banned buyer CAN place an order without redeeming (only redeem is blocked)',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Buyer_ID,Seller_ID) VALUES (110,'2026-06-03','a','COD',2,3)");

-- =====================================================================
-- 7. M2 - points: earn, redeem, refund (buyer 1 holds 500 from order 100)
-- =====================================================================
CALL sp_T_ok('M2 points', 'Delivered order 100 (5,000,000) earned 500 points and buyer 1 holds 500',
  (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 100) = 500
  AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 500,
  CONCAT('earned=', (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 100), ' reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

CALL sp_T_order(102, 1, 3, 300, '2026-06-02 09:00:00');
CALL sp_T_ok('M2 points', 'Redeeming 300 points on a new order deducts them at once (500 -> 200)',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 200,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

CALL sp_T_item(102, 3, 1, 20000);
CALL sp_T_ok('M2 total', 'Points discount (30,000) larger than subtotal (20,000) -> Total_Amount floors at 0',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 102) = 0,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 102)));

UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 102;
CALL sp_T_ok('M2 points', 'Cancelling a Pending order refunds the redeemed points (200 -> 500)',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 500
  AND (SELECT Order_Status FROM ORDERS WHERE Order_ID = 102) = 'Cancelled'
  AND (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 102) = 0,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

-- Points_Earned = FLOOR(Total / 10,000) and only when Delivered (buyer 6)
CALL sp_T_order(104, 6, 3, 0, '2026-06-06 10:00:00');
CALL sp_T_item(104, 3, 1, 1234567);
CALL sp_T_ok('M2 points', 'Pending order earns nothing yet (Points_Earned = 0)',
  (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 104) = 0 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = 0,
  'not delivered');
CALL sp_T_deliver(104, '2026-06-08 10:00:00');
CALL sp_T_ok('M2 points', 'Delivered 1,234,567 VND -> FLOOR(123.45) = 123 points, buyer 6 holds 123',
  (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 104) = 123 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = 123,
  CONCAT('earned=', (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 104), ' reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6)));

CALL sp_T_order(105, 6, 3, 0, '2026-06-06 11:00:00');
CALL sp_T_item(105, 3, 1, 9999);
CALL sp_T_deliver(105, '2026-06-08 11:00:00');
CALL sp_T_ok('M2 points', 'Boundary: 9,999 VND earns 0 points',
  (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 105) = 0, 'floor(0.9999)');

CALL sp_T_order(106, 6, 3, 0, '2026-06-06 12:00:00');
CALL sp_T_item(106, 3, 1, 10000);
CALL sp_T_deliver(106, '2026-06-08 12:00:00');
CALL sp_T_ok('M2 points', 'Boundary: 10,000 VND earns exactly 1 point (buyer 6 now holds 124)',
  (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 106) = 1 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = 124,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6)));

-- redeem exactly everything, then cancel from Processing
CALL sp_T_order(107, 6, 3, 124, '2026-06-06 13:00:00');
CALL sp_T_item(107, 3, 1, 20000);
CALL sp_T_ok('M2 points', 'Boundary: redeeming ALL 124 points is allowed; total = 20,000 - 12,400 = 7,600',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = 0 AND (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 107) = 7600,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6), ' total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 107)));
UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 107;
UPDATE ORDERS SET Order_Status = 'Cancelled'  WHERE Order_ID = 107;
CALL sp_T_ok('M2 points', 'Cancelling a Processing order refunds the 124 redeemed points',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = 124 AND (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 107) = 0,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6)));
CALL sp_T_expect_error('M2 points', 'Redeeming 125 when only 124 are held is rejected',
  "INSERT INTO ORDERS (Order_ID,Order_Date,Delivery_Address,Payment_Method,Points_Redeemed,Buyer_ID,Seller_ID) VALUES (900,'2026-06-07','a','COD',125,6,3)",
  '%exceeds%');

-- AFTER DELETE ON ORDERS: an empty pending order releases its points
CALL sp_T_order(119, 1, 3, 100, '2026-06-12 10:00:00');
CALL sp_T_ok('M2 points', 'Pending order with 100 redeemed points holds them (500 -> 400)',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 400, 'before delete');
DELETE FROM ORDERS WHERE Order_ID = 119;
CALL sp_T_ok('M2 points', 'Deleting that empty order refunds the points (AFTER DELETE trigger)',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 500,
  CONCAT('reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

-- =====================================================================
-- 8. M2 - ORDERS BEFORE UPDATE: points change and identity rules
-- =====================================================================
CALL sp_T_order(109, 1, 3, 0, '2026-06-03 10:00:00');
CALL sp_T_item(109, 3, 1, 20000);
CALL sp_T_ok('M2 order update', 'Order 109 starts at 20,000 with no points redeemed',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109) = 20000, 'baseline');

UPDATE ORDERS SET Points_Redeemed = 100 WHERE Order_ID = 109;
CALL sp_T_ok('M2 order update', 'Raising Points_Redeemed to 100 recomputes total (10,000) and deducts points (400)',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109) = 10000 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 400,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109), ' reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

CALL sp_T_expect_error('M2 order update', 'Raising redeem beyond available + already redeemed (9999) is rejected',
  "UPDATE ORDERS SET Points_Redeemed = 9999 WHERE Order_ID = 109", '%exceeds%');

UPDATE ORDERS SET Points_Redeemed = 500 WHERE Order_ID = 109;
CALL sp_T_ok('M2 order update', 'Boundary: raising redeem to available(400)+already(100) = 500 is allowed; total floors at 0',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109) = 0 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 0,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109), ' reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

UPDATE ORDERS SET Points_Redeemed = 0 WHERE Order_ID = 109;
CALL sp_T_ok('M2 order update', 'Lowering redeem back to 0 restores total 20,000 and points 500',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109) = 20000 AND (SELECT Reward_Points FROM BUYER WHERE User_ID = 1) = 500,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109), ' reward=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 1)));

CALL sp_T_run('M2 order update', 'Updating a harmless column (address) on a Pending order is accepted',
  "UPDATE ORDERS SET Delivery_Address = '1 New Street, District 3' WHERE Order_ID = 109");
CALL sp_T_ok('M2 order update', '... and does not change the derived values',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 109) = 20000, 'total unchanged');

CALL sp_T_expect_error('M2 order update', 'Buyer_ID of an order cannot be changed',
  "UPDATE ORDERS SET Buyer_ID = 6 WHERE Order_ID = 109", '%cannot be changed%');
CALL sp_T_expect_error('M2 order update', 'Seller_ID of an order cannot be changed',
  "UPDATE ORDERS SET Seller_ID = 8 WHERE Order_ID = 109", '%cannot be changed%');
CALL sp_T_expect_error('M2 order update', 'Order_Date of an order cannot be changed',
  "UPDATE ORDERS SET Order_Date = '2026-06-04 10:00:00' WHERE Order_ID = 109", '%cannot be changed%');

CALL sp_T_item(110, 3, 1, 20000);
CALL sp_T_expect_error('M2 order update', 'Banned buyer cannot raise redeemed points on an existing order',
  "UPDATE ORDERS SET Points_Redeemed = 10 WHERE Order_ID = 110", '%Active buyer account%');

UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 109;
CALL sp_T_expect_error('M2 order update', 'Points_Redeemed can only change while the order is Pending',
  "UPDATE ORDERS SET Points_Redeemed = 10 WHERE Order_ID = 109", '%only be changed while the order is Pending%');

-- =====================================================================
-- 9. M2 - order state machine (constraint 2) on order 113 (buyer 6)
-- =====================================================================
CALL sp_T_order(113, 6, 3, 0, '2026-06-04 10:00:00');
CALL sp_T_item(113, 3, 1, 20000);

CALL sp_T_expect_error('M2 lifecycle', 'Pending -> Delivered Successfully is not a valid jump',
  "UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 113", '%Invalid status change%');
CALL sp_T_expect_error('M2 lifecycle', 'Pending -> In Transit is not a valid jump',
  "UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 113", '%Invalid status change%');
CALL sp_T_run('M2 lifecycle', 'Pending -> Processing accepted',
  "UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 113");
CALL sp_T_expect_error('M2 lifecycle', 'Processing -> Delivered Successfully is not a valid jump',
  "UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 113", '%Invalid status change%');
CALL sp_T_expect_error('M2 lifecycle', 'Processing -> Pending (going back) is rejected',
  "UPDATE ORDERS SET Order_Status = 'Pending' WHERE Order_ID = 113", '%Invalid status change%');
CALL sp_T_run('M2 lifecycle', 'Processing -> In Transit accepted',
  "UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 113");
CALL sp_T_expect_error('M2 lifecycle', 'In Transit order cannot be cancelled (error text fits the 128-char limit)',
  "UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 113", '%cannot be cancelled%');
CALL sp_T_expect_error('M2 lifecycle', 'Delivered requires a tracking row: none exists',
  "UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 113", '%latest tracking status is missing%');

INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Shipper_ID)
VALUES (113, 'Failed Attempt', '2026-06-05 08:00:00', 4);
CALL sp_T_expect_error('M2 lifecycle', 'Delivered requires the LATEST tracking row to be Delivered (latest = Failed Attempt)',
  "UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 113", '%Failed Attempt%');

INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Shipper_ID)
VALUES (113, 'Delivered', '2026-06-05 09:00:00', 4);
SET @b6_before = (SELECT Reward_Points FROM BUYER WHERE User_ID = 6);
CALL sp_T_run('M2 lifecycle', 'In Transit -> Delivered accepted once the latest tracking row is Delivered',
  "UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 113");
CALL sp_T_ok('M2 points', 'Delivering a 20,000 VND order adds exactly 2 points to the buyer',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = @b6_before + 2
  AND (SELECT Points_Earned FROM ORDERS WHERE Order_ID = 113) = 2,
  CONCAT('before=', @b6_before, ' after=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6)));

CALL sp_T_expect_error('M2 lifecycle', 'Delivered is final: cannot be cancelled',
  "UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 113", '%(final)%');
CALL sp_T_expect_error('M2 lifecycle', 'Delivered is final: cannot go back to Pending',
  "UPDATE ORDERS SET Order_Status = 'Pending' WHERE Order_ID = 113", '%(final)%');
CALL sp_T_expect_error('M2 lifecycle', 'Cancelled is final: cannot be re-opened',
  "UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 102", '%(final)%');

CALL sp_T_order(114, 6, 3, 0, '2026-06-04 12:00:00');
CALL sp_T_expect_error('M2 lifecycle', 'An order with no items cannot move to Processing',
  "UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 114", '%has no items%');

-- =====================================================================
-- 10. M2 - voucher validation (constraint 7)
-- =====================================================================
CALL sp_T_expect_error('M2 voucher', 'Expired promotion cannot be used (valid 2025-01-01..2025-02-01)',
  "INSERT INTO USE_VOUCHER VALUES (101,3)", '%is valid%cannot be used%');
CALL sp_T_expect_error('M2 voucher', 'Not-yet-started promotion cannot be used (valid from 2027)',
  "INSERT INTO USE_VOUCHER VALUES (101,5)", '%is valid%cannot be used%');
CALL sp_T_expect_error('M2 voucher', 'A voucher can only be applied to a Pending order (order 100 is Delivered)',
  "INSERT INTO USE_VOUCHER VALUES (100,1)", '%only be applied to a Pending order%');
CALL sp_T_expect_error('M2 voucher', 'Same promotion twice on one order rejected (PK, constraint 9)',
  "INSERT INTO USE_VOUCHER VALUES (103,4)", '%Duplicate entry%');

CALL sp_T_order(115, 6, 3, 0, '2026-06-01 10:00:00');
CALL sp_T_item(115, 1, 1, 1000000);
CALL sp_T_run('M2 voucher', 'Boundary: one-day promotion works on its only day (order dated 2026-06-01)',
  "INSERT INTO USE_VOUCHER VALUES (115,6)");
CALL sp_T_ok('M2 voucher', '... and gives min(100,000, 50,000) off -> total 950,000',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115) = 950000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115)));

CALL sp_T_order(116, 6, 3, 0, '2026-05-31 10:00:00');
CALL sp_T_expect_error('M2 voucher', 'Boundary: day BEFORE the promotion starts is rejected',
  "INSERT INTO USE_VOUCHER VALUES (116,6)", '%is valid%cannot be used%');
CALL sp_T_order(117, 6, 3, 0, '2026-06-02 10:00:00');
CALL sp_T_expect_error('M2 voucher', 'Boundary: day AFTER the promotion ends is rejected',
  "INSERT INTO USE_VOUCHER VALUES (117,6)", '%is valid%cannot be used%');

-- trg_voucher_bu (via sp_CheckVoucherUsage) + trg_voucher_au_total
CALL sp_T_expect_error('M2 voucher', 'UPDATE voucher to an expired promotion is rejected (trg_voucher_bu)',
  "UPDATE USE_VOUCHER SET Promotion_ID = 3 WHERE Order_ID = 115 AND Promotion_ID = 6", '%is valid%cannot be used%');

UPDATE USE_VOUCHER SET Promotion_ID = 1 WHERE Order_ID = 115 AND Promotion_ID = 6;
CALL sp_T_ok('M2 voucher', 'UPDATE voucher on Pending order recomputes total: 1,000,000 - 80,000 = 920,000 (trg_voucher_au_total)',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115) = 920000,
  CONCAT('total=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115)));

-- Moving a voucher between two Pending orders refreshes BOTH orders
CALL sp_T_order(122, 6, 3, 0, '2026-06-01 12:00:00');
CALL sp_T_item(122, 1, 1, 1000000);
UPDATE USE_VOUCHER SET Order_ID = 122 WHERE Order_ID = 115 AND Promotion_ID = 1;
CALL sp_T_ok('M2 voucher', 'Moving a voucher to another Pending order recomputes both orders (trg_voucher_au_total)',
  (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115) = 1000000
  AND (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 122) = 920000,
  CONCAT('o115=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 115), ' o122=', (SELECT Total_Amount FROM ORDERS WHERE Order_ID = 122)));

-- trg_voucher_bu & trg_voucher_bd on non-Pending order
UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 122;
CALL sp_T_expect_error('M2 voucher', 'Voucher cannot be updated on a non-Pending order (trg_voucher_bu)',
  "UPDATE USE_VOUCHER SET Promotion_ID = 2 WHERE Order_ID = 122 AND Promotion_ID = 1", '%Pending%');
CALL sp_T_expect_error('M2 voucher', 'Voucher cannot be deleted from a non-Pending order (trg_voucher_bd)',
  "DELETE FROM USE_VOUCHER WHERE Order_ID = 122 AND Promotion_ID = 1", '%Pending%');

-- =====================================================================
-- 11. M2 - delivery tracking timestamp (constraint 8)
-- =====================================================================
CALL sp_T_order(118, 6, 3, 0, '2026-06-10 10:00:00');
CALL sp_T_item(118, 3, 1, 20000);
CALL sp_T_expect_error('M2 tracking', 'Tracking timestamp one second before Order_Date is rejected',
  "INSERT INTO DELIVERY_TRACKING (Order_ID,Delivery_Status,Status_Timestamp,Shipper_ID) VALUES (118,'Picked Up','2026-06-10 09:59:59',4)",
  '%earlier than Order_Date%');
CALL sp_T_run('M2 tracking', 'Boundary: tracking timestamp equal to Order_Date is accepted',
  "INSERT INTO DELIVERY_TRACKING (Order_ID,Delivery_Status,Status_Timestamp,Shipper_ID) VALUES (118,'Picked Up','2026-06-10 10:00:00',4)");
CALL sp_T_expect_error('M2 tracking', 'UPDATE of a tracking row to before Order_Date is rejected too',
  "UPDATE DELIVERY_TRACKING SET Status_Timestamp = '2026-06-09 00:00:00' WHERE Order_ID = 118",
  '%earlier than Order_Date%');

-- =====================================================================
-- 12. Global consistency: every stored derived value agrees with its formula
-- =====================================================================
CALL sp_T_ok('M2 consistency', 'Every ORDERS.Total_Amount = MAX(0, subtotal - vouchers - 100 x points)',
  (SELECT COUNT(*) FROM ORDERS o
    WHERE o.Total_Amount <> GREATEST(0, fn_OrderSubtotal(o.Order_ID) - fn_OrderVoucherDiscount(o.Order_ID) - o.Points_Redeemed * 100)) = 0,
  'mismatching orders = 0');

CALL sp_T_ok('M2 consistency', 'Every ORDERS.Points_Earned = FLOOR(Total/10,000) if Delivered else 0',
  (SELECT COUNT(*) FROM ORDERS o
    WHERE o.Points_Earned <> IF(o.Order_Status = 'Delivered Successfully', FLOOR(o.Total_Amount / 10000), 0)) = 0,
  'mismatching orders = 0');

CALL sp_T_ok('M2 consistency', 'Every BUYER.Reward_Points = earned(Delivered) - redeemed(not Cancelled)',
  (SELECT COUNT(*) FROM BUYER b
    WHERE b.Reward_Points <> (SELECT COALESCE(SUM(IF(o.Order_Status = 'Delivered Successfully', o.Points_Earned, 0)), 0)
                                   - COALESCE(SUM(IF(o.Order_Status <> 'Cancelled', o.Points_Redeemed, 0)), 0)
                                FROM ORDERS o WHERE o.Buyer_ID = b.User_ID)) = 0,
  'mismatching buyers = 0');

SET @b6_a = (SELECT Reward_Points FROM BUYER WHERE User_ID = 6);
CALL sp_RecalcBuyerPoints(6);
CALL sp_RecalcBuyerPoints(6);
CALL sp_T_ok('M2 consistency', 'sp_RecalcBuyerPoints is idempotent (running it twice changes nothing)',
  (SELECT Reward_Points FROM BUYER WHERE User_ID = 6) = @b6_a,
  CONCAT('before=', @b6_a, ' after=', (SELECT Reward_Points FROM BUYER WHERE User_ID = 6)));

CALL sp_T_ok('M2 consistency', 'Every BUYER still has exactly one CART',
  (SELECT COUNT(*) FROM BUYER b WHERE (SELECT COUNT(*) FROM CART c WHERE c.Buyer_ID = b.User_ID) <> 1) = 0,
  'carts per buyer = 1');

CALL sp_T_ok('M2 consistency', 'No trigger error was truncated by the 128-char MESSAGE_TEXT limit (errno 1647)',
  (SELECT COUNT(*) FROM t_results WHERE Err_No = 1647) = 0,
  'all messages fit');

-- =====================================================================
-- 13. Report
-- =====================================================================
SELECT Seq, Section, Test, Result, Detail FROM t_results ORDER BY Seq;

SELECT SUM(Result = 'PASS') AS Passed,
       SUM(Result = 'FAIL') AS Failed,
       COUNT(*)            AS Total,
       IF(SUM(Result = 'FAIL') = 0, 'ALL TESTS PASSED', 'SOME TESTS FAILED') AS Verdict
  FROM t_results;

SELECT Seq, Section, Test, Detail FROM t_results WHERE Result = 'FAIL' ORDER BY Seq;

DROP PROCEDURE IF EXISTS sp_T_ok;
DROP PROCEDURE IF EXISTS sp_T_expect_error;
DROP PROCEDURE IF EXISTS sp_T_run;
DROP PROCEDURE IF EXISTS sp_T_order;
DROP PROCEDURE IF EXISTS sp_T_item;
DROP PROCEDURE IF EXISTS sp_T_deliver;