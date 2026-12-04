-- =====================================================================
-- Standalone M2 Verification Suite (Owner: Hung-P)
-- Run AFTER 01_create_tables.sql and 02b_triggers_order_derived.sql
-- Tests: trg_buyer_ai_create_cart, Total_Amount, voucher caps,
--        Points_Redeemed, Points_Earned, BUYER.Reward_Points,
--        order state machine, and constraints 2, 5, 7, 8.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- Clean test data safely (in reverse FK order)
SET FOREIGN_KEY_CHECKS = 0;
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

-- =====================================================================
-- 1. Seed Minimal Baseline Fixtures
-- =====================================================================
INSERT INTO USER (User_ID, Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At, Account_Status) VALUES
  (1, 'buyer.active@test.vn', REPEAT('a', 32), 'Minh', 'Nguyen', 'Ho Chi Minh City', '2000-01-01', '2025-01-01 10:00:00', 'Active'),
  (2, 'buyer.banned@test.vn', REPEAT('b', 32), 'Lan',  'Tran',   'Ho Chi Minh City', '2000-05-10', '2025-01-01 10:00:00', 'Banned'),
  (3, 'seller.one@test.vn',   REPEAT('c', 32), 'Huy',  'Pham',   'Ho Chi Minh City', '1998-03-15', '2025-01-01 10:00:00', 'Active'),
  (4, 'shipper.one@test.vn',  REPEAT('d', 32), 'Tuan', 'Le',     'Ho Chi Minh City', '1997-07-20', '2025-01-01 10:00:00', 'Active');

-- Buyers start with 0 points because Reward_Points is strictly derived from ORDERS
-- Inserting into BUYER automatically fires trg_buyer_ai_create_cart
INSERT INTO BUYER (User_ID, Membership_Tier, Reward_Points) VALUES
  (1, 'Member', 0),
  (2, 'Member', 0);

INSERT INTO SELLER (User_ID, Shop_Name, Activation_Date) VALUES
  (3, 'Test Tech Shop', '2025-01-02');

INSERT INTO SHIPPER (User_ID, Vehicle_Type, Service_Area) VALUES
  (4, 'Motorbike', 'District 1');

INSERT INTO CATEGORY (Category_ID, Category_Name) VALUES
  (1, 'Electronics');

INSERT INTO PRODUCT (Product_ID, Product_Name, Unit_Price, Stock_Quantity, Seller_ID, Category_ID) VALUES
  (1, 'Mechanical Keyboard', 1000000, 50, 3, 1),
  (2, 'Wireless Mouse',       250000, 50, 3, 1);

INSERT INTO PROMOTION (Promotion_ID, Program_Name, Discount_Percentage, Max_Discount_Value, Start_Date, End_Date) VALUES
  (1, 'Sale 10% Cap 80k', 10.00,  80000, '2026-01-01', '2026-12-31'),
  (2, 'Flat 50% Cap 50k', 50.00,  50000, '2026-01-01', '2026-12-31'),
  (3, 'Expired Promo',    20.00, 100000, '2025-01-01', '2025-02-01');

-- =====================================================================
-- 2. Positive Lifecycle Tests (Assertions via SELECT)
-- =====================================================================

-- TEST 1: Verify trg_buyer_ai_create_cart created 1 cart per buyer
SELECT 'TEST 1: Auto CART creation' AS Test_Case,
       COUNT(*) AS Cart_Count,
       IF(COUNT(*) = 2, 'PASS', 'FAIL') AS Result
  FROM CART;

-- SEED ORDER #100: Deliver a 5,000,000 VND order so Buyer #1 legitimately earns 500 points
INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
VALUES (100, '2026-05-01 10:00:00', 'Pending', '162 D1, HCMC', 'Bank Transfer', 0, 1, 3);

INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (100, 1, 5, 1000000);
UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 100;
UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 100;

INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
VALUES (100, 'Delivered', '2026-05-03 12:00:00', 'Delivered', 4);

UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 100;

-- TEST 2: Create Pending Order #1 redeeming 200 of Buyer #1's 500 earned points (20,000 VND)
-- Expected: Total_Amount = 0, Points_Earned = 0, Buyer #1 Reward_Points = 500 - 200 = 300
INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
VALUES (1, '2026-06-15 10:00:00', 'Pending', '162 D1, HCMC', 'E-Wallet', 200, 1, 3);

SELECT 'TEST 2: Pending Order + Points Redeemed Deduction' AS Test_Case,
       o.Total_Amount, o.Points_Earned, b.Reward_Points AS Buyer_Points,
       IF(o.Total_Amount = 0 AND o.Points_Earned = 0 AND b.Reward_Points = 300, 'PASS', 'FAIL') AS Result
  FROM ORDERS o JOIN BUYER b ON o.Buyer_ID = b.User_ID
 WHERE o.Order_ID = 1;

-- TEST 3: Insert items into HAS_ITEM (1x 1,000,000 + 2x 250,000 = 1,500,000 subtotal)
-- Expected: Total_Amount = 1,500,000 - 20,000 = 1,480,000; Points_Earned = 0 (until Delivered)
INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES
  (1, 1, 1, 1000000),
  (1, 2, 2,  250000);

SELECT 'TEST 3: HAS_ITEM Insert -> Total_Amount' AS Test_Case,
       Total_Amount, Points_Earned,
       IF(Total_Amount = 1480000 AND Points_Earned = 0, 'PASS', 'FAIL') AS Result
  FROM ORDERS WHERE Order_ID = 1;

-- TEST 4: Apply two vouchers to Order #1
-- Promo 1: 10% of 1,500,000 = 150,000 -> capped at 80,000
-- Promo 2: 50% of 1,500,000 = 750,000 -> capped at 50,000
-- Total voucher discount = 130,000; Points discount = 20,000
-- Expected Total_Amount = 1,500,000 - 130,000 - 20,000 = 1,350,000
INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (1, 1), (1, 2);

SELECT 'TEST 4: Multiple Capped Vouchers -> Total_Amount' AS Test_Case,
       Total_Amount,
       IF(Total_Amount = 1350000, 'PASS', 'FAIL') AS Result
  FROM ORDERS WHERE Order_ID = 1;

-- TEST 5: Update item quantity (Mouse 2 -> 1 => Subtotal = 1,250,000)
-- Promo 1: 10% of 1,250,000 = 125,000 -> capped at 80,000
-- Promo 2: 50% of 1,250,000 = 625,000 -> capped at 50,000
-- Expected Total_Amount = 1,250,000 - 130,000 - 20,000 = 1,100,000
UPDATE HAS_ITEM SET Quantity = 1 WHERE Order_ID = 1 AND Product_ID = 2;

SELECT 'TEST 5: HAS_ITEM Update -> Recalculated Total_Amount' AS Test_Case,
       Total_Amount,
       IF(Total_Amount = 1100000, 'PASS', 'FAIL') AS Result
  FROM ORDERS WHERE Order_ID = 1;

-- TEST 6: Advance Order #1 through lifecycle to Delivered Successfully
-- Expected: Points_Earned = FLOOR(1,100,000 / 10,000) = 110
--           Buyer #1 Reward_Points = 300 + 110 = 410
UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 1;
UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 1;

INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
VALUES (1, 'Delivered', '2026-06-17 14:30:00', 'Handed to buyer', 4);

UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 1;

SELECT 'TEST 6: Delivered Order -> Points_Earned & Buyer Reward_Points' AS Test_Case,
       o.Total_Amount, o.Points_Earned, b.Reward_Points AS Buyer_Points,
       IF(o.Points_Earned = 110 AND b.Reward_Points = 410, 'PASS', 'FAIL') AS Result
  FROM ORDERS o JOIN BUYER b ON o.Buyer_ID = b.User_ID
 WHERE o.Order_ID = 1;

-- TEST 7: Create Order #2 with 100 redeemed points (Buyer points: 410 -> 310), then Cancel from Processing
-- Expected: Order_Status = 'Cancelled', Points_Earned = 0, Buyer points refunded back to 410
INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
VALUES (2, '2026-06-20 09:00:00', 'Pending', '162 D1, HCMC', 'COD', 100, 1, 3);

INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (2, 2, 1, 250000);
UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 2;
UPDATE ORDERS SET Order_Status = 'Cancelled'  WHERE Order_ID = 2;

SELECT 'TEST 7: Cancel Processing Order -> Refund Redeemed Points' AS Test_Case,
       o.Order_Status, o.Points_Earned, b.Reward_Points AS Buyer_Points,
       IF(o.Order_Status = 'Cancelled' AND o.Points_Earned = 0 AND b.Reward_Points = 410, 'PASS', 'FAIL') AS Result
  FROM ORDERS o JOIN BUYER b ON o.Buyer_ID = b.User_ID
 WHERE o.Order_ID = 2;

-- =====================================================================
-- 3. Negative Validation Tests (Catching Expected SIGNAL 45000 Errors)
-- =====================================================================
DROP PROCEDURE IF EXISTS sp_TestM2NegativeCases;
DELIMITER $$
CREATE PROCEDURE sp_TestM2NegativeCases()
BEGIN
  DECLARE v_err_msg VARCHAR(255) DEFAULT 'NO ERROR';
  DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_err_msg = MESSAGE_TEXT;
  END;

  -- NEG 1: Banned buyer redeeming points (Constraint 5)
  SET v_err_msg = 'NO ERROR';
  INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES (99, '2026-06-21 10:00:00', 'Pending', 'Addr', 'COD', 50, 2, 3);
  SELECT 'NEG 1: Banned Buyer Redeems Points' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;

  -- NEG 2: Redeeming more points than available (Constraint 5)
  SET v_err_msg = 'NO ERROR';
  INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES (99, '2026-06-21 10:00:00', 'Pending', 'Addr', 'COD', 9999, 1, 3);
  SELECT 'NEG 2: Over-Redeem Points' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;

  -- NEG 3: Cancelling an already Delivered order (Constraint 2)
  SET v_err_msg = 'NO ERROR';
  UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 1;
  SELECT 'NEG 3: Cancel Delivered Order' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;

  -- NEG 4: Expired promotion on order date (Constraint 7)
  SET v_err_msg = 'NO ERROR';
  INSERT INTO ORDERS (Order_ID, Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES (3, '2026-06-21 10:00:00', 'Pending', 'Addr', 'COD', 0, 1, 3);
  INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (3, 3);
  SELECT 'NEG 4: Expired Voucher' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;

  -- NEG 5: Delivery tracking timestamp earlier than Order_Date (Constraint 8)
  SET v_err_msg = 'NO ERROR';
  INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Shipper_ID)
  VALUES (3, 'Picked Up', '2026-06-20 08:00:00', 4);
  SELECT 'NEG 5: Tracking Earlier Than Order_Date' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;

  -- NEG 6: Marking Delivered Successfully without Delivered tracking row
  SET v_err_msg = 'NO ERROR';
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (3, 1, 1, 1000000);
  UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 3;
  UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 3;
  UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 3;
  SELECT 'NEG 6: Deliver Without Delivered Tracking' AS Test_Case, v_err_msg AS Caught_Error,
         IF(v_err_msg <> 'NO ERROR', 'PASS', 'FAIL') AS Result;
END$$
DELIMITER ;

CALL sp_TestM2NegativeCases();
DROP PROCEDURE IF EXISTS sp_TestM2NegativeCases;