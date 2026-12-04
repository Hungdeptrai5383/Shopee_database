-- =====================================================================
-- 03b_order_data.sql | Owner: Huy | Plan: M14
-- Insert meaningful order-side data and progress valid orders through
-- the delivery lifecycle so derived-value triggers can demonstrate results.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

-- Safe cleanup for rerunnable order demo data.
DROP PROCEDURE IF EXISTS sp_ClearHuyOrderData$$
CREATE PROCEDURE sp_ClearHuyOrderData()
BEGIN
    DELETE FROM REVIEW
     WHERE (Buyer_ID, Product_ID, Review_ID) IN (
        (1, 1, 1001), (2, 5, 1002), (3, 8, 1003), (4, 11, 1004),
        (5, 15, 1005), (1, 2, 1006), (2, 6, 1007), (3, 9, 1008)
     );

    DELETE FROM DELIVERY_TRACKING
     WHERE Order_ID BETWEEN 1001 AND 1010;

    DELETE FROM USE_VOUCHER
     WHERE Order_ID BETWEEN 1001 AND 1010;

    DELETE FROM ORDER_ITEM
     WHERE Order_ID BETWEEN 1001 AND 1010;

    DELETE FROM ORDERS
     WHERE Order_ID BETWEEN 1001 AND 1010;
END$$

CALL sp_ClearHuyOrderData()$$
DROP PROCEDURE IF EXISTS sp_ClearHuyOrderData$$

DELIMITER ;

-- Pending order fixtures use buyer, seller and product IDs from 03a_catalog_data.sql.
INSERT INTO ORDERS (
    Order_ID, Order_Date, Order_Status, Delivery_Address,
    Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID
) VALUES
    (1001, '2026-01-12 09:30:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'COD', 0, 1, 7),
    (1002, '2026-02-18 14:15:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'Bank Transfer', 0, 2, 8),
    (1003, '2026-03-25 11:00:00', 'Pending', '8 Tran Hung Dao, Da Nang', 'E-Wallet', 0, 3, 9),
    (1004, '2026-04-10 16:45:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 4, 10),
    (1005, '2026-05-22 10:20:00', 'Pending', '90 Cach Mang Thang 8, Ho Chi Minh City', 'COD', 0, 5, 11),
    (1006, '2026-06-08 13:10:00', 'Pending', '33 Vo Van Tan, Da Nang', 'Bank Transfer', 0, 1, 7),
    (1007, '2026-07-14 08:50:00', 'Pending', '61 Ly Thuong Kiet, Hanoi', 'E-Wallet', 0, 2, 8),
    (1008, '2026-08-19 15:30:00', 'Pending', '18 Hai Ba Trung, Ho Chi Minh City', 'COD', 0, 3, 9),
    (1009, '2026-09-05 12:40:00', 'Pending', '76 Ba Trieu, Hanoi', 'Credit Card', 0, 4, 10),
    (1010, '2026-10-27 17:20:00', 'Pending', '52 Bach Dang, Da Nang', 'Bank Transfer', 0, 5, 11);

INSERT INTO ORDER_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES
    (1001, 1, 1, 29990000),
    (1002, 5, 1,  3990000),
    (1003, 8, 1,  5690000),
    (1004, 11, 2,  550000),
    (1005, 15, 4,  290000),
    (1006, 2, 1, 27490000),
    (1007, 6, 1, 15900000),
    (1008, 9, 2,  7490000),
    (1009, 12, 3, 1250000),
    (1010, 16, 2,  310000);

-- Apply valid promotions only when the promotion rows exist.
-- Promotion IDs 1-3 are the shared catalog demo IDs.
INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID)
SELECT 1001, 1 WHERE EXISTS (SELECT 1 FROM PROMOTION WHERE Promotion_ID = 1);

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID)
SELECT 1002, 2 WHERE EXISTS (SELECT 1 FROM PROMOTION WHERE Promotion_ID = 2);

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID)
SELECT 1006, 1 WHERE EXISTS (SELECT 1 FROM PROMOTION WHERE Promotion_ID = 1);

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID)
SELECT 1007, 2 WHERE EXISTS (SELECT 1 FROM PROMOTION WHERE Promotion_ID = 2);

-- Progress first eight orders to delivered status.
INSERT INTO DELIVERY_TRACKING (
    Order_ID, Tracking_ID, Delivery_Status,
    Status_Timestamp, Delivery_Notes, Shipper_ID
) VALUES
    (1001, 1001, 'Delivered', '2026-01-14 14:00:00', 'Delivered to the customer', 13),
    (1002, 1002, 'Delivered', '2026-02-20 15:30:00', 'Delivered successfully', 14),
    (1003, 1003, 'Delivered', '2026-03-27 13:20:00', 'Received by the buyer', 13),
    (1004, 1004, 'Delivered', '2026-04-12 11:10:00', 'Delivered successfully', 14),
    (1005, 1005, 'Delivered', '2026-05-24 16:40:00', 'Received by the buyer', 13),
    (1006, 1006, 'Delivered', '2026-06-10 10:30:00', 'Delivered successfully', 14),
    (1007, 1007, 'Delivered', '2026-07-16 09:20:00', 'Received by the buyer', 13),
    (1008, 1008, 'Delivered', '2026-08-21 14:50:00', 'Delivered successfully', 14);

UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID BETWEEN 1001 AND 1008;
UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID BETWEEN 1001 AND 1008;
UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID BETWEEN 1001 AND 1008;

-- Insert verified reviews only for buyers who received the delivered products.
INSERT INTO REVIEW (
    Buyer_ID, Product_ID, Review_ID, Rating_Stars, Comment_Text, Review_Date
) VALUES
    (1, 1, 1001, 5, 'Excellent product quality and fast delivery.', '2026-01-15 10:00:00'),
    (2, 5, 1002, 4, 'Good value and accurate description.', '2026-02-21 12:00:00'),
    (3, 8, 1003, 5, 'Works perfectly for my daily use.', '2026-03-28 09:30:00'),
    (4, 11, 1004, 4, 'The product matches the listing.', '2026-04-13 15:20:00'),
    (5, 15, 1005, 5, 'Very satisfied with this purchase.', '2026-05-25 11:10:00'),
    (1, 2, 1006, 4, 'Reliable and delivered on schedule.', '2026-06-11 16:00:00'),
    (2, 6, 1007, 5, 'Great quality and responsive seller.', '2026-07-17 10:40:00'),
    (3, 9, 1008, 4, 'Good product overall.', '2026-08-22 13:30:00');
