-- =====================================================================
-- 03b_order_data.sql | Owner: Huy | Plan: M14
-- Order, line-item, voucher, delivery and verified-review demo fixtures.
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_ClearHuyOrderData$$
CREATE PROCEDURE sp_ClearHuyOrderData()
BEGIN
    DELETE FROM REVIEW
     WHERE (Buyer_ID, Product_ID, Review_ID) IN (
        (1, 8, 1001), (2, 1, 1002), (3, 5, 1003), (4, 7, 1004)
     );

    DELETE FROM DELIVERY_TRACKING
     WHERE Order_ID BETWEEN 1001 AND 1014;

    DELETE FROM USE_VOUCHER
     WHERE Order_ID BETWEEN 1001 AND 1014;

    DELETE FROM HAS_ITEM
     WHERE Order_ID BETWEEN 1001 AND 1014;

    DELETE FROM ORDERS
     WHERE Order_ID BETWEEN 1001 AND 1014;
END$$

CALL sp_ClearHuyOrderData()$$
DROP PROCEDURE IF EXISTS sp_ClearHuyOrderData$$

DELIMITER ;

INSERT INTO ORDERS (
    Order_ID, Order_Date, Order_Status, Delivery_Address,
    Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID
) VALUES
    (1001, '2026-01-12 09:30:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'COD', 0, 1, 9),
    (1002, '2026-02-18 14:15:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Bank Transfer', 0, 1, 9),
    (1003, '2026-03-25 11:00:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'E-Wallet', 0, 1, 9),
    (1004, '2026-04-10 16:45:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Credit Card', 0, 1, 9),
    (1005, '2026-05-22 10:20:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'COD', 0, 1, 9),
    (1006, '2026-06-08 13:10:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Bank Transfer', 0, 1, 9),
    (1007, '2026-07-14 08:50:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'E-Wallet', 0, 1, 9),
    (1008, '2026-08-19 15:30:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'COD', 0, 1, 9),
    (1009, '2026-09-05 12:40:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Credit Card', 0, 1, 9),
    (1010, '2026-10-27 17:20:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Bank Transfer', 0, 1, 9),
    (1011, '2026-11-02 10:00:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'COD', 0, 2, 7),
    (1012, '2026-11-04 10:00:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'E-Wallet', 0, 2, 7),
    (1013, '2026-11-06 10:00:00', 'Pending', '8 Tran Hung Dao, Da Nang', 'Bank Transfer', 0, 3, 8),
    (1014, '2026-11-08 10:00:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 4, 8);

INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES
    (1001, 8, 1, 5690000),
    (1002, 8, 1, 5690000),
    (1003, 8, 1, 5690000),
    (1004, 8, 1, 5690000),
    (1005, 8, 1, 5690000),
    (1006, 8, 1, 5690000),
    (1007, 8, 1, 5690000),
    (1008, 8, 1, 5690000),
    (1009, 8, 1, 5690000),
    (1010, 8, 1, 5690000),
    (1011, 1, 1, 29990000),
    (1012, 2, 1, 27490000),
    (1013, 5, 2, 3990000),
    (1014, 7, 1, 890000);

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES
    (1001, 1),
    (1002, 2),
    (1011, 4);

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
    (1008, 1008, 'Delivered', '2026-08-21 14:50:00', 'Delivered successfully', 14),
    (1009, 1009, 'Delivered', '2026-09-07 14:00:00', 'Delivered to the customer', 13),
    (1010, 1010, 'Delivered', '2026-10-29 14:00:00', 'Delivered to the customer', 14),
    (1011, 1011, 'Delivered', '2026-11-04 14:00:00', 'Delivered to the customer', 13),
    (1012, 1012, 'Delivered', '2026-11-06 14:00:00', 'Delivered to the customer', 14),
    (1013, 1013, 'Delivered', '2026-11-08 14:00:00', 'Delivered to the customer', 13),
    (1014, 1014, 'Delivered', '2026-11-10 14:00:00', 'Delivered to the customer', 14);

UPDATE ORDERS SET Order_Status = 'Processing' WHERE Order_ID BETWEEN 1001 AND 1014;
UPDATE ORDERS SET Order_Status = 'In Transit' WHERE Order_ID BETWEEN 1001 AND 1014;
UPDATE ORDERS SET Order_Status = 'Delivered Successfully' WHERE Order_ID BETWEEN 1001 AND 1014;

INSERT INTO REVIEW (
    Buyer_ID, Product_ID, Review_ID, Rating_Stars, Comment_Text, Review_Date
) VALUES
    (1, 8, 1001, 5, 'Excellent product quality and fast delivery.', '2026-01-15 10:00:00'),
    (2, 1, 1002, 4, 'Good value and accurate description.', '2026-11-05 12:00:00'),
    (3, 5, 1003, 5, 'Works perfectly for my daily use.', '2026-11-09 09:30:00'),
    (4, 7, 1004, 4, 'The product matches the listing.', '2026-11-11 15:20:00');
