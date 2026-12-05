-- Regression checks for inventory triggers and product search.
-- Prerequisite: run scripts/run_all.ps1 (or scripts/run_all.sh) to create and seed shopee_vn.
-- Inventory fixtures run in a transaction and are rolled back. Search calls are read-only.

USE shopee_vn;
SET NAMES utf8mb4;

DROP PROCEDURE IF EXISTS sp_TestHungDM7M8;
DROP TEMPORARY TABLE IF EXISTS _hungd_test_results;

CREATE TEMPORARY TABLE _hungd_test_results (
    Test_ID   INT AUTO_INCREMENT PRIMARY KEY,
    Module    VARCHAR(10)  NOT NULL,
    Test_Case VARCHAR(120) NOT NULL,
    Result    VARCHAR(10)  NOT NULL,
    Detail    VARCHAR(255) NULL
) ENGINE=MEMORY;

DELIMITER $$

CREATE PROCEDURE sp_TestHungDM7M8()
BEGIN
    DECLARE v_OrderID INT;
    DECLARE v_CancelOrderID INT;
    DECLARE v_StockOrderID INT;
    DECLARE v_SameSellerOrderID INT;
    DECLARE v_OtherSellerOrderID INT;
    DECLARE v_DeliveredOrderID INT;
    DECLARE v_OriginalStock INT;
    DECLARE v_Product2Stock INT;
    DECLARE v_Product5Stock INT;
    DECLARE v_Product14Stock INT;
    DECLARE v_Stock INT;
    DECLARE v_Stock2 INT;
    DECLARE v_Quantity INT;
    DECLARE v_Quantity2 INT;
    DECLARE v_ShipperID INT;
    DECLARE v_ItemCount INT;
    DECLARE v_Error VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_Error2 VARCHAR(255) DEFAULT 'NO ERROR';

    SELECT Stock_Quantity
      INTO v_OriginalStock
      FROM PRODUCT
     WHERE Product_ID = 1;
    SELECT Stock_Quantity
      INTO v_Product2Stock
      FROM PRODUCT
     WHERE Product_ID = 2;
    SELECT Stock_Quantity
      INTO v_Product5Stock
      FROM PRODUCT
     WHERE Product_ID = 5;
    SELECT Stock_Quantity
      INTO v_Product14Stock
      FROM PRODUCT
     WHERE Product_ID = 14;
    SELECT User_ID
      INTO v_ShipperID
      FROM SHIPPER
     ORDER BY User_ID
     LIMIT 1;

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 10:00:00', 'Pending', 'M7 test address', 'COD',
        0, 1, 7
    );
    SET v_OrderID = LAST_INSERT_ID();

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 11:00:00', 'Pending', 'M7 cancellation test address', 'COD',
        0, 1, 7
    );
    SET v_CancelOrderID = LAST_INSERT_ID();

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 12:00:00', 'Pending', 'M7 stock test address', 'COD',
        0, 1, 11
    );
    SET v_StockOrderID = LAST_INSERT_ID();

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 13:00:00', 'Pending', 'M7 same seller move address', 'COD',
        0, 1, 7
    );
    SET v_SameSellerOrderID = LAST_INSERT_ID();

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 14:00:00', 'Pending', 'M7 other seller move address', 'COD',
        0, 1, 8
    );
    SET v_OtherSellerOrderID = LAST_INSERT_ID();

    INSERT INTO ORDERS (
        Order_Date, Order_Status, Delivery_Address, Payment_Method,
        Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        '2026-12-01 15:00:00', 'Pending', 'M7 delivered test address', 'COD',
        0, 1, 7
    );
    SET v_DeliveredOrderID = LAST_INSERT_ID();

    -- M7-01: Reject a product belonging to a different seller.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (v_OrderID, 5, 1, 3990000);
    END;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 5;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject item owned by another seller',
        IF(v_Error = 'Order item product does not belong to the order seller.'
           AND v_Stock = v_Product5Stock, 'PASS', 'FAIL'),
        CONCAT('error=', v_Error, ', product 5 stock=', v_Stock)
    );

    -- M7-02: Reject an order quantity exceeding available stock.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (v_StockOrderID, 14, v_Product14Stock + 1, 380000);
    END;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 14;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject item exceeding available stock',
        IF(v_Error = 'Requested quantity exceeds available stock quantity.'
           AND v_Stock = v_Product14Stock, 'PASS', 'FAIL'),
        CONCAT('error=', v_Error, ', product 14 stock=', v_Stock)
    );

    -- M7-03: Inserting a valid item deducts the requested quantity.
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_OrderID, 1, 2, 29990000);
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Insert deducts stock',
        IF(v_Stock = v_OriginalStock - 2, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock - 2, ', actual=', v_Stock)
    );

    -- M7-04: Updating an item without changing quantity leaves stock unchanged.
    UPDATE HAS_ITEM
       SET Quantity = 2
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Unchanged quantity leaves stock unchanged',
        IF(v_Stock = v_OriginalStock - 2, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock - 2, ', actual=', v_Stock)
    );

    -- M7-05: Increasing quantity deducts only the positive delta.
    UPDATE HAS_ITEM
       SET Quantity = 4
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Quantity increase deducts stock delta',
        IF(v_Stock = v_OriginalStock - 4, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock - 4, ', actual=', v_Stock)
    );

    -- M7-06: Decreasing quantity restores only the negative delta.
    UPDATE HAS_ITEM
       SET Quantity = 1
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Quantity decrease restores stock delta',
        IF(v_Stock = v_OriginalStock - 1, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock - 1, ', actual=', v_Stock)
    );

    -- M7-07: Reject an update whose quantity increase exceeds remaining stock.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        UPDATE HAS_ITEM
           SET Quantity = v_OriginalStock + 1
         WHERE Order_ID = v_OrderID AND Product_ID = 1;
    END;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    SELECT Quantity INTO v_Quantity
      FROM HAS_ITEM
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject quantity increase beyond stock',
        IF(v_Error = 'Insufficient stock quantity for quantity increase.'
           AND v_Stock = v_OriginalStock - 1
           AND v_Quantity = 1, 'PASS', 'FAIL'),
        CONCAT('error=', v_Error, ', quantity=', v_Quantity, ', stock=', v_Stock)
    );

    -- M7-08: Deleting an item restores its remaining quantity.
    DELETE FROM HAS_ITEM
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Delete restores stock',
        IF(v_Stock = v_OriginalStock, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock, ', actual=', v_Stock)
    );

    -- M7-09: An increase equal to the remaining stock is valid.
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_OrderID, 1, 1, 29990000);
    UPDATE HAS_ITEM
       SET Quantity = v_OriginalStock
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Increase to exactly available stock succeeds',
        IF(v_Stock = 0, 'PASS', 'FAIL'),
        CONCAT('expected=0, actual=', v_Stock)
    );
    DELETE FROM HAS_ITEM
     WHERE Order_ID = v_OrderID AND Product_ID = 1;

    -- M7-10: Changing Product_ID restores old-product stock and deducts new-product stock.
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_OrderID, 1, 2, 29990000);
    UPDATE HAS_ITEM
       SET Product_ID = 2,
           Unit_Price = 24990000
     WHERE Order_ID = v_OrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock2 FROM PRODUCT WHERE Product_ID = 2;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Changing product transfers stock',
        IF(v_Stock = v_OriginalStock
           AND v_Stock2 = v_Product2Stock - 2, 'PASS', 'FAIL'),
        CONCAT('product 1=', v_Stock, ', product 2=', v_Stock2)
    );

    -- M7-11: Moving an item to another order of the same seller keeps stock unchanged.
    UPDATE HAS_ITEM
       SET Order_ID = v_SameSellerOrderID
     WHERE Order_ID = v_OrderID AND Product_ID = 2;
    SELECT Stock_Quantity INTO v_Stock2 FROM PRODUCT WHERE Product_ID = 2;
    SELECT COUNT(*) INTO v_ItemCount
      FROM HAS_ITEM
     WHERE Order_ID = v_SameSellerOrderID AND Product_ID = 2;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Moving item between same-seller orders',
        IF(v_Stock2 = v_Product2Stock - 2 AND v_ItemCount = 1, 'PASS', 'FAIL'),
        CONCAT('product 2 stock=', v_Stock2, ', moved rows=', v_ItemCount)
    );

    -- M7-12: Moving to a different seller without changing the product is rejected.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        UPDATE HAS_ITEM
           SET Order_ID = v_OtherSellerOrderID
         WHERE Order_ID = v_SameSellerOrderID AND Product_ID = 2;
    END;
    SELECT COUNT(*) INTO v_ItemCount
      FROM HAS_ITEM
     WHERE Order_ID = v_SameSellerOrderID AND Product_ID = 2;
    SELECT Stock_Quantity INTO v_Stock2 FROM PRODUCT WHERE Product_ID = 2;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject move to seller with mismatched product',
        IF(v_Error = 'Order item product does not belong to the order seller.'
           AND v_ItemCount = 1
           AND v_Stock2 = v_Product2Stock - 2, 'PASS', 'FAIL'),
        CONCAT('error=', v_Error, ', original rows=', v_ItemCount,
               ', product 2 stock=', v_Stock2)
    );

    -- M7-13: Changing both order and product transfers the item across sellers.
    UPDATE HAS_ITEM
       SET Order_ID = v_OtherSellerOrderID,
           Product_ID = 5,
           Unit_Price = 3990000
     WHERE Order_ID = v_SameSellerOrderID AND Product_ID = 2;
    SELECT Stock_Quantity INTO v_Stock2 FROM PRODUCT WHERE Product_ID = 2;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 5;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Changing order and product transfers stock',
        IF(v_Stock2 = v_Product2Stock
           AND v_Stock = v_Product5Stock - 2, 'PASS', 'FAIL'),
        CONCAT('product 2=', v_Stock2, ', product 5=', v_Stock)
    );
    DELETE FROM HAS_ITEM
     WHERE Order_ID = v_OtherSellerOrderID AND Product_ID = 5;

    -- M7-14: Cancelling a processing order restores stock exactly once.
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_CancelOrderID, 1, 3, 29990000);
    UPDATE ORDERS
       SET Order_Status = 'Processing'
     WHERE Order_ID = v_CancelOrderID;
    UPDATE ORDERS
       SET Order_Status = 'Cancelled'
     WHERE Order_ID = v_CancelOrderID;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Cancelling order restores stock',
        IF(v_Stock = v_OriginalStock, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock, ', actual=', v_Stock)
    );

    -- M7-15: Repeating a cancellation does not restore stock again.
    UPDATE ORDERS
       SET Order_Status = 'Cancelled'
     WHERE Order_ID = v_CancelOrderID;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Repeated cancellation does not restore stock again',
        IF(v_Stock = v_OriginalStock, 'PASS', 'FAIL'),
        CONCAT('expected=', v_OriginalStock, ', actual=', v_Stock)
    );

    -- M7-16: Finalized cancelled and delivered orders reject new items.
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (v_DeliveredOrderID, 1, 2, 29990000);
    UPDATE ORDERS
       SET Order_Status = 'Processing'
     WHERE Order_ID = v_DeliveredOrderID;
    UPDATE ORDERS
       SET Order_Status = 'In Transit'
     WHERE Order_ID = v_DeliveredOrderID;
    INSERT INTO DELIVERY_TRACKING (
        Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID
    ) VALUES (
        v_DeliveredOrderID, 'Delivered', '2026-12-02 15:00:00',
        'M7 finalized-order fixture', v_ShipperID
    );
    UPDATE ORDERS
       SET Order_Status = 'Delivered Successfully'
     WHERE Order_ID = v_DeliveredOrderID;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (v_CancelOrderID, 2, 1, 24990000);
    END;
    SET v_Error2 = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error2 = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (v_DeliveredOrderID, 2, 1, 24990000);
    END;
    SELECT COUNT(*) INTO v_ItemCount
      FROM HAS_ITEM
     WHERE Product_ID = 2
       AND Order_ID IN (v_CancelOrderID, v_DeliveredOrderID);
    SELECT Stock_Quantity INTO v_Stock2 FROM PRODUCT WHERE Product_ID = 2;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject inserts on cancelled and delivered orders',
        IF(v_Error = 'Cannot add items to a cancelled or delivered order.'
           AND v_Error2 = v_Error
           AND v_ItemCount = 0
           AND v_Stock2 = v_Product2Stock, 'PASS', 'FAIL'),
        CONCAT('cancelled=', v_Error, ', delivered=', v_Error2,
               ', rows=', v_ItemCount, ', product 2 stock=', v_Stock2)
    );

    -- M7-17: Finalized cancelled and delivered orders reject item updates.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        UPDATE HAS_ITEM
           SET Quantity = 4
         WHERE Order_ID = v_CancelOrderID AND Product_ID = 1;
    END;
    SET v_Error2 = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error2 = MESSAGE_TEXT;
        UPDATE HAS_ITEM
           SET Quantity = 3
         WHERE Order_ID = v_DeliveredOrderID AND Product_ID = 1;
    END;
    SELECT Quantity INTO v_Quantity
      FROM HAS_ITEM
     WHERE Order_ID = v_CancelOrderID AND Product_ID = 1;
    SELECT Quantity INTO v_Quantity2
      FROM HAS_ITEM
     WHERE Order_ID = v_DeliveredOrderID AND Product_ID = 1;
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject updates on cancelled and delivered orders',
        IF(v_Error = 'Cannot update items on a cancelled or delivered order.'
           AND v_Error2 = v_Error
           AND v_Quantity = 3
           AND v_Quantity2 = 2
           AND v_Stock = v_OriginalStock - 2, 'PASS', 'FAIL'),
        CONCAT('cancelled=', v_Error, ', delivered=', v_Error2,
               ', quantities=', v_Quantity, '/', v_Quantity2,
               ', product 1 stock=', v_Stock)
    );

    -- M7-18: Finalized cancelled and delivered orders reject item deletes.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        DELETE FROM HAS_ITEM
         WHERE Order_ID = v_CancelOrderID AND Product_ID = 1;
    END;
    SET v_Error2 = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error2 = MESSAGE_TEXT;
        DELETE FROM HAS_ITEM
         WHERE Order_ID = v_DeliveredOrderID AND Product_ID = 1;
    END;
    SELECT COUNT(*) INTO v_ItemCount
      FROM HAS_ITEM
     WHERE Product_ID = 1
       AND Order_ID IN (v_CancelOrderID, v_DeliveredOrderID);
    SELECT Stock_Quantity INTO v_Stock FROM PRODUCT WHERE Product_ID = 1;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M7', 'Reject deletes on cancelled and delivered orders',
        IF(v_Error = 'Cannot delete items from a cancelled or delivered order.'
           AND v_Error2 = v_Error
           AND v_ItemCount = 2
           AND v_Stock = v_OriginalStock - 2, 'PASS', 'FAIL'),
        CONCAT('cancelled=', v_Error, ', delivered=', v_Error2,
               ', remaining rows=', v_ItemCount, ', product 1 stock=', v_Stock)
    );

    -- M8-01: Reject an inverted price range.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject minimum price above maximum',
        IF(v_Error = 'Minimum price cannot exceed maximum price.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-02: Reject a page number below one.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', 0, 10);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject page number below one',
        IF(v_Error = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-03: Reject a page size below one.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', 1, 0);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject page size below one',
        IF(v_Error = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-04: Reject a NULL page number.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', NULL, 10);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject NULL page number',
        IF(v_Error = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-05: Reject a NULL page size.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'newest', 1, NULL);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject NULL page size',
        IF(v_Error = 'Page and PageSize must be at least 1.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-06: Reject a negative minimum price.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, -1, NULL, 0, 'newest', 1, 10);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject negative minimum price',
        IF(v_Error = 'Minimum price cannot be negative.', 'PASS', 'FAIL'),
        v_Error
    );

    -- M8-07: Reject a negative maximum price.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        CALL sp_SearchProducts(NULL, NULL, NULL, -1, 0, 'newest', 1, 10);
    END;
    INSERT INTO _hungd_test_results (Module, Test_Case, Result, Detail)
    VALUES (
        'M8', 'Reject negative maximum price',
        IF(v_Error = 'Maximum price cannot be negative.', 'PASS', 'FAIL'),
        v_Error
    );
END$$

DELIMITER ;

START TRANSACTION;
CALL sp_TestHungDM7M8();
ROLLBACK;

SELECT Test_ID, Module, Test_Case, Result, Detail
  FROM _hungd_test_results
 ORDER BY Test_ID;

SELECT COUNT(*) AS Total_Tests,
       SUM(Result = 'PASS') AS Passed,
       SUM(Result = 'FAIL') AS Failed,
       COALESCE(GROUP_CONCAT(
           CASE WHEN Result = 'PASS'
                THEN CONCAT(Test_ID, ': ', Test_Case)
           END
           ORDER BY Test_ID
           SEPARATOR '; '
       ), 'None') AS Successful_Cases,
       COALESCE(GROUP_CONCAT(
           CASE WHEN Result = 'FAIL'
                THEN CONCAT(Test_ID, ': ', Test_Case)
           END
           ORDER BY Test_ID
           SEPARATOR '; '
       ), 'None') AS Failed_Cases
  FROM _hungd_test_results;

DROP PROCEDURE IF EXISTS sp_TestHungDM7M8;
DROP TEMPORARY TABLE IF EXISTS _hungd_test_results;

-- M8 result-set checks: inspect the returned rows and columns.
-- The Vietnamese product name should return Product_ID 14.
CALL sp_SearchProducts('Áo sơ mi Linen trắng tay dài (Hết hàng)', NULL, NULL, NULL, 0, 'newest', 1, 10);

-- Category 1 recursively includes categories 1, 4, 5, 8 and 9.
CALL sp_SearchProducts(NULL, 1, NULL, NULL, NULL, 'name_asc', 1, 50);

-- In-stock-only results should contain no rows with Stock_Quantity = 0.
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 1, 'price_asc', 1, 5);

-- A shop-name keyword should find products from Saigon Home & Living.
CALL sp_SearchProducts('Saigon Home & Living', NULL, NULL, NULL, 0, 'newest', 1, 10);

-- Price bounds combined with descending-price sorting.
CALL sp_SearchProducts(NULL, NULL, 500000, 5000000, 0, 'price_desc', 1, 10);

-- Rating sort mode.
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, 0, 'rating_desc', 1, 5);

-- Consecutive pages should contain different product IDs and share Total_Count.
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, NULL, 'newest', 1, 5);
CALL sp_SearchProducts(NULL, NULL, NULL, NULL, NULL, 'newest', 2, 5);
