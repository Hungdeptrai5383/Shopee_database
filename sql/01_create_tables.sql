-- =====================================================================
-- Assignment 2 | Shopee Vietnam Marketplace | Group 7 | HCMUT
-- 01_create_tables.sql   (M1, owner: Hung-P)   DBMS: MySQL 8.0.16+
--
-- * Re-runnable: drops everything first, then recreates 19 tables
--   in dependency order.
-- * Source of truth for names/domains: Assignment 1, section 3.1.
--   Deviations are listed in BUSINESS_RULES.md (section 1).
-- * Only single-table rules live here as CHECK/UNIQUE/FK. Cross-table
--   rules are triggers/procedures (see CONSTRAINT_MATRIX.md).
-- * MySQL CHECK limits respected: no subqueries, no non-deterministic
--   functions (NOW/CURDATE), no AUTO_INCREMENT columns, and no CHECK on
--   a column used in an FK with CASCADE / SET NULL. Every FK on a
--   checked column therefore uses RESTRICT.
-- =====================================================================

SET NAMES utf8mb4;

CREATE DATABASE IF NOT EXISTS shopee_vn
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE shopee_vn;

-- ---------------------------------------------------------------------
-- DROP header (reverse dependency order)
-- ---------------------------------------------------------------------
SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS INSPECT;
DROP TABLE IF EXISTS AUDIT;
DROP TABLE IF EXISTS REVIEW;
DROP TABLE IF EXISTS DELIVERY_TRACKING;
DROP TABLE IF EXISTS USE_VOUCHER;
DROP TABLE IF EXISTS ORDER_ITEM;
DROP TABLE IF EXISTS ORDERS;
DROP TABLE IF EXISTS CART_ITEM;
DROP TABLE IF EXISTS CART;
DROP TABLE IF EXISTS PROMOTION;
DROP TABLE IF EXISTS PRODUCT_IMAGE;
DROP TABLE IF EXISTS PRODUCT;
DROP TABLE IF EXISTS CATEGORY;
DROP TABLE IF EXISTS SELLER_PHONE;
DROP TABLE IF EXISTS ADMINISTRATOR;
DROP TABLE IF EXISTS SHIPPER;
DROP TABLE IF EXISTS SELLER;
DROP TABLE IF EXISTS BUYER;
DROP TABLE IF EXISTS USERS;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- 1. USERS  (superclass; Name and Address flattened; Age NOT stored)
-- ---------------------------------------------------------------------
CREATE TABLE USERS (
  User_ID        INT          NOT NULL AUTO_INCREMENT,
  Email          VARCHAR(255) NOT NULL,
  Password       VARCHAR(255) NOT NULL COMMENT 'password HASH, never plaintext',
  First_Name     VARCHAR(50)  NOT NULL,
  Last_Name      VARCHAR(50)  NOT NULL,
  Street         VARCHAR(150) NULL,
  Ward           VARCHAR(80)  NULL,
  District       VARCHAR(80)  NULL,
  City           VARCHAR(80)  NOT NULL,
  Date_Of_Birth  DATE         NOT NULL,
  Created_At     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Account_Status VARCHAR(10)  NOT NULL DEFAULT 'Active',
  PRIMARY KEY (User_ID),
  CONSTRAINT uq_users_email UNIQUE (Email),
  CONSTRAINT chk_users_status CHECK (Account_Status IN ('Active','Inactive','Banned')),
  CONSTRAINT chk_users_email  CHECK (Email REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$'),
  CONSTRAINT chk_users_pwd    CHECK (CHAR_LENGTH(Password) >= 32),
  CONSTRAINT chk_users_names  CHECK (CHAR_LENGTH(TRIM(First_Name)) > 0 AND CHAR_LENGTH(TRIM(Last_Name)) > 0),
  -- Semantic constraint 10: at least 15 years old at account creation
  CONSTRAINT chk_users_age15  CHECK (TIMESTAMPDIFF(YEAR, Date_Of_Birth, Created_At) >= 15)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 2-5. Role subclasses (total + overlapping: same User_ID may repeat)
-- ---------------------------------------------------------------------
CREATE TABLE BUYER (
  User_ID         INT         NOT NULL,
  Membership_Tier VARCHAR(10) NOT NULL DEFAULT 'Member',
  Reward_Points   INT         NOT NULL DEFAULT 0 COMMENT 'derived; maintained by trigger (M2)',
  PRIMARY KEY (User_ID),
  CONSTRAINT fk_buyer_user FOREIGN KEY (User_ID) REFERENCES USERS (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_buyer_tier   CHECK (Membership_Tier IN ('Member','Silver','Gold','Platinum')),
  CONSTRAINT chk_buyer_points CHECK (Reward_Points >= 0)
) ENGINE=InnoDB;

CREATE TABLE SELLER (
  User_ID          INT          NOT NULL,
  Shop_Name        VARCHAR(100) NOT NULL,
  Shop_Description VARCHAR(1000) NULL,
  Activation_Date  DATE         NOT NULL,
  PRIMARY KEY (User_ID),
  CONSTRAINT uq_seller_shop UNIQUE (Shop_Name),
  CONSTRAINT fk_seller_user FOREIGN KEY (User_ID) REFERENCES USERS (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_seller_shop CHECK (CHAR_LENGTH(TRIM(Shop_Name)) > 0)
) ENGINE=InnoDB;

CREATE TABLE SHIPPER (
  User_ID      INT         NOT NULL,
  Vehicle_Type VARCHAR(30) NOT NULL,
  Service_Area VARCHAR(100) NOT NULL,
  PRIMARY KEY (User_ID),
  CONSTRAINT fk_shipper_user FOREIGN KEY (User_ID) REFERENCES USERS (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE ADMINISTRATOR (
  User_ID        INT     NOT NULL,
  Security_Level TINYINT NOT NULL DEFAULT 1,
  PRIMARY KEY (User_ID),
  CONSTRAINT fk_admin_user FOREIGN KEY (User_ID) REFERENCES USERS (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_admin_level CHECK (Security_Level BETWEEN 1 AND 5)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 6. SELLER_PHONE (multivalued attribute)
-- ---------------------------------------------------------------------
CREATE TABLE SELLER_PHONE (
  Seller_ID    INT         NOT NULL,
  Phone_Number VARCHAR(15) NOT NULL,
  PRIMARY KEY (Seller_ID, Phone_Number),
  CONSTRAINT fk_phone_seller FOREIGN KEY (Seller_ID) REFERENCES SELLER (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_phone_format CHECK (Phone_Number REGEXP '^(0|\\+84)[0-9]{9}$')
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 7. CATEGORY (recursive 1:N, 3 levels in sample data)
--    Note: a "no self-parent" CHECK is impossible in MySQL because
--    Category_ID is AUTO_INCREMENT.
-- ---------------------------------------------------------------------
CREATE TABLE CATEGORY (
  Category_ID        INT          NOT NULL AUTO_INCREMENT,
  Category_Name      VARCHAR(100) NOT NULL,
  Description        VARCHAR(500) NULL,
  Parent_Category_ID INT          NULL,
  PRIMARY KEY (Category_ID),
  CONSTRAINT fk_category_parent FOREIGN KEY (Parent_Category_ID) REFERENCES CATEGORY (Category_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_category_name CHECK (CHAR_LENGTH(TRIM(Category_Name)) > 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 8. PRODUCT   (Avg_Rating derived, kept by REVIEW trigger)
-- ---------------------------------------------------------------------
CREATE TABLE PRODUCT (
  Product_ID     INT          NOT NULL AUTO_INCREMENT,
  Product_Name   VARCHAR(200) NOT NULL,
  Unit_Price     DECIMAL(15,0) NOT NULL,
  Stock_Quantity INT          NOT NULL DEFAULT 0 COMMENT 'AVAILABLE stock (decision D2)',
  Description    TEXT         NULL,
  Avg_Rating     DECIMAL(3,2) NOT NULL DEFAULT 0,
  Seller_ID      INT          NOT NULL,
  Category_ID    INT          NOT NULL,
  PRIMARY KEY (Product_ID),
  CONSTRAINT uq_product_seller_name UNIQUE (Seller_ID, Product_Name),
  CONSTRAINT fk_product_seller   FOREIGN KEY (Seller_ID)   REFERENCES SELLER (User_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_product_category FOREIGN KEY (Category_ID) REFERENCES CATEGORY (Category_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_product_name   CHECK (CHAR_LENGTH(TRIM(Product_Name)) > 0),
  CONSTRAINT chk_product_price  CHECK (Unit_Price > 0),                 -- semantic constraint 3
  CONSTRAINT chk_product_stock  CHECK (Stock_Quantity >= 0),
  CONSTRAINT chk_product_rating CHECK (Avg_Rating BETWEEN 0 AND 5)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 9. PRODUCT_IMAGE (multivalued attribute)
-- ---------------------------------------------------------------------
CREATE TABLE PRODUCT_IMAGE (
  Product_ID INT          NOT NULL,
  Image_URL  VARCHAR(500) NOT NULL,
  PRIMARY KEY (Product_ID, Image_URL),
  CONSTRAINT fk_image_product FOREIGN KEY (Product_ID) REFERENCES PRODUCT (Product_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 10. PROMOTION (platform-wide voucher campaigns)
-- ---------------------------------------------------------------------
CREATE TABLE PROMOTION (
  Promotion_ID        INT           NOT NULL AUTO_INCREMENT,
  Program_Name        VARCHAR(150)  NOT NULL,
  Discount_Percentage DECIMAL(5,2)  NOT NULL,
  Max_Discount_Value  DECIMAL(15,0) NOT NULL,
  Start_Date          DATE          NOT NULL,
  End_Date            DATE          NOT NULL,
  PRIMARY KEY (Promotion_ID),
  CONSTRAINT chk_promo_pct   CHECK (Discount_Percentage BETWEEN 0 AND 100),   -- constraint 3
  CONSTRAINT chk_promo_max   CHECK (Max_Discount_Value >= 0),
  CONSTRAINT chk_promo_dates CHECK (End_Date >= Start_Date)                    -- constraint 7
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 11. CART (1:1 with BUYER)  /  12. CART_ITEM (M:N Cart-Product)
-- ---------------------------------------------------------------------
CREATE TABLE CART (
  Cart_ID       INT      NOT NULL AUTO_INCREMENT,
  Buyer_ID      INT      NOT NULL,
  Creation_Date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Updated_At    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (Cart_ID),
  CONSTRAINT uq_cart_buyer UNIQUE (Buyer_ID),
  CONSTRAINT fk_cart_buyer FOREIGN KEY (Buyer_ID) REFERENCES BUYER (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_cart_dates CHECK (Updated_At >= Creation_Date)
) ENGINE=InnoDB;

CREATE TABLE CART_ITEM (
  Cart_ID    INT NOT NULL,
  Product_ID INT NOT NULL,
  Quantity   INT NOT NULL,
  PRIMARY KEY (Cart_ID, Product_ID),
  CONSTRAINT fk_cartitem_cart    FOREIGN KEY (Cart_ID)    REFERENCES CART (Cart_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_cartitem_product FOREIGN KEY (Product_ID) REFERENCES PRODUCT (Product_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT chk_cartitem_qty CHECK (Quantity > 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 13. ORDERS  (Total_Amount, Points_Earned derived -> trigger M2)
--     Order history is immutable: every FK is RESTRICT.
-- ---------------------------------------------------------------------
CREATE TABLE ORDERS (
  Order_ID         INT           NOT NULL AUTO_INCREMENT,
  Order_Date       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Order_Status     VARCHAR(25)   NOT NULL DEFAULT 'Pending',
  Delivery_Address VARCHAR(500)  NOT NULL,
  Payment_Method   VARCHAR(20)   NOT NULL,
  Buyer_ID         INT           NOT NULL,
  Seller_ID        INT           NOT NULL,
  Points_Redeemed  INT           NOT NULL DEFAULT 0,
  Total_Amount     DECIMAL(15,0) NOT NULL DEFAULT 0 COMMENT 'derived; trigger M2',
  Points_Earned    INT           NOT NULL DEFAULT 0 COMMENT 'derived; trigger M2',
  PRIMARY KEY (Order_ID),
  CONSTRAINT fk_orders_buyer  FOREIGN KEY (Buyer_ID)  REFERENCES BUYER (User_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_orders_seller FOREIGN KEY (Seller_ID) REFERENCES SELLER (User_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_orders_self   CHECK (Buyer_ID <> Seller_ID),                   -- constraint 1
  CONSTRAINT chk_orders_status CHECK (Order_Status IN
      ('Pending','Processing','In Transit','Delivered Successfully','Cancelled')),
  CONSTRAINT chk_orders_payment CHECK (Payment_Method IN
      ('COD','Bank Transfer','E-Wallet','Credit Card')),
  CONSTRAINT chk_orders_redeem CHECK (Points_Redeemed >= 0),
  CONSTRAINT chk_orders_total  CHECK (Total_Amount >= 0),
  CONSTRAINT chk_orders_earned CHECK (Points_Earned >= 0)
) ENGINE=InnoDB;
CREATE INDEX idx_orders_status_date ON ORDERS (Order_Status, Order_Date);

-- ---------------------------------------------------------------------
-- 14. ORDER_ITEM (M:N Orders-Product; Unit_Price = price at purchase)
-- ---------------------------------------------------------------------
CREATE TABLE ORDER_ITEM (
  Order_ID   INT           NOT NULL,
  Product_ID INT           NOT NULL,
  Quantity   INT           NOT NULL,
  Unit_Price DECIMAL(15,0) NOT NULL,
  PRIMARY KEY (Order_ID, Product_ID),
  CONSTRAINT fk_oitem_order   FOREIGN KEY (Order_ID)   REFERENCES ORDERS (Order_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_oitem_product FOREIGN KEY (Product_ID) REFERENCES PRODUCT (Product_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_oitem_qty   CHECK (Quantity > 0),
  CONSTRAINT chk_oitem_price CHECK (Unit_Price > 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 15. USE_VOUCHER (M:N Orders-Promotion)
--     PK (Order_ID, Promotion_ID) enforces semantic constraint 9
--     (a promotion code at most once per order).
-- ---------------------------------------------------------------------
CREATE TABLE USE_VOUCHER (
  Order_ID     INT NOT NULL,
  Promotion_ID INT NOT NULL,
  PRIMARY KEY (Order_ID, Promotion_ID),
  CONSTRAINT fk_voucher_order FOREIGN KEY (Order_ID)     REFERENCES ORDERS (Order_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_voucher_promo FOREIGN KEY (Promotion_ID) REFERENCES PROMOTION (Promotion_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 16. DELIVERY_TRACKING (weak entity of ORDERS, partial key Tracking_ID)
--     InnoDB needs the AUTO_INCREMENT column first in some index, hence
--     the extra KEY; Tracking_ID is therefore globally increasing.
-- ---------------------------------------------------------------------
CREATE TABLE DELIVERY_TRACKING (
  Order_ID         INT          NOT NULL,
  Tracking_ID      INT          NOT NULL AUTO_INCREMENT,
  Delivery_Status  VARCHAR(20)  NOT NULL,
  Status_Timestamp DATETIME     NOT NULL,
  Delivery_Notes   VARCHAR(500) NULL,
  Shipper_ID       INT          NOT NULL,
  PRIMARY KEY (Order_ID, Tracking_ID),
  KEY idx_tracking_id (Tracking_ID),
  CONSTRAINT fk_track_order   FOREIGN KEY (Order_ID)   REFERENCES ORDERS (Order_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_track_shipper FOREIGN KEY (Shipper_ID) REFERENCES SHIPPER (User_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_track_status CHECK (Delivery_Status IN
      ('Picked Up','In Transit','Out for Delivery','Delivered','Failed Attempt'))
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 17. REVIEW (weak entity of BUYER + PRODUCT, partial key Review_ID)
-- ---------------------------------------------------------------------
CREATE TABLE REVIEW (
  Buyer_ID     INT      NOT NULL,
  Product_ID   INT      NOT NULL,
  Review_ID    INT      NOT NULL AUTO_INCREMENT,
  Rating_Stars TINYINT  NOT NULL,
  Comment_Text TEXT     NULL,
  Review_Date  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (Buyer_ID, Product_ID, Review_ID),
  KEY idx_review_id (Review_ID),
  CONSTRAINT fk_review_buyer   FOREIGN KEY (Buyer_ID)   REFERENCES BUYER (User_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_review_product FOREIGN KEY (Product_ID) REFERENCES PRODUCT (Product_ID)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_review_stars CHECK (Rating_Stars BETWEEN 1 AND 5)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 18. AUDIT (Administrator audits User)  /  19. INSPECT (Admin inspects Product)
-- ---------------------------------------------------------------------
CREATE TABLE AUDIT (
  Admin_ID INT NOT NULL,
  User_ID  INT NOT NULL,
  PRIMARY KEY (Admin_ID, User_ID),
  CONSTRAINT fk_audit_admin FOREIGN KEY (Admin_ID) REFERENCES ADMINISTRATOR (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_audit_user  FOREIGN KEY (User_ID)  REFERENCES USERS (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE INSPECT (
  Admin_ID   INT NOT NULL,
  Product_ID INT NOT NULL,
  PRIMARY KEY (Admin_ID, Product_ID),
  CONSTRAINT fk_inspect_admin   FOREIGN KEY (Admin_ID)   REFERENCES ADMINISTRATOR (User_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_inspect_product FOREIGN KEY (Product_ID) REFERENCES PRODUCT (Product_ID)
    ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- =====================================================================
-- Convenience view: Age is derived (not stored), see decision D8
-- =====================================================================
CREATE OR REPLACE VIEW v_user_age AS
SELECT User_ID, CONCAT(First_Name, ' ', Last_Name) AS Full_Name,
       Date_Of_Birth, TIMESTAMPDIFF(YEAR, Date_Of_Birth, CURDATE()) AS Age
FROM USERS;
