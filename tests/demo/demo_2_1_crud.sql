-- =====================================================================
-- DEMO PART 2.1: Product CRUD Stored Procedures (1.0 pt)
-- File: tests/demo/demo_2_1_crud.sql
-- Owner: Hieu (M4)
-- Covers: sp_InsertProduct, sp_UpdateProduct, sp_DeleteProduct
--   * Valid create -> update -> atomic multi-table delete
--   * Admin delegation on Inactive Seller's product (restored after)
--   * Authorization, validation, duplicate, and order-history blocking
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DROP TEMPORARY TABLE IF EXISTS _demo_crud_log;
CREATE TEMPORARY TABLE _demo_crud_log (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    Detail      VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart21Crud;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart21Crud()
BEGIN
    DECLARE v_err        VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_p1         INT DEFAULT NULL;
    DECLARE v_p_tmp      INT DEFAULT NULL;
    DECLARE v_cart1      INT DEFAULT NULL;
    DECLARE v_cnt        INT DEFAULT 0;
    DECLARE v_img_cnt    INT DEFAULT 0;
    DECLARE v_orig_name  VARCHAR(200);
    DECLARE v_orig_price DECIMAL(15,0);
    DECLARE v_orig_stock INT;
    DECLARE v_orig_cat   INT;
    DECLARE v_orig_desc  TEXT;

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    -- C-01 (Valid): Active owning Seller 11 creates product with Image_URL
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(
        11, 11, 2, 'Demo CRUD Silk Bag', 450000, 12,
        'Temporary product for Part 2.1 CRUD demo',
        'https://cdn.shopeevn.example/demo/crud-bag.jpg',
        v_p1
    );
    SELECT COUNT(*) INTO v_cnt     FROM PRODUCT       WHERE Product_ID = v_p1 AND Unit_Price = 450000;
    SELECT COUNT(*) INTO v_img_cnt FROM PRODUCT_IMAGE WHERE Product_ID = v_p1;
    INSERT INTO _demo_crud_log VALUES (
        'C-01', 'VALID: sp_InsertProduct (Seller 11 + Image_URL)',
        IF(v_err = 'NO ERROR' AND v_cnt = 1 AND v_img_cnt = 1, 'PASS', 'FAIL'),
        CONCAT('New Product_ID=', COALESCE(v_p1, -1), ', images=', v_img_cnt)
    );

    -- C-02 (Valid): Owning Seller 11 updates product name, price, stock, category
    SET v_err = 'NO ERROR';
    CALL sp_UpdateProduct(
        11, v_p1, 6, 'Demo CRUD Silk Bag (Updated)', 490000, 15,
        'Updated via sp_UpdateProduct'
    );
    SELECT COUNT(*) INTO v_cnt
    FROM PRODUCT
    WHERE Product_ID = v_p1
      AND Seller_ID = 11
      AND Category_ID = 6
      AND Product_Name = 'Demo CRUD Silk Bag (Updated)'
      AND Unit_Price = 490000
      AND Stock_Quantity = 15;
    INSERT INTO _demo_crud_log VALUES (
        'C-02', 'VALID: sp_UpdateProduct updates fields & keeps Seller_ID',
        IF(v_err = 'NO ERROR' AND v_cnt = 1, 'PASS', 'FAIL'),
        CONCAT('Product_ID=', v_p1, ', price=490000, stock=15, cat=6')
    );

    -- C-03 (Edge/Valid): Atomic multi-table delete (CONTAINS + IMAGE + INSPECT + PRODUCT)
    SELECT Cart_ID INTO v_cart1 FROM CART WHERE Buyer_ID = 1 LIMIT 1;
    INSERT INTO CONTAINS (Cart_ID, Product_ID, Quantity) VALUES (v_cart1, v_p1, 2);
    INSERT INTO INSPECT  (Admin_ID, Product_ID)          VALUES (18, v_p1);

    SET v_err = 'NO ERROR';
    CALL sp_DeleteProduct(11, v_p1);
    SELECT (SELECT COUNT(*) FROM PRODUCT       WHERE Product_ID = v_p1)
         + (SELECT COUNT(*) FROM PRODUCT_IMAGE WHERE Product_ID = v_p1)
         + (SELECT COUNT(*) FROM CONTAINS      WHERE Product_ID = v_p1)
         + (SELECT COUNT(*) FROM INSPECT       WHERE Product_ID = v_p1)
      INTO v_cnt;
    INSERT INTO _demo_crud_log VALUES (
        'C-03', 'EDGE VALID: sp_DeleteProduct atomically cleans 4 tables',
        IF(v_err = 'NO ERROR' AND v_cnt = 0, 'PASS', 'FAIL'),
        CONCAT('Deleted Product_ID=', v_p1, ', remaining_refs_across_4_tables=', v_cnt)
    );

    -- C-04 (Valid — Admin delegation): Active Admin 18 updates Inactive Seller 12's Product 17
    SELECT Product_Name, Unit_Price, Stock_Quantity, Category_ID, Description
      INTO v_orig_name, v_orig_price, v_orig_stock, v_orig_cat, v_orig_desc
      FROM PRODUCT WHERE Product_ID = 17;

    SET v_err = 'NO ERROR';
    CALL sp_UpdateProduct(18, 17, v_orig_cat, v_orig_name, v_orig_price, 0, 'Discontinued by Admin');
    SELECT Stock_Quantity INTO v_cnt FROM PRODUCT WHERE Product_ID = 17;
    INSERT INTO _demo_crud_log VALUES (
        'C-04', 'VALID: Active Admin (18) updates Inactive Seller (12) Product 17',
        IF(v_err = 'NO ERROR' AND v_cnt = 0, 'PASS', 'FAIL'),
        CONCAT('Product 17 stock temporarily set to ', v_cnt, ' then restored to ', v_orig_stock)
    );
    -- Restore Product 17 cleanly
    CALL sp_UpdateProduct(18, 17, v_orig_cat, v_orig_name, v_orig_price, v_orig_stock, v_orig_desc);

    -- C-05 (Error — Authorization): Non-owning Seller 8 cannot create for Seller 7
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(8, 7, 8, 'Unauthorized Listing', 100000, 5, NULL, NULL, v_p_tmp);
    INSERT INTO _demo_crud_log VALUES (
        'C-05', 'ERROR: Non-owning Seller (8) blocked creating for Seller 7',
        IF(v_err LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err
    );

    -- C-06 (Error — Inactive target): Admin 18 cannot create for Inactive Seller 12
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(18, 12, 1, 'Inactive Seller Item', 100000, 5, NULL, NULL, v_p_tmp);
    INSERT INTO _demo_crud_log VALUES (
        'C-06', 'ERROR: sp_InsertProduct rejects Inactive target Seller (12)',
        IF(v_err LIKE 'Seller_ID does not exist or seller account is not Active%', 'PASS', 'FAIL'), v_err
    );

    -- C-07 (Error — Duplicate name per seller)
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(7, 7, 8, 'iPhone 15 Pro Max 256GB VN/A', 29990000, 10, NULL, NULL, v_p_tmp);
    INSERT INTO _demo_crud_log VALUES (
        'C-07', 'ERROR: Duplicate Product_Name for same Seller rejected',
        IF(v_err LIKE 'Product_Name already exists for this seller%', 'PASS', 'FAIL'), v_err
    );

    -- C-08 (Error — Invalid Unit_Price <= 0)
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(7, 7, 8, 'Zero Price Demo', 0, 5, NULL, NULL, v_p_tmp);
    INSERT INTO _demo_crud_log VALUES (
        'C-08', 'ERROR: Unit_Price <= 0 rejected with specific message',
        IF(v_err LIKE 'Unit_Price must be greater than 0 VND%', 'PASS', 'FAIL'), v_err
    );

    -- C-09 (Error — Negative Stock_Quantity)
    SET v_err = 'NO ERROR';
    CALL sp_InsertProduct(7, 7, 8, 'Neg Stock Demo', 100000, -5, NULL, NULL, v_p_tmp);
    INSERT INTO _demo_crud_log VALUES (
        'C-09', 'ERROR: Stock_Quantity < 0 rejected with specific message',
        IF(v_err LIKE 'Stock_Quantity cannot be negative%', 'PASS', 'FAIL'), v_err
    );

    -- C-10 (Error — Inactive Seller cannot update own product)
    SET v_err = 'NO ERROR';
    CALL sp_UpdateProduct(12, 17, v_orig_cat, v_orig_name, v_orig_price, 10, v_orig_desc);
    INSERT INTO _demo_crud_log VALUES (
        'C-10', 'ERROR: Inactive Seller (12) blocked updating own Product 17',
        IF(v_err LIKE 'Unauthorized:%', 'PASS', 'FAIL'), v_err
    );

    -- C-11 (Error — Order history protection on delete)
    SET v_err = 'NO ERROR';
    CALL sp_DeleteProduct(7, 1);
    INSERT INTO _demo_crud_log VALUES (
        'C-11', 'ERROR: sp_DeleteProduct blocks Product 1 referenced by ORDERS',
        IF(v_err LIKE 'Cannot delete product referenced by existing orders%', 'PASS', 'FAIL'), v_err
    );
END$$

DELIMITER ;

CALL sp_DemoPart21Crud();
DROP PROCEDURE IF EXISTS sp_DemoPart21Crud;

SELECT Case_ID, Test_Case, Status, Detail FROM _demo_crud_log;
DROP TEMPORARY TABLE IF EXISTS _demo_crud_log;
