-- =====================================================================
-- Automated Verification Suite for Le Mai Minh Hieu (M4, M5, M17)
-- Covers:
--   * M5  : sql/parts/03a_catalog_data.sql (counts, 3-level categories,
--           total participation, multi-role users)
--   * M4  : sql/parts/02a_product_crud.sql (sp_InsertProduct,
--           sp_UpdateProduct, sp_DeleteProduct — positive & negative)
--   * M17 : sql/parts/02f_trigger_review.sql (trg_review_bi/bu verified
--           review rule, trg_review_ai/au/ad Avg_Rating maintenance)
--
-- Prerequisites:
--   Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
--   so schema, programmability, and 03a_catalog_data.sql are loaded.
--
-- Usage (PowerShell):
--   Get-Content -Encoding UTF8 sql\test_hieu_m4_m5_m17.sql | mysql -u root -p --default-character-set=utf8mb4 shopee_vn
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DROP TEMPORARY TABLE IF EXISTS _hieu_test_results;
CREATE TEMPORARY TABLE _hieu_test_results (
  Test_ID   INT AUTO_INCREMENT PRIMARY KEY,
  Module    VARCHAR(10)  NOT NULL,
  Test_Case VARCHAR(120) NOT NULL,
  Result    VARCHAR(10)  NOT NULL,
  Detail    VARCHAR(255) NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_RunHieuTestSuite;

DELIMITER $$

CREATE PROCEDURE sp_RunHieuTestSuite()
BEGIN
  DECLARE v_err_msg      VARCHAR(255) DEFAULT 'NO ERROR';
  DECLARE v_cnt          INT DEFAULT 0;
  DECLARE v_cnt2         INT DEFAULT 0;
  DECLARE v_rating       DECIMAL(3,2) DEFAULT 0.00;
  DECLARE v_rating2      DECIMAL(3,2) DEFAULT 0.00;
  DECLARE v_p1           INT DEFAULT NULL;
  DECLARE v_p2           INT DEFAULT NULL;
  DECLARE v_p3           INT DEFAULT NULL;
  DECLARE v_o1           INT DEFAULT NULL;
  DECLARE v_o2           INT DEFAULT NULL;
  DECLARE v_o3           INT DEFAULT NULL;
  DECLARE v_o4           INT DEFAULT NULL;
  DECLARE v_rev1         INT DEFAULT NULL;
  DECLARE v_rev2         INT DEFAULT NULL;
  DECLARE v_cart1        INT DEFAULT NULL;
  DECLARE v_orig_name    VARCHAR(200);
  DECLARE v_orig_price   DECIMAL(15,0);
  DECLARE v_orig_stock   INT;
  DECLARE v_orig_cat     INT;
  DECLARE v_orig_desc    TEXT;

  DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_err_msg = MESSAGE_TEXT;
  END;

  -- ===================================================================
  -- SECTION 1: M5 — Catalog Seed Data Integrity (03a_catalog_data.sql)
  -- ===================================================================

  -- M5-01: Core table row counts
  SELECT COUNT(*) INTO v_cnt FROM USER;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-01: USER count >= 22', IF(v_cnt >= 22, 'PASS', 'FAIL'), CONCAT('USER=', v_cnt));

  SELECT COUNT(*) INTO v_cnt FROM BUYER;
  SELECT COUNT(*) INTO v_cnt2 FROM CART;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-02: BUYER=9 and 1:1 auto-created CART=9',
          IF(v_cnt = 9 AND v_cnt2 = 9, 'PASS', 'FAIL'),
          CONCAT('BUYER=', v_cnt, ', CART=', v_cnt2));

  SELECT COUNT(*) INTO v_cnt FROM SELLER;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-03: SELLER count = 6 (incl. Inactive Seller 12)',
          IF(v_cnt = 6, 'PASS', 'FAIL'), CONCAT('SELLER=', v_cnt));

  SELECT COUNT(*) INTO v_cnt FROM CATEGORY;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-04: CATEGORY count = 9',
          IF(v_cnt = 9, 'PASS', 'FAIL'), CONCAT('CATEGORY=', v_cnt));

  -- M5-05: 3-level Category hierarchy under Root 1 -> hits 5 categories (1,4,5,8,9)
  WITH RECURSIVE cat_tree AS (
    SELECT Category_ID, 0 AS Depth FROM CATEGORY WHERE Category_ID = 1
    UNION ALL
    SELECT c.Category_ID, ct.Depth + 1
    FROM CATEGORY c JOIN cat_tree ct ON c.Parent_Category_ID = ct.Category_ID
  )
  SELECT COUNT(*), MAX(Depth) INTO v_cnt, v_cnt2 FROM cat_tree;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-05: 3-level Category tree under ID=1 (5 nodes, depth=2)',
          IF(v_cnt = 5 AND v_cnt2 = 2, 'PASS', 'FAIL'),
          CONCAT('nodes=', v_cnt, ', max_depth=', v_cnt2));

  -- M5-06: Total participation: every USER has >= 1 role
  SELECT COUNT(*) INTO v_cnt
  FROM USER u
  LEFT JOIN BUYER b ON b.User_ID = u.User_ID
  LEFT JOIN SELLER s ON s.User_ID = u.User_ID
  LEFT JOIN SHIPPER sh ON sh.User_ID = u.User_ID
  LEFT JOIN ADMINISTRATOR a ON a.User_ID = u.User_ID
  WHERE b.User_ID IS NULL AND s.User_ID IS NULL AND sh.User_ID IS NULL AND a.User_ID IS NULL;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-06: Every USER has >= 1 role (total participation)',
          IF(v_cnt = 0, 'PASS', 'FAIL'), CONCAT('orphan_users=', v_cnt));

  -- M5-07: Total participation: every USER has >= 1 AUDIT_LOG
  SELECT COUNT(*) INTO v_cnt
  FROM USER u
  WHERE NOT EXISTS (SELECT 1 FROM AUDIT_LOG al WHERE al.User_ID = u.User_ID);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-07: Every USER has >= 1 AUDIT_LOG row',
          IF(v_cnt = 0, 'PASS', 'FAIL'), CONCAT('users_without_audit=', v_cnt));

  -- M5-08: Every PRODUCT has >= 1 PRODUCT_IMAGE and >= 1 INSPECT
  SELECT COUNT(*) INTO v_cnt
  FROM PRODUCT p
  WHERE NOT EXISTS (SELECT 1 FROM PRODUCT_IMAGE pi WHERE pi.Product_ID = p.Product_ID)
     OR NOT EXISTS (SELECT 1 FROM INSPECT ins WHERE ins.Product_ID = p.Product_ID);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-08: Every PRODUCT has >= 1 PRODUCT_IMAGE and >= 1 INSPECT',
          IF(v_cnt = 0, 'PASS', 'FAIL'), CONCAT('products_missing_refs=', v_cnt));

  -- M5-09: Every CATEGORY has >= 1 PRODUCT
  SELECT COUNT(*) INTO v_cnt
  FROM CATEGORY c
  WHERE NOT EXISTS (SELECT 1 FROM PRODUCT p WHERE p.Category_ID = c.Category_ID);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M5', 'M5-09: Every CATEGORY has >= 1 PRODUCT',
          IF(v_cnt = 0, 'PASS', 'FAIL'), CONCAT('empty_categories=', v_cnt));

  -- ===================================================================
  -- SECTION 2: M4 — Product CRUD Stored Procedures (02a_product_crud.sql)
  -- ===================================================================

  -- M4-01: Positive — Active owning seller (7) inserts product WITH Image_URL
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(
    7, 7, 8, 'Test M4 Flagship Phone', 12500000, 25,
    'Created by automated M4 test', 'https://cdn.shopee.vn/test/m4-p1.jpg', v_p1
  );
  SELECT COUNT(*) INTO v_cnt FROM PRODUCT WHERE Product_ID = v_p1 AND Seller_ID = 7 AND Unit_Price = 12500000;
  SELECT COUNT(*) INTO v_cnt2 FROM PRODUCT_IMAGE WHERE Product_ID = v_p1 AND Image_URL = 'https://cdn.shopee.vn/test/m4-p1.jpg';
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-01: sp_InsertProduct by owning Seller with Image_URL',
          IF(v_err_msg = 'NO ERROR' AND v_p1 IS NOT NULL AND v_cnt = 1 AND v_cnt2 = 1, 'PASS', 'FAIL'),
          CONCAT('Product_ID=', COALESCE(v_p1, -1), ', err=', v_err_msg));

  -- M4-02: Positive — Active Admin (18) inserts product for Active Seller (8) WITHOUT Image_URL
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(
    18, 8, 7, 'Test M4 Smart Lamp', 850000, 10,
    NULL, '   ', v_p2
  );
  SELECT COUNT(*) INTO v_cnt FROM PRODUCT WHERE Product_ID = v_p2 AND Seller_ID = 8 AND Description IS NULL;
  SELECT COUNT(*) INTO v_cnt2 FROM PRODUCT_IMAGE WHERE Product_ID = v_p2;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-02: sp_InsertProduct by Active Admin without Image_URL',
          IF(v_err_msg = 'NO ERROR' AND v_p2 IS NOT NULL AND v_cnt = 1 AND v_cnt2 = 0, 'PASS', 'FAIL'),
          CONCAT('Product_ID=', COALESCE(v_p2, -1), ', images=', v_cnt2, ', err=', v_err_msg));

  -- M4-03: Negative — NULL RequesterID
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(NULL, 7, 8, 'Should Fail Null Req', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-03: sp_InsertProduct rejects NULL RequesterID',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-04: Negative — Inactive Admin (22) cannot insert
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(22, 7, 8, 'Should Fail Inactive Admin', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-04: sp_InsertProduct rejects Inactive Admin (22)',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-05: Negative — Seller 8 cannot create product for Seller 7
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(8, 7, 8, 'Should Fail Wrong Seller', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-05: sp_InsertProduct rejects non-owning Seller (8 for 7)',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-06: Negative — Target Seller 12 is Inactive (even if Admin 18 requests)
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(18, 12, 1, 'Should Fail Inactive Seller', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-06: sp_InsertProduct rejects Inactive target Seller (12)',
          IF(v_err_msg LIKE 'Seller_ID does not exist or seller account is not Active%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-07: Negative — Non-existent Category_ID
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 999, 'Should Fail Bad Cat', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-07: sp_InsertProduct rejects non-existent Category_ID',
          IF(v_err_msg LIKE 'Category_ID does not exist%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-08: Negative — Blank Product_Name
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, '   ', 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-08: sp_InsertProduct rejects blank Product_Name',
          IF(v_err_msg = 'Product_Name cannot be empty.', 'PASS', 'FAIL'), v_err_msg);

  -- M4-09: Negative — Product_Name > 200 chars
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, REPEAT('A', 201), 100000, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-09: sp_InsertProduct rejects Product_Name > 200 chars',
          IF(v_err_msg LIKE 'Product_Name must not exceed 200 characters%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-10: Negative — Duplicate Product_Name for same Seller
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, 'Test M4 Flagship Phone', 12500000, 10, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-10: sp_InsertProduct rejects duplicate Product_Name per Seller',
          IF(v_err_msg LIKE 'Product_Name already exists for this seller%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-11: Negative — Unit_Price <= 0
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, 'Should Fail Zero Price', 0, 5, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-11: sp_InsertProduct rejects Unit_Price <= 0',
          IF(v_err_msg LIKE 'Unit_Price must be greater than 0 VND%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-12: Negative — Stock_Quantity < 0
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, 'Should Fail Neg Stock', 100000, -1, NULL, NULL, v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-12: sp_InsertProduct rejects Stock_Quantity < 0',
          IF(v_err_msg LIKE 'Stock_Quantity cannot be negative%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-13: Negative — Image_URL > 500 chars
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(7, 7, 8, 'Should Fail Long Img', 100000, 5, NULL, CONCAT('https://a.vn/', REPEAT('x', 500)), v_p3);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-13: sp_InsertProduct rejects Image_URL > 500 chars',
          IF(v_err_msg LIKE 'Image_URL must not exceed 500 characters%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-14: Positive — Owning seller (7) updates v_p1
  SET v_err_msg = 'NO ERROR';
  CALL sp_UpdateProduct(7, v_p1, 4, 'Test M4 Flagship Phone Updated', 11900000, 30, 'Updated desc');
  SELECT COUNT(*) INTO v_cnt
  FROM PRODUCT
  WHERE Product_ID = v_p1
    AND Seller_ID = 7
    AND Category_ID = 4
    AND Product_Name = 'Test M4 Flagship Phone Updated'
    AND Unit_Price = 11900000
    AND Stock_Quantity = 30;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-14: sp_UpdateProduct by owning Seller succeeds & keeps Seller_ID',
          IF(v_err_msg = 'NO ERROR' AND v_cnt = 1, 'PASS', 'FAIL'), v_err_msg);

  -- M4-15: Positive — Active Admin (18) updates Inactive Seller (12)'s Product 17, then restores it
  SELECT Product_Name, Unit_Price, Stock_Quantity, Category_ID, Description
    INTO v_orig_name, v_orig_price, v_orig_stock, v_orig_cat, v_orig_desc
  FROM PRODUCT WHERE Product_ID = 17;

  SET v_err_msg = 'NO ERROR';
  CALL sp_UpdateProduct(18, 17, v_orig_cat, v_orig_name, v_orig_price, 0, 'Temporarily discontinued by Admin');
  SELECT Stock_Quantity INTO v_cnt FROM PRODUCT WHERE Product_ID = 17;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-15: sp_UpdateProduct allows Active Admin on Inactive Seller product',
          IF(v_err_msg = 'NO ERROR' AND v_cnt = 0, 'PASS', 'FAIL'), v_err_msg);

  -- Restore Product 17
  CALL sp_UpdateProduct(18, 17, v_orig_cat, v_orig_name, v_orig_price, v_orig_stock, v_orig_desc);

  -- M4-16: Negative — Inactive Seller (12) cannot update own Product 17
  SET v_err_msg = 'NO ERROR';
  CALL sp_UpdateProduct(12, 17, v_orig_cat, v_orig_name, v_orig_price, 5, v_orig_desc);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-16: sp_UpdateProduct rejects Inactive Seller (12) on own product',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-17: Negative — Non-owning Seller (8) cannot update Seller 7's product
  SET v_err_msg = 'NO ERROR';
  CALL sp_UpdateProduct(8, v_p1, 4, 'Hijack Attempt', 100000, 1, NULL);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-17: sp_UpdateProduct rejects non-owning Seller (8 on 7)',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-18: Negative — Update non-existent Product_ID
  SET v_err_msg = 'NO ERROR';
  CALL sp_UpdateProduct(18, 999999, 1, 'Ghost', 100000, 1, NULL);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-18: sp_UpdateProduct rejects non-existent Product_ID',
          IF(v_err_msg LIKE 'Product_ID does not exist%', 'PASS', 'FAIL'), v_err_msg);

  -- M4-19: Positive — Atomic multi-table delete (CONTAINS + PRODUCT_IMAGE + INSPECT + PRODUCT)
  SET v_err_msg = 'NO ERROR';
  CALL sp_InsertProduct(
    11, 11, 6, 'Test M4 Deletable Item', 299000, 5,
    'Will be deleted atomically', 'https://cdn.shopee.vn/test/m4-del.jpg', v_p3
  );
  SELECT Cart_ID INTO v_cart1 FROM CART WHERE Buyer_ID = 1 LIMIT 1;
  INSERT INTO CONTAINS (Cart_ID, Product_ID, Quantity) VALUES (v_cart1, v_p3, 2);
  INSERT INTO INSPECT  (Admin_ID, Product_ID)          VALUES (18, v_p3);

  CALL sp_DeleteProduct(11, v_p3);
  SELECT
    (SELECT COUNT(*) FROM PRODUCT       WHERE Product_ID = v_p3) +
    (SELECT COUNT(*) FROM PRODUCT_IMAGE WHERE Product_ID = v_p3) +
    (SELECT COUNT(*) FROM CONTAINS      WHERE Product_ID = v_p3) +
    (SELECT COUNT(*) FROM INSPECT       WHERE Product_ID = v_p3)
  INTO v_cnt;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-19: sp_DeleteProduct atomically deletes CONTAINS/IMAGE/INSPECT/PRODUCT',
          IF(v_err_msg = 'NO ERROR' AND v_cnt = 0, 'PASS', 'FAIL'),
          CONCAT('remaining_refs=', v_cnt, ', err=', v_err_msg));

  -- M4-20: Negative — Wrong Seller cannot delete v_p1
  SET v_err_msg = 'NO ERROR';
  CALL sp_DeleteProduct(8, v_p1);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-20: sp_DeleteProduct rejects non-owning Seller (8 on 7)',
          IF(v_err_msg LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err_msg);

  -- ===================================================================
  -- SECTION 3: M17 — Review Triggers & Avg_Rating (02f_trigger_review.sql)
  -- ===================================================================
  -- Setup controlled orders for v_p1 (Seller 7) and v_p2 (Seller 8):
  --   * Order v_o1: Buyer 1 -> v_p1 -> Delivered Successfully
  --   * Order v_o2: Buyer 2 -> v_p1 -> Pending (NOT delivered)
  --   * Order v_o3: Buyer 3 -> v_p1 -> Delivered Successfully
  --   * Also deliver v_p2 to Buyer 3 in a separate order so Buyer 3 is verified for both v_p1 & v_p2.

  START TRANSACTION;

  INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES ('2026-06-01 10:00:00', 'Pending', 'Test Addr 1', 'COD', 0, 1, 7);
  SET v_o1 = LAST_INSERT_ID();
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o1, v_p1, 1, 11900000);
  UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o1;
  UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o1;
  INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
  VALUES (v_o1, 'Delivered', '2026-06-03 14:00:00', 'Delivered OK', 13);
  UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o1;

  INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES ('2026-06-02 10:00:00', 'Pending', 'Test Addr 2', 'COD', 0, 2, 7);
  SET v_o2 = LAST_INSERT_ID();
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o2, v_p1, 1, 11900000);

  INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES ('2026-06-04 10:00:00', 'Pending', 'Test Addr 3', 'E-Wallet', 0, 3, 7);
  SET v_o3 = LAST_INSERT_ID();
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o3, v_p1, 1, 11900000);
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o3, v_p2, 1, 850000);
  UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o3;
  UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o3;
  INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
  VALUES (v_o3, 'Delivered', '2026-06-06 16:00:00', 'Delivered OK', 14);
  UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o3;

  INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
  VALUES ('2026-06-07 10:00:00', 'Pending', 'Test Addr 3', 'E-Wallet', 0, 3, 8);
  SET v_o4 = LAST_INSERT_ID();
  INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o4, v_p2, 1, 850000);
  UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o4;
  UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o4;
  INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
  VALUES (v_o4, 'Delivered', '2026-06-08 16:00:00', 'Delivered OK', 14);
  UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o4;

  -- M4-21 (bonus cross-check): Delete blocked because v_p1 is referenced in HAS_ITEM
  SET v_err_msg = 'NO ERROR';
  CALL sp_DeleteProduct(7, v_p1);
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M4', 'M4-21: sp_DeleteProduct blocks product referenced by HAS_ITEM',
          IF(v_err_msg LIKE 'Cannot delete product referenced by existing orders%', 'PASS', 'FAIL'), v_err_msg);

  -- M17-01: Negative — Buyer 4 (never bought v_p1) tries to insert REVIEW
  SET v_err_msg = 'NO ERROR';
  INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
  VALUES (4, v_p1, 5, 'Unverified buyer review');
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-01: trg_review_bi rejects Buyer who never bought product',
          IF(v_err_msg LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err_msg);

  -- M17-02: Negative — Buyer 2 (only Pending order for v_p1) tries to insert REVIEW
  SET v_err_msg = 'NO ERROR';
  INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
  VALUES (2, v_p1, 4, 'Pending order review');
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-02: trg_review_bi rejects Buyer with only Pending order',
          IF(v_err_msg LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err_msg);

  -- M17-03: Positive — Buyer 1 (Delivered Successfully) inserts 5-star review -> Avg_Rating = 5.00
  SET v_err_msg = 'NO ERROR';
  INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
  VALUES (1, v_p1, 5, 'Great phone!');
  SET v_rev1 = LAST_INSERT_ID();
  SELECT Avg_Rating INTO v_rating FROM PRODUCT WHERE Product_ID = v_p1;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-03: trg_review_ai updates Avg_Rating to 5.00 after 5-star review',
          IF(v_err_msg = 'NO ERROR' AND v_rating = 5.00, 'PASS', 'FAIL'),
          CONCAT('Avg_Rating=', v_rating, ', err=', v_err_msg));

  -- M17-04: Positive — Buyer 3 inserts 4-star review on v_p1 -> Avg_Rating = 4.50
  SET v_err_msg = 'NO ERROR';
  INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
  VALUES (3, v_p1, 4, 'Good value');
  SET v_rev2 = LAST_INSERT_ID();
  SELECT Avg_Rating INTO v_rating FROM PRODUCT WHERE Product_ID = v_p1;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-04: trg_review_ai recomputes Avg_Rating = 4.50 (5 & 4 stars)',
          IF(v_err_msg = 'NO ERROR' AND v_rating = 4.50, 'PASS', 'FAIL'),
          CONCAT('Avg_Rating=', v_rating));

  -- M17-05: Negative — Buyer 1 tries to UPDATE review to v_p2 (not bought by Buyer 1)
  SET v_err_msg = 'NO ERROR';
  UPDATE REVIEW SET Product_ID = v_p2 WHERE Review_ID = v_rev1;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-05: trg_review_bu rejects UPDATE to unverified (Buyer, Product)',
          IF(v_err_msg LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err_msg);

  -- M17-06: Positive — Buyer 3 updates rating 4 -> 2 -> Avg_Rating = 3.50
  SET v_err_msg = 'NO ERROR';
  UPDATE REVIEW SET Rating_Stars = 2 WHERE Review_ID = v_rev2;
  SELECT Avg_Rating INTO v_rating FROM PRODUCT WHERE Product_ID = v_p1;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-06: trg_review_au recalculates Avg_Rating = 3.50 (5 & 2 stars)',
          IF(v_err_msg = 'NO ERROR' AND v_rating = 3.50, 'PASS', 'FAIL'),
          CONCAT('Avg_Rating=', v_rating));

  -- M17-07: Positive — Buyer 3 moves review from v_p1 -> v_p2 (verified for both)
  --         Expected: v_p1 Avg_Rating = 5.00, v_p2 Avg_Rating = 2.00
  SET v_err_msg = 'NO ERROR';
  UPDATE REVIEW SET Product_ID = v_p2 WHERE Review_ID = v_rev2;
  SELECT Avg_Rating INTO v_rating  FROM PRODUCT WHERE Product_ID = v_p1;
  SELECT Avg_Rating INTO v_rating2 FROM PRODUCT WHERE Product_ID = v_p2;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-07: trg_review_au recalculates both OLD & NEW Product_ID on move',
          IF(v_err_msg = 'NO ERROR' AND v_rating = 5.00 AND v_rating2 = 2.00, 'PASS', 'FAIL'),
          CONCAT('v_p1=', v_rating, ', v_p2=', v_rating2, ', err=', v_err_msg));

  -- M17-08: Positive — Delete last review on v_p1 -> Avg_Rating resets to 0.00
  SET v_err_msg = 'NO ERROR';
  DELETE FROM REVIEW WHERE Review_ID = v_rev1;
  SELECT Avg_Rating INTO v_rating FROM PRODUCT WHERE Product_ID = v_p1;
  INSERT INTO _hieu_test_results (Module, Test_Case, Result, Detail)
  VALUES ('M17', 'M17-08: trg_review_ad resets Avg_Rating to 0.00 when last review deleted',
          IF(v_err_msg = 'NO ERROR' AND v_rating = 0.00, 'PASS', 'FAIL'),
          CONCAT('Avg_Rating=', v_rating));

  ROLLBACK;

  CALL sp_DeleteProduct(18, v_p1);
  CALL sp_DeleteProduct(18, v_p2);

END$$

DELIMITER ;

CALL sp_RunHieuTestSuite();
DROP PROCEDURE IF EXISTS sp_RunHieuTestSuite;

-- Print detailed results and overall summary
SELECT Test_ID, Module, Test_Case, Result, Detail
FROM _hieu_test_results
ORDER BY Test_ID;

SELECT
  COUNT(*) AS Total_Tests,
  SUM(Result = 'PASS') AS Passed,
  SUM(Result = 'FAIL') AS Failed
FROM _hieu_test_results;

DROP TEMPORARY TABLE IF EXISTS _hieu_test_results;
