-- =====================================================================
-- DEMO PART 2.2c: Verified Review & Avg_Rating Triggers (Part 2.2 Bonus)
-- File: tests/demo/demo_2_2c_review.sql
-- Owner: Hieu (M17 / 02f_trigger_review.sql)
-- Covers:
--   * Verified purchase enforcement on INSERT & UPDATE (must have a
--     'Delivered Successfully' order containing that Product_ID)
--   * Automatic PRODUCT.Avg_Rating recalculation on INSERT, UPDATE
--     (including moving review across products), and DELETE (reset to 0.00)
--   * 100% wrapped in START TRANSACTION ... ROLLBACK (no DB drift)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DROP TEMPORARY TABLE IF EXISTS _demo_rev_log;
CREATE TEMPORARY TABLE _demo_rev_log (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    Observed    VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart22cReview;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart22cReview()
BEGIN
    DECLARE v_err       VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_o1        INT;
    DECLARE v_o2        INT;
    DECLARE v_o3        INT;
    DECLARE v_o4        INT;
    DECLARE v_rev1      INT;
    DECLARE v_rev2      INT;
    DECLARE v_rating15  DECIMAL(3,2);
    DECLARE v_rating16  DECIMAL(3,2);

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    START TRANSACTION;

    -- Controlled setup on reserved Products 15 & 16 (Seller 11, initial Avg_Rating = 0.00):
    --   * Buyer 4: Delivered Successfully for Product 15
    --   * Buyer 3: Delivered Successfully for Product 15 AND Product 16
    --   * Buyer 2: Pending (NOT delivered) for Product 15
    --   * Buyer 1: Never ordered Product 15
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-08-01 10:00:00', 'Pending', 'Review Demo Addr 4', 'COD', 0, 4, 11);
    SET v_o1 = LAST_INSERT_ID();
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o1, 15, 1, 290000);
    UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o1;
    UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o1;
    INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
    VALUES (v_o1, 'Delivered', '2026-08-03 14:00:00', 'Delivered OK', 13);
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o1;

    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-08-02 10:00:00', 'Pending', 'Review Demo Addr 2', 'COD', 0, 2, 11);
    SET v_o2 = LAST_INSERT_ID();
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o2, 15, 1, 290000);

    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-08-04 10:00:00', 'Pending', 'Review Demo Addr 3a', 'E-Wallet', 0, 3, 11);
    SET v_o3 = LAST_INSERT_ID();
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o3, 15, 1, 290000);
    UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o3;
    UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o3;
    INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
    VALUES (v_o3, 'Delivered', '2026-08-06 15:00:00', 'Delivered OK', 14);
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o3;

    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-08-05 10:00:00', 'Pending', 'Review Demo Addr 3b', 'E-Wallet', 0, 3, 11);
    SET v_o4 = LAST_INSERT_ID();
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o4, 16, 1, 310000);
    UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o4;
    UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o4;
    INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
    VALUES (v_o4, 'Delivered', '2026-08-07 15:00:00', 'Delivered OK', 14);
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o4;

    -- R-01 (Error): Buyer 1 (never bought Product 15) rejected
    SET v_err = 'NO ERROR';
    INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
    VALUES (1, 15, 5, 'Unverified buyer attempt');
    INSERT INTO _demo_rev_log VALUES (
        'R-01', 'ERROR: Reject review from Buyer who never bought product',
        IF(v_err LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err
    );

    -- R-02 (Error): Buyer 2 (only Pending order for Product 15) rejected
    SET v_err = 'NO ERROR';
    INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
    VALUES (2, 15, 4, 'Pending order attempt');
    INSERT INTO _demo_rev_log VALUES (
        'R-02', 'ERROR: Reject review when order is still Pending (not Delivered)',
        IF(v_err LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err
    );

    -- R-03 (Valid): Buyer 4 inserts 5-star review -> Avg_Rating = 5.00
    SET v_err = 'NO ERROR';
    INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
    VALUES (4, 15, 5, 'Verified 5-star review');
    SET v_rev1 = LAST_INSERT_ID();
    SELECT Avg_Rating INTO v_rating15 FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_rev_log VALUES (
        'R-03', 'VALID: INSERT 5-star review sets P15 Avg_Rating = 5.00',
        IF(v_err = 'NO ERROR' AND v_rating15 = 5.00, 'PASS', 'FAIL'),
        CONCAT('P15 Avg_Rating = ', v_rating15)
    );

    -- R-04 (Valid): Buyer 3 inserts 4-star review -> Avg_Rating = 4.50
    SET v_err = 'NO ERROR';
    INSERT INTO REVIEW (Buyer_ID, Product_ID, Rating_Stars, Comment_Text)
    VALUES (3, 15, 4, 'Verified 4-star review');
    SET v_rev2 = LAST_INSERT_ID();
    SELECT Avg_Rating INTO v_rating15 FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_rev_log VALUES (
        'R-04', 'VALID: INSERT 2nd review (4-star) recomputes Avg_Rating = 4.50',
        IF(v_err = 'NO ERROR' AND v_rating15 = 4.50, 'PASS', 'FAIL'),
        CONCAT('P15 Avg_Rating = ', v_rating15, ' (avg of 5 & 4)')
    );

    -- R-05 (Valid): Buyer 3 updates rating 4 -> 2 -> Avg_Rating = 3.50
    SET v_err = 'NO ERROR';
    UPDATE REVIEW SET Rating_Stars = 2 WHERE Review_ID = v_rev2;
    SELECT Avg_Rating INTO v_rating15 FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_rev_log VALUES (
        'R-05', 'VALID: UPDATE rating 4 -> 2 recalculates Avg_Rating = 3.50',
        IF(v_err = 'NO ERROR' AND v_rating15 = 3.50, 'PASS', 'FAIL'),
        CONCAT('P15 Avg_Rating = ', v_rating15, ' (avg of 5 & 2)')
    );

    -- R-06 (Error): Buyer 4 tries to UPDATE review to Product 16 (not bought by Buyer 4)
    SET v_err = 'NO ERROR';
    UPDATE REVIEW SET Product_ID = 16 WHERE Review_ID = v_rev1;
    INSERT INTO _demo_rev_log VALUES (
        'R-06', 'ERROR: Reject UPDATE moving review to an unverified product',
        IF(v_err LIKE 'Verified review required:%', 'PASS', 'FAIL'), v_err
    );

    -- R-07 (Edge): Buyer 3 moves 2-star review from P15 -> P16 (verified for both)
    SET v_err = 'NO ERROR';
    UPDATE REVIEW SET Product_ID = 16 WHERE Review_ID = v_rev2;
    SELECT Avg_Rating INTO v_rating15 FROM PRODUCT WHERE Product_ID = 15;
    SELECT Avg_Rating INTO v_rating16 FROM PRODUCT WHERE Product_ID = 16;
    INSERT INTO _demo_rev_log VALUES (
        'R-07', 'EDGE VALID: Moving review P15 -> P16 updates BOTH products',
        IF(v_err = 'NO ERROR' AND v_rating15 = 5.00 AND v_rating16 = 2.00, 'PASS', 'FAIL'),
        CONCAT('P15 Avg_Rating = ', v_rating15, ', P16 Avg_Rating = ', v_rating16)
    );

    -- R-08 (Edge): DELETE last review on Product 15 -> Avg_Rating resets to 0.00
    SET v_err = 'NO ERROR';
    DELETE FROM REVIEW WHERE Review_ID = v_rev1;
    SELECT Avg_Rating INTO v_rating15 FROM PRODUCT WHERE Product_ID = 15;
    INSERT INTO _demo_rev_log VALUES (
        'R-08', 'EDGE VALID: DELETE last review resets P15 Avg_Rating to 0.00',
        IF(v_err = 'NO ERROR' AND v_rating15 = 0.00, 'PASS', 'FAIL'),
        CONCAT('P15 Avg_Rating after deleting last review = ', v_rating15)
    );

    ROLLBACK;
END$$

DELIMITER ;

CALL sp_DemoPart22cReview();
DROP PROCEDURE IF EXISTS sp_DemoPart22cReview;

SELECT Case_ID, Test_Case, Status, Observed FROM _demo_rev_log;
DROP TEMPORARY TABLE IF EXISTS _demo_rev_log;
