USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_OrderSubtotal$$
CREATE FUNCTION fn_OrderSubtotal(p_OrderID INT) RETURNS DECIMAL(15,0)
READS SQL DATA
BEGIN
  DECLARE v_sub DECIMAL(15,0);
  SELECT COALESCE(SUM(Quantity * Unit_Price), 0) INTO v_sub
  FROM HAS_ITEM WHERE Order_ID = p_OrderID;
  RETURN v_sub;
END$$

-- Per voucher: MIN(subtotal * pct / 100, Max_Discount_Value); the sum of all
-- vouchers is capped at the subtotal.
DROP FUNCTION IF EXISTS fn_OrderVoucherDiscount$$
CREATE FUNCTION fn_OrderVoucherDiscount(p_OrderID INT) RETURNS DECIMAL(15,0)
READS SQL DATA
BEGIN
  DECLARE v_sub  DECIMAL(15,0);
  DECLARE v_disc DECIMAL(15,0);
  SET v_sub = fn_OrderSubtotal(p_OrderID);
  SELECT COALESCE(SUM(LEAST(FLOOR(v_sub * p.Discount_Percentage / 100), p.Max_Discount_Value)), 0)
    INTO v_disc
  FROM USE_VOUCHER uv JOIN PROMOTION p ON p.Promotion_ID = uv.Promotion_ID
  WHERE uv.Order_ID = p_OrderID;
  RETURN LEAST(v_disc, v_sub);
END$$

-- Reward_Points = points earned on Delivered orders - points redeemed on
-- non-cancelled orders (a cancelled order refunds its redeemed points).
DROP PROCEDURE IF EXISTS sp_RecalcBuyerPoints$$
CREATE PROCEDURE sp_RecalcBuyerPoints(IN p_BuyerID INT)
BEGIN
  DECLARE v_points BIGINT;
  DECLARE v_msg VARCHAR(128);
  SELECT COALESCE(SUM(CASE WHEN Order_Status = 'Delivered Successfully' THEN Points_Earned ELSE 0 END), 0)
       - COALESCE(SUM(CASE WHEN Order_Status <> 'Cancelled' THEN Points_Redeemed ELSE 0 END), 0)
    INTO v_points
  FROM ORDERS WHERE Buyer_ID = p_BuyerID;

  IF v_points < 0 THEN
    SET v_msg = LEFT(CONCAT('Reward_Points for buyer ', p_BuyerID,
                       ' would become negative (', v_points, '): redeemed points exceed earned points'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  UPDATE BUYER SET Reward_Points = v_points WHERE User_ID = p_BuyerID;
END$$

-- ---------------------------------------------------------------------
-- Total participation: every BUYER has exactly one CART
-- (UNIQUE(Buyer_ID) gives "at most one", this gives "at least one")
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_buyer_ai_create_cart$$
CREATE TRIGGER trg_buyer_ai_create_cart AFTER INSERT ON BUYER
FOR EACH ROW
BEGIN
  INSERT INTO CART (Buyer_ID) VALUES (NEW.User_ID);
END$$

-- ---------------------------------------------------------------------
-- ORDERS: validation on INSERT  (A1 constraint 5 + lifecycle start)
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_orders_bi_validate$$
CREATE TRIGGER trg_orders_bi_validate BEFORE INSERT ON ORDERS
FOR EACH ROW
BEGIN
  DECLARE v_acct   VARCHAR(10);
  DECLARE v_points INT;
  DECLARE v_msg    VARCHAR(128);

  IF NEW.Order_Status <> 'Pending' THEN
    SET v_msg = LEFT(CONCAT('A new order must start as Pending (received ''', NEW.Order_Status, ''')'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  IF NEW.Points_Redeemed > 0 THEN
    SELECT u.Account_Status, b.Reward_Points INTO v_acct, v_points
    FROM BUYER b JOIN USER u ON u.User_ID = b.User_ID
    WHERE b.User_ID = NEW.Buyer_ID;

    IF v_acct IS NOT NULL AND v_acct <> 'Active' THEN
      SET v_msg = LEFT(CONCAT('Reward points can only be redeemed by an Active buyer account (buyer ',
                         NEW.Buyer_ID, ' is ', v_acct, ')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
    IF NEW.Points_Redeemed > v_points THEN
      SET v_msg = LEFT(CONCAT('Points_Redeemed (', NEW.Points_Redeemed,
                         ') exceeds the buyer''s available Reward_Points (', v_points, ')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
  END IF;

  -- derived values start at 0: the order has no items yet
  SET NEW.Total_Amount  = 0;
  SET NEW.Points_Earned = 0;
END$$

-- ---------------------------------------------------------------------
-- ORDERS: validation on UPDATE (A1 constraints 2 and 5)
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_orders_bu_validate$$
CREATE TRIGGER trg_orders_bu_validate BEFORE UPDATE ON ORDERS
FOR EACH ROW
BEGIN
  DECLARE v_acct   VARCHAR(10);
  DECLARE v_points INT;
  DECLARE v_items  INT;
  DECLARE v_latest VARCHAR(20);
  DECLARE v_msg    VARCHAR(128);

  IF NEW.Buyer_ID <> OLD.Buyer_ID OR NEW.Seller_ID <> OLD.Seller_ID THEN
    SET v_msg = LEFT(CONCAT('Buyer_ID and Seller_ID of order ', OLD.Order_ID, ' cannot be changed'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  IF NEW.Order_Date <> OLD.Order_Date THEN
    SET v_msg = LEFT(CONCAT('Order_Date of order ', OLD.Order_ID, ' cannot be changed'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  -- Order lifecycle (constraint 2):
  -- Pending -> Processing -> In Transit -> Delivered Successfully; Cancelled only from Pending/Processing
  IF NEW.Order_Status <> OLD.Order_Status THEN
    IF OLD.Order_Status IN ('Delivered Successfully', 'Cancelled') THEN
      SET v_msg = LEFT(CONCAT('Order ', OLD.Order_ID, ' is ''', OLD.Order_Status,
                         ''' (final) and cannot change to ''', NEW.Order_Status, ''''), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    ELSEIF NEW.Order_Status = 'Cancelled' THEN
      IF OLD.Order_Status NOT IN ('Pending', 'Processing') THEN
        SET v_msg = LEFT(CONCAT('Order ', OLD.Order_ID, ' cannot be cancelled: it is already ''',
                           OLD.Order_Status, ''' (only Pending or Processing orders can be cancelled)'), 128);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
      END IF;
    ELSEIF NOT ((OLD.Order_Status = 'Pending'    AND NEW.Order_Status = 'Processing')
             OR (OLD.Order_Status = 'Processing' AND NEW.Order_Status = 'In Transit')
             OR (OLD.Order_Status = 'In Transit' AND NEW.Order_Status = 'Delivered Successfully')) THEN
      SET v_msg = LEFT(CONCAT('Invalid status change for order ', OLD.Order_ID, ': ''', OLD.Order_Status,
                         ''' -> ''', NEW.Order_Status, ''''), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- every order that is processed must contain at least one item
    IF NEW.Order_Status = 'Processing' THEN
      SELECT COUNT(*) INTO v_items FROM HAS_ITEM WHERE Order_ID = OLD.Order_ID;
      IF v_items = 0 THEN
        SET v_msg = LEFT(CONCAT('Order ', OLD.Order_ID, ' has no items and cannot move to Processing'), 128);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
      END IF;
    END IF;

    -- Delivered only when the LATEST tracking row says Delivered (insert the tracking row first)
    IF NEW.Order_Status = 'Delivered Successfully' THEN
      SELECT Delivery_Status INTO v_latest
      FROM DELIVERY_TRACKING WHERE Order_ID = OLD.Order_ID
      ORDER BY Status_Timestamp DESC, Tracking_ID DESC LIMIT 1;
      IF v_latest IS NULL OR v_latest <> 'Delivered' THEN
        SET v_msg = LEFT(CONCAT('Order ', OLD.Order_ID, ' cannot be Delivered Successfully: latest tracking status is ',
                           IFNULL(CONCAT('''', v_latest, ''''), 'missing')), 128);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
      END IF;
    END IF;
  END IF;

  -- Points redemption (constraint 5)
  IF NEW.Points_Redeemed <> OLD.Points_Redeemed THEN
    IF OLD.Order_Status <> 'Pending' THEN
      SET v_msg = LEFT(CONCAT('Points_Redeemed of order ', OLD.Order_ID,
                         ' can only be changed while the order is Pending (status: ''', OLD.Order_Status, ''')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
    SELECT u.Account_Status, b.Reward_Points INTO v_acct, v_points
    FROM BUYER b JOIN USER u ON u.User_ID = b.User_ID
    WHERE b.User_ID = NEW.Buyer_ID;

    IF NEW.Points_Redeemed > OLD.Points_Redeemed AND v_acct <> 'Active' THEN
      SET v_msg = LEFT(CONCAT('Reward points can only be redeemed by an Active buyer account (buyer ',
                         NEW.Buyer_ID, ' is ', v_acct, ')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
    IF NEW.Points_Redeemed > v_points + OLD.Points_Redeemed THEN
      SET v_msg = LEFT(CONCAT('Points_Redeemed (', NEW.Points_Redeemed,
                         ') exceeds the buyer''s available Reward_Points (', v_points + OLD.Points_Redeemed, ')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
  END IF;
END$$

-- ---------------------------------------------------------------------
-- ORDERS: derived attributes, in dependency order (Total_Amount first)
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_orders_bu_derive$$
CREATE TRIGGER trg_orders_bu_derive BEFORE UPDATE ON ORDERS
FOR EACH ROW FOLLOWS trg_orders_bu_validate
BEGIN
  DECLARE v_sub  DECIMAL(15,0);
  DECLARE v_disc DECIMAL(15,0);

  -- 1) Total_Amount = MAX(0, subtotal - voucher discounts - Points_Redeemed * 100)
  SET v_sub  = fn_OrderSubtotal(NEW.Order_ID);
  SET v_disc = fn_OrderVoucherDiscount(NEW.Order_ID);
  SET NEW.Total_Amount = GREATEST(0, v_sub - v_disc - NEW.Points_Redeemed * 100);

  -- 2) Points_Earned depends on Total_Amount (1 point per 10,000 VND) and only counts when Delivered
  SET NEW.Points_Earned = IF(NEW.Order_Status = 'Delivered Successfully',
                             FLOOR(NEW.Total_Amount / 10000), 0);
END$$

-- 3) BUYER.Reward_Points depends on Points_Earned / Points_Redeemed of all the buyer's orders
DROP TRIGGER IF EXISTS trg_orders_ai_points$$
CREATE TRIGGER trg_orders_ai_points AFTER INSERT ON ORDERS
FOR EACH ROW
BEGIN
  CALL sp_RecalcBuyerPoints(NEW.Buyer_ID);
END$$

DROP TRIGGER IF EXISTS trg_orders_au_points$$
CREATE TRIGGER trg_orders_au_points AFTER UPDATE ON ORDERS
FOR EACH ROW
BEGIN
  CALL sp_RecalcBuyerPoints(NEW.Buyer_ID);
END$$

DROP TRIGGER IF EXISTS trg_orders_ad_points$$
CREATE TRIGGER trg_orders_ad_points AFTER DELETE ON ORDERS
FOR EACH ROW
BEGIN
  CALL sp_RecalcBuyerPoints(OLD.Buyer_ID);
END$$

-- ---------------------------------------------------------------------
-- HAS_ITEM / USE_VOUCHER: any change re-derives the parent order.
-- "Touching" the order fires the ORDERS BEFORE/AFTER UPDATE triggers above.
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_hasitem_ai_total$$
CREATE TRIGGER trg_hasitem_ai_total AFTER INSERT ON HAS_ITEM
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = NEW.Order_ID;
END$$

DROP TRIGGER IF EXISTS trg_hasitem_au_total$$
CREATE TRIGGER trg_hasitem_au_total AFTER UPDATE ON HAS_ITEM
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = NEW.Order_ID;
  IF OLD.Order_ID <> NEW.Order_ID THEN
    UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = OLD.Order_ID;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_hasitem_ad_total$$
CREATE TRIGGER trg_hasitem_ad_total AFTER DELETE ON HAS_ITEM
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = OLD.Order_ID;
END$$

-- Voucher must be valid on the order date, and only on a Pending order.
-- Shared helper so INSERT and UPDATE triggers do not duplicate logic.
DROP PROCEDURE IF EXISTS sp_CheckVoucherUsage$$
CREATE PROCEDURE sp_CheckVoucherUsage(IN p_OrderID INT, IN p_PromotionID INT)
BEGIN
  DECLARE v_status VARCHAR(25);
  DECLARE v_odate  DATE;
  DECLARE v_start  DATE;
  DECLARE v_end    DATE;
  DECLARE v_msg    VARCHAR(128);

  SELECT Order_Status, DATE(Order_Date) INTO v_status, v_odate
  FROM ORDERS WHERE Order_ID = p_OrderID;
  SELECT Start_Date, End_Date INTO v_start, v_end
  FROM PROMOTION WHERE Promotion_ID = p_PromotionID;

  IF v_status IS NOT NULL AND v_status <> 'Pending' THEN
    SET v_msg = LEFT(CONCAT('A voucher can only be applied to a Pending order (order ',
                       p_OrderID, ' is ''', v_status, ''')'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;
  IF v_odate IS NOT NULL AND v_start IS NOT NULL AND (v_odate < v_start OR v_odate > v_end) THEN
    SET v_msg = LEFT(CONCAT('Promotion ', p_PromotionID, ' is valid ', v_start, ' to ', v_end,
                       ' and cannot be used on order ', p_OrderID, ' dated ', v_odate), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_voucher_bi$$
CREATE TRIGGER trg_voucher_bi BEFORE INSERT ON USE_VOUCHER
FOR EACH ROW
BEGIN
  CALL sp_CheckVoucherUsage(NEW.Order_ID, NEW.Promotion_ID);
END$$

DROP TRIGGER IF EXISTS trg_voucher_bu$$
CREATE TRIGGER trg_voucher_bu BEFORE UPDATE ON USE_VOUCHER
FOR EACH ROW
BEGIN
  DECLARE v_old_status VARCHAR(25);
  DECLARE v_msg        VARCHAR(128);

  IF OLD.Order_ID <> NEW.Order_ID THEN
    SELECT Order_Status INTO v_old_status FROM ORDERS WHERE Order_ID = OLD.Order_ID;
    IF v_old_status IS NOT NULL AND v_old_status <> 'Pending' THEN
      SET v_msg = LEFT(CONCAT('A voucher can only be modified on a Pending order (order ',
                         OLD.Order_ID, ' is ''', v_old_status, ''')'), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
  END IF;

  CALL sp_CheckVoucherUsage(NEW.Order_ID, NEW.Promotion_ID);
END$$

DROP TRIGGER IF EXISTS trg_voucher_bd$$
CREATE TRIGGER trg_voucher_bd BEFORE DELETE ON USE_VOUCHER
FOR EACH ROW
BEGIN
  DECLARE v_status VARCHAR(25);
  DECLARE v_msg    VARCHAR(128);

  SELECT Order_Status INTO v_status FROM ORDERS WHERE Order_ID = OLD.Order_ID;
  IF v_status IS NOT NULL AND v_status <> 'Pending' THEN
    SET v_msg = LEFT(CONCAT('A voucher can only be removed from a Pending order (order ',
                       OLD.Order_ID, ' is ''', v_status, ''')'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_voucher_ai_total$$
CREATE TRIGGER trg_voucher_ai_total AFTER INSERT ON USE_VOUCHER
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = NEW.Order_ID;
END$$

DROP TRIGGER IF EXISTS trg_voucher_au_total$$
CREATE TRIGGER trg_voucher_au_total AFTER UPDATE ON USE_VOUCHER
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = NEW.Order_ID;
  IF OLD.Order_ID <> NEW.Order_ID THEN
    UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = OLD.Order_ID;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_voucher_ad_total$$
CREATE TRIGGER trg_voucher_ad_total AFTER DELETE ON USE_VOUCHER
FOR EACH ROW
BEGIN
  UPDATE ORDERS SET Total_Amount = Total_Amount WHERE Order_ID = OLD.Order_ID;
END$$

-- ---------------------------------------------------------------------
-- DELIVERY_TRACKING: Status_Timestamp >= Order_Date (A1 constraint 8).
-- One shared procedure so the INSERT and UPDATE triggers do not duplicate logic.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_CheckTrackingTimestamp$$
CREATE PROCEDURE sp_CheckTrackingTimestamp(IN p_OrderID INT, IN p_Timestamp DATETIME)
BEGIN
  DECLARE v_odate DATETIME;
  DECLARE v_msg   VARCHAR(128);
  SELECT Order_Date INTO v_odate FROM ORDERS WHERE Order_ID = p_OrderID;
  IF v_odate IS NOT NULL AND p_Timestamp < v_odate THEN
    SET v_msg = LEFT(CONCAT('Status_Timestamp (', p_Timestamp, ') is earlier than Order_Date (',
                       v_odate, ') of order ', p_OrderID), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_tracking_bi_validate$$
CREATE TRIGGER trg_tracking_bi_validate BEFORE INSERT ON DELIVERY_TRACKING
FOR EACH ROW
BEGIN
  CALL sp_CheckTrackingTimestamp(NEW.Order_ID, NEW.Status_Timestamp);
END$$

DROP TRIGGER IF EXISTS trg_tracking_bu_validate$$
CREATE TRIGGER trg_tracking_bu_validate BEFORE UPDATE ON DELIVERY_TRACKING
FOR EACH ROW
BEGIN
  CALL sp_CheckTrackingTimestamp(NEW.Order_ID, NEW.Status_Timestamp);
END$$

DELIMITER ;