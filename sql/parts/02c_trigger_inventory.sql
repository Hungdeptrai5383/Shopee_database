-- =====================================================================
-- 02c_trigger_inventory.sql | Owner: Hung-D | Plan: M7 (2.2.1)
-- Inventory trigger on HAS_ITEM I/U/D and ORDERS status; include the table 'DML event, violation, behaviour'
-- Rules: end the file with "DELIMITER ;" if you used DELIMITER $$.
--        Errors: SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '...';
-- TODO: implement (this stub is comments only so the build runs clean).
-- =====================================================================


DELIMITER //

-- 1. BEFORE INSERT ON HAS_ITEM:
-- Validate Seller Ownership & Stock Availability
CREATE TRIGGER trg_orderitem_bi_inventory
BEFORE INSERT ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_OrderSellerID INT;
    DECLARE v_ProductSellerID INT;
    DECLARE v_CurrentStock INT;

    SELECT Seller_ID
    INTO v_OrderSellerID
    FROM ORDERS
    WHERE Order_ID = NEW.Order_ID;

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


-- 2. AFTER INSERT ON HAS_ITEM:
-- Deduct Available Stock
CREATE TRIGGER trg_orderitem_ai_deduct_stock
AFTER INSERT ON HAS_ITEM
FOR EACH ROW
BEGIN
    UPDATE PRODUCT
    SET Stock_Quantity = Stock_Quantity - NEW.Quantity
    WHERE Product_ID = NEW.Product_ID;
END//


-- 3. BEFORE UPDATE ON HAS_ITEM:
-- Validate Quantity Increase
CREATE TRIGGER trg_orderitem_bu_inventory
BEFORE UPDATE ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_CurrentStock INT;
    DECLARE v_Delta INT;

    SET v_Delta = NEW.Quantity - OLD.Quantity;

    IF v_Delta > 0 THEN
        SELECT Stock_Quantity
        INTO v_CurrentStock
        FROM PRODUCT
        WHERE Product_ID = NEW.Product_ID;

        IF v_Delta > v_CurrentStock THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Insufficient stock quantity for quantity increase.';
        END IF;
    END IF;
END//


-- 4. AFTER UPDATE ON HAS_ITEM:
-- Adjust Stock Delta
CREATE TRIGGER trg_orderitem_au_adjust_stock
AFTER UPDATE ON HAS_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_Delta INT;

    SET v_Delta = NEW.Quantity - OLD.Quantity;

    IF v_Delta <> 0 THEN
        UPDATE PRODUCT
        SET Stock_Quantity = Stock_Quantity - v_Delta
        WHERE Product_ID = NEW.Product_ID;
    END IF;
END//


-- 5. AFTER DELETE ON HAS_ITEM:
-- Restore Stock
CREATE TRIGGER trg_orderitem_ad_restore_stock
AFTER DELETE ON HAS_ITEM
FOR EACH ROW
BEGIN
    UPDATE PRODUCT
    SET Stock_Quantity = Stock_Quantity + OLD.Quantity
    WHERE Product_ID = OLD.Product_ID;
END//


-- 6. AFTER UPDATE ON ORDERS:
-- Restore Stock when Order is Cancelled
CREATE TRIGGER trg_orders_au_restore_cancelled_stock
AFTER UPDATE ON ORDERS
FOR EACH ROW
BEGIN
    IF NEW.Order_Status = 'Cancelled'
       AND OLD.Order_Status <> 'Cancelled' THEN

        UPDATE PRODUCT p
        JOIN HAS_ITEM oi
            ON p.Product_ID = oi.Product_ID
        SET p.Stock_Quantity = p.Stock_Quantity + oi.Quantity
        WHERE oi.Order_ID = NEW.Order_ID;

    END IF;
END//

DELIMITER ;
