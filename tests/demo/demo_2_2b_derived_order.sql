-- =====================================================================
-- DEMO PART 2.2b: Order Derived Values, Vouchers, Points & Lifecycle
-- File: tests/demo/demo_2_2b_derived_order.sql
-- Owner: Hung-P (M2 / 02b_triggers_order_derived.sql)
-- Covers:
--   * Seeded derived-value snapshot & global consistency check
--   * BUYER -> CART auto-creation (total participation)
--   * Derived Total_Amount with multiple items + stacked capped vouchers
--   * Expired & future voucher rejection
--   * Reward_Points redemption, cancellation refund & Banned-buyer block
--   * Order status state machine, tracking timestamp & Points_Earned
--   * 100% wrapped in START TRANSACTION ... ROLLBACK (no DB drift)
-- Prerequisite: Run .\scripts\run_all.ps1 -NoDemo (or ./scripts/run_all.sh --no-demo)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- A. Seeded Derived-Value Snapshot (Multi-item, Voucher, Redemption)
-- ---------------------------------------------------------------------
SELECT o.Order_ID,
       o.Buyer_ID,
       o.Order_Status,
       fn_OrderSubtotal(o.Order_ID)        AS Subtotal,
       fn_OrderVoucherDiscount(o.Order_ID) AS Voucher_Discount,
       o.Points_Redeemed,
       o.Total_Amount,
       o.Points_Earned,
       b.Reward_Points                     AS Buyer_Reward_Points
FROM ORDERS o
JOIN BUYER b ON b.User_ID = o.Buyer_ID
WHERE o.Order_ID IN (1003, 1011, 1013, 1015)
ORDER BY o.Order_ID;

-- ---------------------------------------------------------------------
-- B. Live Trigger Demonstrations (Rolled Back Cleanly)
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS _demo_ord_log;
CREATE TEMPORARY TABLE _demo_ord_log (
    Case_ID     VARCHAR(10)  NOT NULL,
    Test_Case   VARCHAR(100) NOT NULL,
    Status      VARCHAR(10)  NOT NULL,
    Observed    VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS sp_DemoPart22bOrderDerived;

DELIMITER $$

CREATE PROCEDURE sp_DemoPart22bOrderDerived()
BEGIN
    DECLARE v_err         VARCHAR(255) DEFAULT 'NO ERROR';
    DECLARE v_uid         INT;
    DECLARE v_cart_cnt    INT;
    DECLARE v_o1          INT;
    DECLARE v_o2          INT;
    DECLARE v_total       DECIMAL(15,0);
    DECLARE v_disc        DECIMAL(15,0);
    DECLARE v_pts_before  INT;
    DECLARE v_pts_mid     INT;
    DECLARE v_pts_after   INT;
    DECLARE v_earned      INT;
    DECLARE v_mismatch    INT;

    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000'
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err = MESSAGE_TEXT;
    END;

    START TRANSACTION;

    -- O-01 (Valid): Inserting a BUYER automatically creates 1 CART
    INSERT INTO USER (Email, Password, First_Name, Last_Name, City, Date_Of_Birth, Created_At)
    VALUES ('autocart.demo@test.vn', REPEAT('z', 32), 'Auto', 'Cart', 'TP. HCM', '2000-01-01', '2025-01-01 09:00:00');
    SET v_uid = LAST_INSERT_ID();
    INSERT INTO BUYER (User_ID) VALUES (v_uid);
    SELECT COUNT(*) INTO v_cart_cnt FROM CART WHERE Buyer_ID = v_uid;
    INSERT INTO _demo_ord_log VALUES (
        'O-01', 'VALID: trg_buyer_ai_create_cart auto-creates 1 CART per BUYER',
        IF(v_cart_cnt = 1, 'PASS', 'FAIL'),
        CONCAT('New Buyer User_ID=', v_uid, ', auto-created CART count=', v_cart_cnt)
    );

    -- O-02 (Valid): Derived Total_Amount with item + stacked capped vouchers
    -- Product 15 (Seller 11): 4 x 290,000 = 1,160,000 VND
    -- Promo 1: 10% cap 100,000 -> -100,000 -> Total = 1,060,000
    -- Promo 3: 50% cap  50,000 ->  -50,000 -> Total = 1,010,000
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-07-15 10:00:00', 'Pending', 'Derived Demo Addr', 'E-Wallet', 0, 1, 11);
    SET v_o1 = LAST_INSERT_ID();

    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o1, 15, 4, 290000);
    INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (v_o1, 1);
    INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (v_o1, 3);

    SELECT Total_Amount INTO v_total FROM ORDERS WHERE Order_ID = v_o1;
    SET v_disc = fn_OrderVoucherDiscount(v_o1);
    INSERT INTO _demo_ord_log VALUES (
        'O-02', 'VALID: Derived Total_Amount with stacked capped vouchers (P1 + P3)',
        IF(v_disc = 150000 AND v_total = 1010000, 'PASS', 'FAIL'),
        CONCAT('Subtotal=1,160,000; VoucherDiscount=', v_disc, '; Total_Amount=', v_total)
    );

    -- O-03 (Error): Expired voucher (Promo 5: 2024) & Future voucher (Promo 7: 2027) rejected
    SET v_err = 'NO ERROR';
    INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (v_o1, 5);
    INSERT INTO _demo_ord_log VALUES (
        'O-03a', 'ERROR: Expired voucher (Promo 5, 2024) rejected on 2026 order',
        IF(v_err LIKE '%cannot be used%', 'PASS', 'FAIL'), v_err
    );

    SET v_err = 'NO ERROR';
    INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES (v_o1, 7);
    INSERT INTO _demo_ord_log VALUES (
        'O-03b', 'ERROR: Not-yet-started voucher (Promo 7, 2027) rejected',
        IF(v_err LIKE '%cannot be used%', 'PASS', 'FAIL'), v_err
    );

    -- O-04 (Valid): Points redemption deducts immediately; Cancelled order refunds points
    SELECT Reward_Points INTO v_pts_before FROM BUYER WHERE User_ID = 1;
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-07-16 10:00:00', 'Pending', 'Points Demo Addr', 'COD', 100, 1, 11);
    SET v_o2 = LAST_INSERT_ID();
    INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES (v_o2, 16, 1, 310000);

    SELECT Reward_Points INTO v_pts_mid FROM BUYER WHERE User_ID = 1;
    SELECT Total_Amount  INTO v_total   FROM ORDERS WHERE Order_ID = v_o2;

    UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = v_o2;
    SELECT Reward_Points INTO v_pts_after FROM BUYER WHERE User_ID = 1;

    INSERT INTO _demo_ord_log VALUES (
        'O-04', 'VALID: Redeem 100 pts (-10k VND) then Cancel refunds points',
        IF(v_pts_mid = v_pts_before - 100 AND v_total = 300000 AND v_pts_after = v_pts_before, 'PASS', 'FAIL'),
        CONCAT('Total=', v_total, ', Buyer1 pts: ', v_pts_before, ' -> ', v_pts_mid, ' -> ', v_pts_after)
    );

    -- O-05 (Error): Banned buyer (User 6) cannot redeem; Over-redemption rejected
    SET v_err = 'NO ERROR';
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-07-17 10:00:00', 'Pending', 'Banned Test', 'COD', 10, 6, 11);
    INSERT INTO _demo_ord_log VALUES (
        'O-05a', 'ERROR: Banned Buyer (6) blocked from redeeming points',
        IF(v_err LIKE '%Active buyer account%', 'PASS', 'FAIL'), v_err
    );

    SET v_err = 'NO ERROR';
    INSERT INTO ORDERS (Order_Date, Order_Status, Delivery_Address, Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID)
    VALUES ('2026-07-17 10:00:00', 'Pending', 'Over Redeem', 'COD', 999999, 1, 11);
    INSERT INTO _demo_ord_log VALUES (
        'O-05b', 'ERROR: Redeeming more points than balance (999999) rejected',
        IF(v_err LIKE '%exceeds%', 'PASS', 'FAIL'), v_err
    );

    -- O-06 (Error & Valid): State machine, tracking timestamp & Points_Earned on delivery
    SET v_err = 'NO ERROR';
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o1;
    INSERT INTO _demo_ord_log VALUES (
        'O-06a', 'ERROR: Invalid status jump Pending -> Delivered rejected',
        IF(v_err LIKE '%Invalid status change%', 'PASS', 'FAIL'), v_err
    );

    SET v_err = 'NO ERROR';
    INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Shipper_ID)
    VALUES (v_o1, 'Picked Up', '2026-07-15 09:59:59', 13);
    INSERT INTO _demo_ord_log VALUES (
        'O-06b', 'ERROR: Tracking timestamp earlier than Order_Date rejected',
        IF(v_err LIKE '%earlier than Order_Date%', 'PASS', 'FAIL'), v_err
    );

    UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID = v_o1;
    UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID = v_o1;

    SET v_err = 'NO ERROR';
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o1;
    INSERT INTO _demo_ord_log VALUES (
        'O-06c', 'ERROR: Delivered requires latest tracking row = Delivered',
        IF(v_err LIKE '%latest tracking status%', 'PASS', 'FAIL'), v_err
    );

    SELECT Reward_Points INTO v_pts_before FROM BUYER WHERE User_ID = 1;
    INSERT INTO DELIVERY_TRACKING (Order_ID, Delivery_Status, Status_Timestamp, Delivery_Notes, Shipper_ID)
    VALUES (v_o1, 'Delivered', '2026-07-17 14:00:00', 'Delivered OK', 13);
    UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID = v_o1;

    SELECT Points_Earned INTO v_earned    FROM ORDERS WHERE Order_ID = v_o1;
    SELECT Reward_Points INTO v_pts_after FROM BUYER  WHERE User_ID = 1;
    -- Total_Amount = 1,010,000 -> FLOOR(1,010,000 / 10,000) = 101 points
    INSERT INTO _demo_ord_log VALUES (
        'O-06d', 'VALID: Delivered earns FLOOR(Total/10k)=101 pts & credits BUYER',
        IF(v_earned = 101 AND v_pts_after = v_pts_before + 101, 'PASS', 'FAIL'),
        CONCAT('Points_Earned=', v_earned, ', Buyer1 pts: ', v_pts_before, ' -> ', v_pts_after)
    );

    -- O-07 (Edge): Final status immutability (Delivered -> Cancelled blocked)
    SET v_err = 'NO ERROR';
    UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = v_o1;
    INSERT INTO _demo_ord_log VALUES (
        'O-07', 'EDGE ERROR: Delivered is final (cannot transition to Cancelled)',
        IF(v_err LIKE '%(final)%', 'PASS', 'FAIL'), v_err
    );

    ROLLBACK;

    -- O-08: Global consistency check across all seeded ORDERS & BUYER rows
    SELECT (SELECT COUNT(*) FROM ORDERS o
            WHERE o.Total_Amount <> GREATEST(0, fn_OrderSubtotal(o.Order_ID) - fn_OrderVoucherDiscount(o.Order_ID) - o.Points_Redeemed * 100))
         + (SELECT COUNT(*) FROM ORDERS o
            WHERE o.Points_Earned <> IF(o.Order_Status = 'Delivered Successfully', FLOOR(o.Total_Amount / 10000), 0))
         + (SELECT COUNT(*) FROM BUYER b
            WHERE b.Reward_Points <> (SELECT COALESCE(SUM(IF(o.Order_Status = 'Delivered Successfully', o.Points_Earned, 0)), 0)
                                           - COALESCE(SUM(IF(o.Order_Status <> 'Cancelled', o.Points_Redeemed, 0)), 0)
                                        FROM ORDERS o WHERE o.Buyer_ID = b.User_ID))
      INTO v_mismatch;
    INSERT INTO _demo_ord_log VALUES (
        'O-08', 'CONSISTENCY: All stored Total_Amount, Points_Earned, Reward_Points match',
        IF(v_mismatch = 0, 'PASS', 'FAIL'),
        CONCAT('Total mismatches across DB = ', v_mismatch)
    );
END$$

DELIMITER ;

CALL sp_DemoPart22bOrderDerived();
DROP PROCEDURE IF EXISTS sp_DemoPart22bOrderDerived;

SELECT Case_ID, Test_Case, Status, Observed FROM _demo_ord_log;
DROP TEMPORARY TABLE IF EXISTS _demo_ord_log;
