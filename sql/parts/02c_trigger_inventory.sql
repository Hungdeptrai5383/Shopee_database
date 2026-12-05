-- =====================================================================
-- 02c_trigger_inventory.sql | Owner: Hung-D | Plan: M7 (2.2.1)
-- Inventory and seller-ownership enforcement for HAS_ITEM and ORDERS.
-- =====================================================================
-- DML EVENT                    | VIOLATION                              | BEHAVIOUR
-- BEFORE INSERT ON HAS_ITEM    | Non-Pending order / wrong seller/stock | Reject insert
-- AFTER INSERT ON HAS_ITEM     | Valid item                             | Deduct requested stock
-- BEFORE UPDATE ON HAS_ITEM    | Non-Pending order / wrong seller/stock | Reject update
-- AFTER UPDATE ON HAS_ITEM     | Valid quantity/product change          | Apply stock delta or transfer
-- BEFORE DELETE ON HAS_ITEM    | Non-Pending order (final/in-progress)  | Reject delete before 02b recomputes
-- AFTER DELETE ON HAS_ITEM     | Valid delete on Pending order          | Restore stock
-- AFTER UPDATE ON ORDERS       | Enters Cancelled                       | Restore each item's stock once

DROP TRIGGER IF EXISTS trg_orderitem_bi_inventory;
DROP TRIGGER IF EXISTS trg_orderitem_ai_deduct_stock;
DROP TRIGGER IF EXISTS trg_orderitem_bu_inventory;
DROP TRIGGER IF EXISTS trg_orderitem_au_adjust_stock;
DROP TRIGGER IF EXISTS trg_orderitem_ad_restore_stock;
DROP TRIGGER IF EXISTS trg_orders_au_restore_cancelled_stock;

DROP TRIGGER IF EXISTS trg_hasitem_before_insert;
DROP TRIGGER IF EXISTS trg_hasitem_after_insert;
DROP TRIGGER IF EXISTS trg_hasitem_before_update;
DROP TRIGGER IF EXISTS trg_hasitem_after_update;
DROP TRIGGER IF EXISTS trg_hasitem_before_delete;
DROP TRIGGER IF EXISTS trg_hasitem_after_delete;
DROP TRIGGER IF EXISTS trg_orders_after_update_stock;

DELIMITER //

CREATE TRIGGER trg_hasitem_before_insert
BEFORE INSERT ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_OrderSellerID INT;
    DECLARE v_OrderStatus VARCHAR(25);
    DECLARE v_ProductSellerID INT;
    DECLARE v_CurrentStock INT;

    SELECT Seller_ID, Order_Status
      INTO v_OrderSellerID, v_OrderStatus
      FROM ORDERS
     WHERE Order_ID = NEW.Order_ID;

    IF v_OrderStatus IN ('Cancelled', 'Delivered Successfully') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot add items to a cancelled or delivered order.';
    ELSEIF v_OrderStatus IS NOT NULL AND v_OrderStatus <> 'Pending' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot add items to an order that is no longer Pending.';
    END IF;

    SELECT Seller_ID, Stock_Quantity
      INTO v_ProductSellerID, v_CurrentStock
      FROM PRODUCT
     WHERE Product_ID = NEW.Product_ID;

    IF v_OrderSellerID <> v_ProductSellerID THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order item product does not belong to the order seller.';
    END IF;

    IF NEW.Quantity > v_CurrentStock THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Requested quantity exceeds available stock quantity.';
    END IF;
END//

CREATE TRIGGER trg_hasitem_after_insert
AFTER INSERT ON HAS_ITEM
FOR EACH ROW
BEGIN
    UPDATE PRODUCT
       SET Stock_Quantity = Stock_Quantity - NEW.Quantity
     WHERE Product_ID = NEW.Product_ID;
END//

CREATE TRIGGER trg_hasitem_before_update
BEFORE UPDATE ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_OldOrderStatus VARCHAR(25);
    DECLARE v_NewOrderStatus VARCHAR(25);
    DECLARE v_NewOrderSellerID INT;
    DECLARE v_ProductSellerID INT;
    DECLARE v_CurrentStock INT;
    DECLARE v_RequiredStock INT;

    SELECT Order_Status
      INTO v_OldOrderStatus
      FROM ORDERS
     WHERE Order_ID = OLD.Order_ID;

    SELECT Seller_ID, Order_Status
      INTO v_NewOrderSellerID, v_NewOrderStatus
      FROM ORDERS
     WHERE Order_ID = NEW.Order_ID;

    IF v_OldOrderStatus IN ('Cancelled', 'Delivered Successfully')
       OR v_NewOrderStatus IN ('Cancelled', 'Delivered Successfully') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot update items on a cancelled or delivered order.';
    ELSEIF (v_OldOrderStatus IS NOT NULL AND v_OldOrderStatus <> 'Pending')
        OR (v_NewOrderStatus IS NOT NULL AND v_NewOrderStatus <> 'Pending') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot update items on an order that is no longer Pending.';
    END IF;

    SELECT Seller_ID, Stock_Quantity
      INTO v_ProductSellerID, v_CurrentStock
      FROM PRODUCT
     WHERE Product_ID = NEW.Product_ID;

    IF v_NewOrderSellerID <> v_ProductSellerID THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order item product does not belong to the order seller.';
    END IF;

    SET v_RequiredStock = NEW.Quantity;
    IF NEW.Product_ID = OLD.Product_ID THEN
        SET v_RequiredStock = NEW.Quantity - OLD.Quantity;
    END IF;

    IF v_RequiredStock > v_CurrentStock THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Insufficient stock quantity for quantity increase.';
    END IF;
END//

CREATE TRIGGER trg_hasitem_after_update
AFTER UPDATE ON HAS_ITEM
FOR EACH ROW
BEGIN
    IF NEW.Product_ID = OLD.Product_ID THEN
        IF NEW.Quantity <> OLD.Quantity THEN
            UPDATE PRODUCT
               SET Stock_Quantity = Stock_Quantity - (NEW.Quantity - OLD.Quantity)
             WHERE Product_ID = NEW.Product_ID;
        END IF;
    ELSE
        UPDATE PRODUCT
           SET Stock_Quantity = Stock_Quantity + OLD.Quantity
         WHERE Product_ID = OLD.Product_ID;

        UPDATE PRODUCT
           SET Stock_Quantity = Stock_Quantity - NEW.Quantity
         WHERE Product_ID = NEW.Product_ID;
    END IF;
END//

CREATE TRIGGER trg_hasitem_before_delete
BEFORE DELETE ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_OrderStatus VARCHAR(25);

    SELECT Order_Status
      INTO v_OrderStatus
      FROM ORDERS
     WHERE Order_ID = OLD.Order_ID;

    IF v_OrderStatus IN ('Cancelled', 'Delivered Successfully') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot delete items from a cancelled or delivered order.';
    ELSEIF v_OrderStatus IS NOT NULL AND v_OrderStatus <> 'Pending' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot delete items from an order that is no longer Pending.';
    END IF;
END//

CREATE TRIGGER trg_hasitem_after_delete
AFTER DELETE ON HAS_ITEM
FOR EACH ROW
BEGIN
    UPDATE PRODUCT
       SET Stock_Quantity = Stock_Quantity + OLD.Quantity
     WHERE Product_ID = OLD.Product_ID;
END//

CREATE TRIGGER trg_orders_after_update_stock
AFTER UPDATE ON ORDERS
FOR EACH ROW
BEGIN
    IF NEW.Order_Status = 'Cancelled'
       AND OLD.Order_Status <> 'Cancelled' THEN
        UPDATE PRODUCT p
        JOIN HAS_ITEM hi ON hi.Product_ID = p.Product_ID
           SET p.Stock_Quantity = p.Stock_Quantity + hi.Quantity
         WHERE hi.Order_ID = NEW.Order_ID;
    END IF;
END//

DELIMITER ;
