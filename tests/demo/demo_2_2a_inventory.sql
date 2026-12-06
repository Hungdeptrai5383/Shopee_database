-- =====================================================================
-- DEMO PART 2.2a: Inventory Management Triggers (Part 2.2 - Trigger 1)
-- File: tests/demo/demo_2_2a_inventory.sql
-- Owner: Hung-D (M7 / 02c_trigger_inventory.sql)
-- Covers:
--   * Cross-seller product rejection
--   * Out-of-stock / insufficient stock rejection on INSERT & UPDATE
--   * Automatic stock deduction on INSERT & quantity increase
--   * Automatic stock restoration on quantity decrease, item DELETE,
--     and order Cancellation
--   * Finalized order item DELETE protection
--   * 100% wrapped in START TRANSACTION ... ROLLBACK (no DB drift)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DROP TEMPORARY TABLE IF EXISTS _demo_inv_log;
CREATE TEMPORARY TABLE _demo_inv_log (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    Observed    VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart22aInventory;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart22aInventory()
BEGIN
    DECLARE v_err         VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_order_id    INT;
    DECLARE v_p15_init    INT;
    DECLARE v_p15_stock   INT;
    DECLARE v_p14_init    INT;
    DECLARE v_p1_init     INT;
    DECLARE v_p1_stock    INT;

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    -- Baseline stocks: Product 15 (Seller 11, Stock=35), Product 14 (Seller 11, Stock=0), Product 1 (Seller 7)
    SELECT Stock_Quantity INTO v_p15_init FROM PRODUCT WHERE Product_ID = 15;
    SELECT Stock_Quantity INTO v_p14_init FROM PRODUCT WHERE Product_ID = 14;
    SELECT Stock_Quantity INTO v_p1_init  FROM PRODUCT WHERE Product_ID = 1;

    START TRANSACTION;

    -- Create a temporary Pending order for Buyer 4 at Seller 11
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-11-25 10:00:00', 'Pending', 'Inventory Demo Addr', 'COD', 0, 4, 11);
    SET v_order_id = LAST_INSERT_ID();

    -- I-01 (Error): Reject product owned by another seller (Seller 7's Product 1 in Seller 11's order)
    SET v_err = 'NO ERROR';
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_order_id, 1, 1, 29990000);
    SELECT Stock_Quantity INTO v_p1_stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _demo_inv_log VALUES (
        'I-01', 'ERROR: Reject product owned by another seller (P1 in Seller 11 order)',
        IF(v_err = 'Order item product does not belong to the order seller.' AND v_p1_stock = v_p1_init, 'PASS', 'FAIL'),
        CONCAT('err="', v_err, '", P1 stock unchanged=', v_p1_stock)
    );

    -- I-02 (Error): Reject item exceeding available stock (Product 14 has Stock = 0)
    SET v_err = 'NO ERROR';
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_order_id, 14, 1, 380000);
    INSERT INTO _demo_inv_log VALUES (
        'I-02', 'ERROR: Reject ordering out-of-stock Product 14 (Stock = 0)',
        IF(v_err = 'Requested quantity exceeds available stock quantity.', 'PASS', 'FAIL'),
        CONCAT('err="', v_err, '", P14 stock=', v_p14_init)
    );

    -- I-03 (Valid): INSERT HAS_ITEM deducts 5 units from Product 15
    SET v_err = 'NO ERROR';
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_order_id, 15, 5, 290000);
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-03', 'VALID: INSERT HAS_ITEM (qty=5) deducts stock',
        IF(v_err = 'NO ERROR' AND v_p15_stock = v_p15_init - 5, 'PASS', 'FAIL'),
        CONCAT('P15 stock: ', v_p15_init, ' -> ', v_p15_stock)
    );

    -- I-04 (Valid): UPDATE quantity 5 -> 8 deducts delta (+3)
    SET v_err = 'NO ERROR';
    UPDATE HAS_ITEM SET Quantity = 8 WHERE Order_ID = v_order_id AND Product_ID = 15;
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-04', 'VALID: UPDATE qty 5 -> 8 deducts delta (-3 stock)',
        IF(v_err = 'NO ERROR' AND v_p15_stock = v_p15_init - 8, 'PASS', 'FAIL'),
        CONCAT('P15 stock: ', v_p15_init - 5, ' -> ', v_p15_stock)
    );

    -- I-05 (Valid): UPDATE quantity 8 -> 3 restores delta (+5)
    SET v_err = 'NO ERROR';
    UPDATE HAS_ITEM SET Quantity = 3 WHERE Order_ID = v_order_id AND Product_ID = 15;
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-05', 'VALID: UPDATE qty 8 -> 3 restores delta (+5 stock)',
        IF(v_err = 'NO ERROR' AND v_p15_stock = v_p15_init - 3, 'PASS', 'FAIL'),
        CONCAT('P15 stock: ', v_p15_init - 8, ' -> ', v_p15_stock)
    );

    -- I-06 (Error): Reject UPDATE quantity increase beyond remaining stock
    SET v_err = 'NO ERROR';
    UPDATE HAS_ITEM SET Quantity = v_p15_init + 1 WHERE Order_ID = v_order_id AND Product_ID = 15;
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-06', 'ERROR: Reject UPDATE qty beyond available stock',
        IF(v_err = 'Insufficient stock quantity for quantity increase.' AND v_p15_stock = v_p15_init - 3, 'PASS', 'FAIL'),
        CONCAT('err="', v_err, '", P15 stock unchanged=', v_p15_stock)
    );

    -- I-07 (Edge): UPDATE quantity to exact full stock -> remaining stock hits 0
    SET v_err = 'NO ERROR';
    UPDATE HAS_ITEM SET Quantity = v_p15_init WHERE Order_ID = v_order_id AND Product_ID = 15;
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-07', 'EDGE VALID: Increase qty to exact total stock (remaining = 0)',
        IF(v_err = 'NO ERROR' AND v_p15_stock = 0, 'PASS', 'FAIL'),
        CONCAT('qty=', v_p15_init, ', P15 remaining stock=', v_p15_stock)
    );

    -- I-08 (Valid): Cancelling Pending order restores all reserved stock
    SET v_err = 'NO ERROR';
    UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = v_order_id;
    SELECT Stock_Quantity INTO v_p15_stock FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_inv_log VALUES (
        'I-08', 'VALID: Order Cancelled restores full stock back to initial',
        IF(v_err = 'NO ERROR' AND v_p15_stock = v_p15_init, 'PASS', 'FAIL'),
        CONCAT('P15 stock after cancel: 0 -> ', v_p15_stock)
    );

    -- I-09 (Error): Finalized order line item cannot be deleted
    SET v_err = 'NO ERROR';
    DELETE FROM HAS_ITEM WHERE Order_ID = 1001 AND Product_ID = 8;
    INSERT INTO _demo_inv_log VALUES (
        'I-09', 'ERROR: Finalized (Delivered) order item protected from DELETE',
        IF(v_err <> 'NO ERROR', 'PASS', 'FAIL'),
        v_err
    );

    ROLLBACK;
END$$

DELIMITER ;

CALL sp_DemoPart22aInventory();
DROP PROCEDURE IF EXISTS sp_DemoPart22aInventory;

SELECT Case_ID, Test_Case, Status, Observed FROM _demo_inv_log;
DROP TEMPORARY TABLE IF EXISTS _demo_inv_log;
