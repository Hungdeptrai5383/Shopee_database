-- =====================================================================
-- 04_demo_test_cases.sql | Owner: Huy | Plan: M15
-- Demonstrations for retrieval, CRUD, derived values, inventory and reviews.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- sp_SearchProducts (Hung-D)
-- ---------------------------------------------------------------------

-- Keyword + price range + in-stock filter.
CALL sp_SearchProducts(
    'Phone', NULL, 1000000, 30000000, 1, 'price_asc', 1, 10
);

-- Recursive category filter: Category_ID = 1 traverses 3 levels (1 -> 4,5 -> 8,9).
CALL sp_SearchProducts(
    NULL, 1, NULL, NULL, 0, 'price_desc', 1, 10
);

-- ---------------------------------------------------------------------
-- sp_GetTopSellingShops (Huy)
-- ---------------------------------------------------------------------

-- All 2026 delivered shops, including Seller 10's seeded order.
CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 0, 0, 10);

-- Edge case: TopN <= 0 defaults to 10.
CALL sp_GetTopSellingShops(NULL, NULL, NULL, NULL, 0);

-- ---------------------------------------------------------------------
-- fn_CalculateBuyerTier / fn_CalculateProductNetRevenue
-- ---------------------------------------------------------------------

-- Stored tiers are refreshed by M14 and match these computed tiers.
SELECT b.User_ID AS Buyer_ID,
       b.Membership_Tier AS Stored_Tier,
       fn_CalculateBuyerTier(b.User_ID) AS Calculated_Tier
  FROM BUYER b
 WHERE b.User_ID BETWEEN 1 AND 4
 ORDER BY b.User_ID;

SELECT fn_CalculateProductNetRevenue(8, 2026) AS Product_8_Net_Revenue,
       fn_CalculateProductNetRevenue(1, 2026) AS Product_1_Net_Revenue,
       fn_CalculateProductNetRevenue(5, 2026) AS Product_5_Net_Revenue,
       fn_CalculateProductNetRevenue(12, 2024) AS Product_12_2024_Net_Revenue,
       fn_CalculateProductNetRevenue(1, 2025) AS Product_1_2025_Net_Revenue;

-- The first ten delivered purchases include a multi-item order for product 8.
-- This output demonstrates derived order totals and earned buyer points.
SELECT o.Order_ID, o.Total_Amount, o.Points_Earned, b.Reward_Points
  FROM ORDERS o
  JOIN BUYER b ON b.User_ID = o.Buyer_ID
 WHERE o.Order_ID IN (1003, 1011, 1013);

-- ---------------------------------------------------------------------
-- M15 demonstrations: CRUD + inventory + derived values + verified reviews
-- All demo-only orders/products are removed before the script ends.
-- ---------------------------------------------------------------------

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_DemoHuyM15$$
CREATE PROCEDURE sp_DemoHuyM15()
BEGIN
    DECLARE v_CrudProductID INT;
    DECLARE v_DemoProductID INT;
    DECLARE v_InitialDemoStock INT;
    DECLARE v_Stock INT;
    DECLARE v_Total DECIMAL(15,0);
    DECLARE v_Error VARCHAR(255) DEFAULT 'NO ERROR';

    -- 2.1 CRUD: create, update and delete an unreferenced product.
    CALL sp_InsertProduct(
        11, 11, 2, 'M15 CRUD Demo Product', 250000, 5,
        'Temporary product for the CRUD demonstration.', NULL, v_CrudProductID
    );
    CALL sp_UpdateProduct(
        11, v_CrudProductID, 2, 'M15 CRUD Demo Product Updated',
        275000, 6, 'Updated through sp_UpdateProduct.'
    );
    SELECT Product_ID, Product_Name, Unit_Price, Stock_Quantity
      FROM PRODUCT
     WHERE Product_ID = v_CrudProductID;
    CALL sp_DeleteProduct(11, v_CrudProductID);

    -- Create a disposable Seller 11 item to demonstrate inventory and HAVING.
    CALL sp_InsertProduct(
        11, 11, 2, 'M15 Inventory Review Demo Product', 450000, 10,
        'Temporary product for inventory and review trigger demonstrations.', NULL,
        v_DemoProductID
    );
    SELECT Stock_Quantity INTO v_InitialDemoStock
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;

    -- Wrap disposable order/review demos in a transaction so ROLLBACK cleanly
    -- removes finalized orders (which trg_hasitem_before_delete intentionally
    -- protects from DELETE) and restores stock and buyer points automatically.
    START TRANSACTION;

    -- Inventory: insert deducts stock; an invalid seller and insufficient stock
    -- are rejected without adding an order line.
    INSERT INTO ORDERS (
        Order_ID, Order_Date, Order_Status, Delivery_Address,
        Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        1091, '2026-11-20 10:00:00', 'Pending', 'Demo address', 'COD', 0, 4, 11
    );

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (1091, 7, 1, 890000);
    END;
    SELECT 'Inventory rejects a product owned by another seller' AS Test_Case,
           v_Error AS Result;

    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
        VALUES (1091, v_DemoProductID, 99, 450000);
    END;
    SELECT 'Inventory rejects quantity above available stock' AS Test_Case,
           v_Error AS Result;

    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (1091, v_DemoProductID, 2, 450000);
    SELECT Stock_Quantity INTO v_Stock
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;
    SELECT Total_Amount INTO v_Total
      FROM ORDERS WHERE Order_ID = 1091;
    SELECT 'Stock after inserting 2 units' AS Test_Case, v_Stock AS Stock_Quantity,
           v_Total AS Derived_Total_Amount;

    UPDATE HAS_ITEM
       SET Quantity = 3
     WHERE Order_ID = 1091
       AND Product_ID = v_DemoProductID;
    SELECT Stock_Quantity INTO v_Stock
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;
    SELECT Total_Amount INTO v_Total
      FROM ORDERS WHERE Order_ID = 1091;
    SELECT 'Stock and order total after quantity update' AS Test_Case,
           v_Stock AS Stock_Quantity, v_Total AS Derived_Total_Amount;

    UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 1091;
    SELECT Stock_Quantity AS Restored_Stock_After_Cancellation
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;

    -- A separate delivered order lets the demo verify reviews and show Seller 11
    -- being excluded by the revenue HAVING threshold above.
    INSERT INTO ORDERS (
        Order_ID, Order_Date, Order_Status, Delivery_Address,
        Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID
    ) VALUES (
        1092, '2026-11-21 10:00:00', 'Pending', 'Demo address', 'COD', 0, 4, 11
    );
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
    VALUES (1092, v_DemoProductID, 1, 450000);
    UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = 1092;
    UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = 1092;
    INSERT INTO DELIVERY_TRACKING (
        Order_ID, Tracking_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID
    ) VALUES (
        1092, 1092, 'Delivered', '2026-11-23 14:00:00', 'Demo order delivered', 13
    );
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = 1092;

    -- Review trigger: unverified review rejected; verified review updates rating
    -- on insert/update and resets the rating when the review is deleted.
    SET v_Error = 'NO ERROR';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
            GET DIAGNOSTICS CONDITION 1 v_Error = MESSAGE_TEXT;
        INSERT INTO REVIEW (Buyer_ID, Product_ID, Review_ID, Rating_Stars, Comment_Text)
        VALUES (5, v_DemoProductID, 2091, 3, 'Unverified review attempt');
    END;
    SELECT 'Review trigger rejects an unverified buyer' AS Test_Case,
           v_Error AS Result;

    INSERT INTO REVIEW (Buyer_ID, Product_ID, Review_ID, Rating_Stars, Comment_Text, Review_Date)
    VALUES (4, v_DemoProductID, 2092, 4, 'Verified demo review', '2026-11-24 10:00:00');
    SELECT Avg_Rating AS Rating_After_Insert
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;

    UPDATE REVIEW
       SET Rating_Stars = 5
     WHERE Buyer_ID = 4
       AND Product_ID = v_DemoProductID
       AND Review_ID = 2092;
    SELECT Avg_Rating AS Rating_After_Update
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;

    DELETE FROM REVIEW
     WHERE Buyer_ID = 4
       AND Product_ID = v_DemoProductID
       AND Review_ID = 2092;
    SELECT Avg_Rating AS Rating_After_Delete
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;

    -- Compare all qualifying shops with the revenue threshold applied: Seller
    -- 11's 450,000 VND demo order appears only in the first result.
    CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 0, 1, 10);
    CALL sp_GetTopSellingShops('2026-01-01', '2026-12-31', 1000000, 1, 10);

    -- Roll back temporary orders/tracking/reviews, verify stock is unchanged,
    -- then delete the now-unreferenced disposable product via sp_DeleteProduct.
    ROLLBACK;

    SELECT Stock_Quantity INTO v_Stock
      FROM PRODUCT WHERE Product_ID = v_DemoProductID;
    IF v_Stock <> v_InitialDemoStock THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Huy M15 demo failed: cleanup changed demo product stock.';
    END IF;
    CALL sp_DeleteProduct(11, v_DemoProductID);
END$$

DELIMITER ;

CALL sp_DemoHuyM15();
DROP PROCEDURE IF EXISTS sp_DemoHuyM15;

-- ---------------------------------------------------------------------
-- Explicit validation failures for M11-M13 and the search procedure.
-- ---------------------------------------------------------------------

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_DemoValidationFailures$$
CREATE PROCEDURE sp_DemoValidationFailures()
BEGIN
    DECLARE v_Message VARCHAR(255) DEFAULT 'NO ERROR';

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_Message = MESSAGE_TEXT;
    END;

    SET v_Message = 'NO ERROR';
    CALL sp_DeleteProduct(7, 1);
    SELECT 'sp_DeleteProduct blocked by existing orders' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    CALL sp_SearchProducts(NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10);
    SELECT 'sp_SearchProducts MinPrice > MaxPrice' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    CALL sp_GetTopSellingShops('2026-12-31', '2026-01-01', NULL, NULL, 10);
    SELECT 'sp_GetTopSellingShops invalid date range' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    CALL sp_GetTopSellingShops(NULL, NULL, -1, NULL, 10);
    SELECT 'sp_GetTopSellingShops negative threshold' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateBuyerTier(999999);
    SELECT 'fn_CalculateBuyerTier invalid Buyer_ID' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(999999, 2026);
    SELECT 'fn_CalculateProductNetRevenue invalid Product_ID' AS Test_Case,
           v_Message AS Result;

    SET v_Message = 'NO ERROR';
    SELECT fn_CalculateProductNetRevenue(1, 1999);
    SELECT 'fn_CalculateProductNetRevenue invalid year' AS Test_Case,
           v_Message AS Result;
END$$

DELIMITER ;

CALL sp_DemoValidationFailures();
DROP PROCEDURE IF EXISTS sp_DemoValidationFailures;
