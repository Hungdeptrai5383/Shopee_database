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
        (1, 8, 1001), (1, 9, 1002), (2, 1, 1003),
        (3, 5, 1004), (4, 7, 1005), (4, 12, 1006)
     );

    DELETE FROM DELIVERY_TRACKING
     WHERE Order_ID BETWEEN 1001 AND 1020;

    DELETE FROM USE_VOUCHER
     WHERE Order_ID BETWEEN 1001 AND 1020;

    -- A cancelled order has already restored its stock. Offset that restore
    -- before deleting its line so the inventory delete trigger is idempotent.
    UPDATE PRODUCT p
    JOIN HAS_ITEM hi ON hi.Product_ID = p.Product_ID
    JOIN ORDERS o ON o.Order_ID = hi.Order_ID
       SET p.Stock_Quantity = p.Stock_Quantity - hi.Quantity
     WHERE o.Order_Status = 'Cancelled'
       AND o.Order_ID BETWEEN 1001 AND 1020;

    DELETE FROM HAS_ITEM
     WHERE Order_ID BETWEEN 1001 AND 1020;

    DELETE FROM ORDERS
     WHERE Order_ID BETWEEN 1001 AND 1020;

    CALL sp_RecalcBuyerPoints(1);
    CALL sp_RecalcBuyerPoints(2);
    CALL sp_RecalcBuyerPoints(3);
    CALL sp_RecalcBuyerPoints(4);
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
    (1004, '2026-04-10 16:45:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 1, 9),
    (1005, '2026-05-22 10:20:00', 'Pending', '27 Doi Can, Hanoi', 'COD', 0, 1, 9),
    (1006, '2026-06-08 13:10:00', 'Pending', '27 Doi Can, Hanoi', 'Bank Transfer', 0, 1, 9),
    (1007, '2026-07-14 08:50:00', 'Pending', '27 Doi Can, Hanoi', 'E-Wallet', 0, 1, 9),
    (1008, '2026-08-19 15:30:00', 'Pending', '27 Doi Can, Hanoi', 'COD', 0, 1, 9),
    (1009, '2026-09-05 12:40:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 1, 9),
    (1010, '2026-10-27 17:20:00', 'Pending', '27 Doi Can, Hanoi', 'Bank Transfer', 0, 1, 9),
    (1011, '2026-11-02 10:00:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'COD', 0, 2, 7),
    (1012, '2026-11-04 10:00:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'E-Wallet', 0, 2, 7),
    (1013, '2026-11-06 10:00:00', 'Pending', '8 Tran Hung Dao, Da Nang', 'Bank Transfer', 0, 3, 8),
    (1014, '2026-11-08 10:00:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 4, 8),
    (1016, '2026-11-13 10:00:00', 'Pending', '45 Nguyen Trai, District 5, Ho Chi Minh City', 'COD', 0, 2, 7),
    (1017, '2026-11-14 10:00:00', 'Pending', '8 Tran Hung Dao, Da Nang', 'E-Wallet', 0, 3, 8),
    (1018, '2026-11-15 10:00:00', 'Pending', '27 Doi Can, Hanoi', 'COD', 0, 4, 10),
    (1019, '2026-11-16 10:00:00', 'Pending', '27 Doi Can, Hanoi', 'Bank Transfer', 0, 4, 10),
    (1020, '2024-02-01 10:00:00', 'Pending', '27 Doi Can, Hanoi', 'Credit Card', 0, 4, 10);

INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price) VALUES
    (1001, 8, 1, 5690000),
    (1002, 8, 1, 5690000),
    (1003, 8, 1, 5690000),
    (1003, 9, 1, 7490000),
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
    (1013, 7, 1, 890000),
    (1014, 7, 1, 890000),
    (1016, 3, 1, 16490000),
    (1017, 6, 1, 15900000),
    (1018, 13, 2, 420000),
    (1019, 12, 1, 1250000),
    (1020, 12, 1, 1250000);

INSERT INTO USE_VOUCHER (Order_ID, Promotion_ID) VALUES
    (1001, 1),
    (1002, 2),
    (1011, 4),
    (1012, 1),
    (1013, 3),
    (1019, 2),
    (1020, 5);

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
    (1014, 1014, 'Delivered', '2026-11-10 14:00:00', 'Delivered to the customer', 14),
    (1017, 1017, 'In Transit', '2026-11-15 14:00:00', 'In transit to the buyer', 13),
    (1019, 1019, 'Delivered', '2026-11-18 14:00:00', 'Delivered to the customer', 14),
    (1020, 1020, 'Delivered', '2024-02-03 14:00:00', 'Delivered to the customer', 13);

UPDATE ORDERS
   SET Order_Status = 'Processing'
 WHERE Order_ID BETWEEN 1001 AND 1014
    OR Order_ID IN (1016, 1017, 1019, 1020);

UPDATE ORDERS
   SET Order_Status = 'In Transit'
 WHERE Order_ID BETWEEN 1001 AND 1014
    OR Order_ID IN (1017, 1019, 1020);

UPDATE ORDERS
   SET Order_Status = 'Delivered Successfully'
 WHERE Order_ID BETWEEN 1001 AND 1014
    OR Order_ID IN (1019, 1020);

UPDATE ORDERS SET Order_Status = 'Cancelled' WHERE Order_ID = 1018;

-- This redemption is inserted after buyer 1 has earned points from ten deliveries.
INSERT INTO ORDERS (
    Order_ID, Order_Date, Order_Status, Delivery_Address,
    Payment_Method, Points_Redeemed, Buyer_ID, Seller_ID
) VALUES
    (1015, '2026-11-12 10:00:00', 'Pending', '12 Le Loi, District 1, Ho Chi Minh City', 'Bank Transfer', 100, 1, 7);

INSERT INTO HAS_ITEM (Order_ID, Product_ID, Quantity, Unit_Price)
VALUES (1015, 4, 1, 2490000);

INSERT INTO REVIEW (
    Buyer_ID, Product_ID, Review_ID, Rating_Stars, Comment_Text, Review_Date
) VALUES
    (1, 8, 1001, 5, 'Excellent product quality and fast delivery.', '2026-01-15 10:00:00'),
    (1, 9, 1002, 4, 'Clear sound and comfortable fit.', '2026-03-28 09:30:00'),
    (2, 1, 1003, 4, 'Good value and accurate description.', '2026-11-05 12:00:00'),
    (3, 5, 1004, 5, 'Works perfectly for my daily use.', '2026-11-09 09:30:00'),
    (4, 7, 1005, 4, 'The product matches the listing.', '2026-11-11 15:20:00'),
    (4, 12, 1006, 5, 'Practical design and good quality.', '2026-11-19 15:20:00');

UPDATE BUYER
   SET Membership_Tier = fn_CalculateBuyerTier(User_ID);
