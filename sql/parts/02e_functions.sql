-- =====================================================================
-- 02e_functions.sql | Owner: Huy | Plan: M12 + M13 (2.4)
-- fn_CalculateBuyerTier, fn_CalculateProductNetRevenue
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

DROP FUNCTION IF EXISTS fn_CalculateBuyerTier$$

CREATE FUNCTION fn_CalculateBuyerTier(p_BuyerID INT)
RETURNS VARCHAR(10)
READS SQL DATA
BEGIN
    DECLARE v_done       INT DEFAULT 0;
    DECLARE v_TotalSpent DECIMAL(15,0) DEFAULT 0;
    DECLARE v_OrderCount INT DEFAULT 0;
    DECLARE v_OrderTotal DECIMAL(15,0);
    DECLARE cur_delivered CURSOR FOR
        SELECT Total_Amount
        FROM ORDERS
        WHERE Buyer_ID = p_BuyerID
          AND Order_Status = 'Delivered Successfully';
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    IF p_BuyerID IS NULL
       OR NOT EXISTS (SELECT 1 FROM BUYER WHERE User_ID = p_BuyerID) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Buyer ID does not exist.';
    END IF;

    OPEN cur_delivered;

    delivered_loop: LOOP
        FETCH cur_delivered INTO v_OrderTotal;

        IF v_done = 1 THEN
            LEAVE delivered_loop;
        END IF;

        SET v_TotalSpent = v_TotalSpent + IFNULL(v_OrderTotal, 0);
        SET v_OrderCount = v_OrderCount + 1;
    END LOOP;

    CLOSE cur_delivered;

    IF v_TotalSpent >= 50000000 AND v_OrderCount >= 10 THEN
        RETURN 'Platinum';
    ELSEIF v_TotalSpent >= 20000000 THEN
        RETURN 'Gold';
    ELSEIF v_TotalSpent >= 5000000 THEN
        RETURN 'Silver';
    ELSE
        RETURN 'Member';
    END IF;
END$$

DROP FUNCTION IF EXISTS fn_CalculateProductNetRevenue$$

CREATE FUNCTION fn_CalculateProductNetRevenue(p_ProductID INT, p_Year INT)
RETURNS DECIMAL(15,0)
READS SQL DATA
BEGIN
    DECLARE v_done             INT DEFAULT 0;
    DECLARE v_LineGross        DECIMAL(15,0);
    DECLARE v_OrderSubtotal    DECIMAL(15,0);
    DECLARE v_PointsRedeemed   INT;
    DECLARE v_OrderID          INT;
    DECLARE v_VoucherDiscount  DECIMAL(15,0);
    DECLARE v_TotalDiscount    DECIMAL(15,0);
    DECLARE v_LineNet          DECIMAL(15,0);
    DECLARE v_NetRevenue       DECIMAL(15,0) DEFAULT 0;
    DECLARE cur_delivered_items CURSOR FOR
        SELECT hi.Order_ID,
               hi.Quantity * hi.Unit_Price,
               o.Points_Redeemed
        FROM ORDER_ITEM hi
        JOIN ORDERS o ON o.Order_ID = hi.Order_ID
        WHERE hi.Product_ID = p_ProductID
          AND o.Order_Status = 'Delivered Successfully'
          AND YEAR(o.Order_Date) = p_Year;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    IF p_ProductID IS NULL
       OR NOT EXISTS (SELECT 1 FROM PRODUCT WHERE Product_ID = p_ProductID) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Product ID does not exist.';
    END IF;

    IF p_Year IS NULL OR p_Year < 2000 OR p_Year > 2100 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Year must be between 2000 and 2100.';
    END IF;

    OPEN cur_delivered_items;

    item_loop: LOOP
        FETCH cur_delivered_items
            INTO v_OrderID, v_LineGross, v_PointsRedeemed;

        IF v_done = 1 THEN
            LEAVE item_loop;
        END IF;

        SELECT COALESCE(SUM(Quantity * Unit_Price), 0)
        INTO v_OrderSubtotal
        FROM ORDER_ITEM
        WHERE Order_ID = v_OrderID;

        IF v_OrderSubtotal <= 0 THEN
            SET v_LineNet = v_LineGross;
        ELSE
            SELECT COALESCE(SUM(
                       LEAST(
                           FLOOR(v_OrderSubtotal * pr.Discount_Percentage / 100),
                           pr.Max_Discount_Value
                       )
                   ), 0)
            INTO v_VoucherDiscount
            FROM USE_VOUCHER uv
            JOIN PROMOTION pr ON pr.Promotion_ID = uv.Promotion_ID
            WHERE uv.Order_ID = v_OrderID;

            SET v_VoucherDiscount = LEAST(v_VoucherDiscount, v_OrderSubtotal);
            SET v_TotalDiscount = LEAST(
                v_OrderSubtotal,
                v_VoucherDiscount + IFNULL(v_PointsRedeemed, 0) * 100
            );

            SET v_LineNet = v_LineGross
                - (v_TotalDiscount * v_LineGross / v_OrderSubtotal);
        END IF;

        SET v_NetRevenue = v_NetRevenue + GREATEST(0, v_LineNet);
    END LOOP;

    CLOSE cur_delivered_items;

    RETURN ROUND(v_NetRevenue, 0);
END$$

DELIMITER ;
