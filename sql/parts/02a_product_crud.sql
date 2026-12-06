-- =====================================================================
-- 02a_product_crud.sql | Owner: Hieu (Le Mai Minh Hieu) | Plan: M4 (2.1)
-- Procedures: sp_InsertProduct, sp_UpdateProduct, sp_DeleteProduct
--
-- VALIDATION SUMMARY (all raise SIGNAL SQLSTATE '45000', <= 128 chars):
--   sp_InsertProduct : Requester active & (owning seller or Admin);
--                      Seller exists & Active; Category exists;
--                      Product_Name 1..200 chars & unique per seller;
--                      Unit_Price > 0; Stock_Quantity >= 0;
--                      optional Image_URL <= 500 chars.
--   sp_UpdateProduct : Product exists; Requester active & (owner or Admin);
--                      Category exists; Product_Name 1..200 chars & unique
--                      per seller; Unit_Price > 0; Stock_Quantity >= 0.
--                      (Seller_ID is immutable; no reserved-stock check per D2.)
--   sp_DeleteProduct : Product exists; Requester active & (owner or Admin);
--                      Purpose: remove mistakenly created, duplicate-draft, or
--                      discontinued listings that have zero order/review history
--                      to keep the catalog clean without breaking auditability.
--                      Blocked if referenced by HAS_ITEM or REVIEW (advise
--                      setting Stock_Quantity = 0). Otherwise deletes
--                      CONTAINS, PRODUCT_IMAGE, INSPECT, PRODUCT atomically.
-- =====================================================================

DROP PROCEDURE IF EXISTS sp_InsertProduct;
DROP PROCEDURE IF EXISTS sp_UpdateProduct;
DROP PROCEDURE IF EXISTS sp_DeleteProduct;

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. sp_InsertProduct
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_InsertProduct(
  IN  p_RequesterID    INT,
  IN  p_SellerID       INT,
  IN  p_CategoryID     INT,
  IN  p_ProductName    TEXT,
  IN  p_UnitPrice      DECIMAL(15,0),
  IN  p_StockQuantity  INT,
  IN  p_Description    TEXT,
  IN  p_ImageURL       TEXT,
  OUT p_NewProductID   INT
)
BEGIN
  DECLARE v_NameLen         INT;
  DECLARE v_ImgLen          INT;
  DECLARE v_CleanName       VARCHAR(200);
  DECLARE v_CleanImageURL   VARCHAR(500);
  DECLARE v_CleanDesc       TEXT;
  DECLARE v_RequesterStatus VARCHAR(10);
  DECLARE v_IsAdmin         TINYINT(1) DEFAULT 0;
  DECLARE v_SellerStatus    VARCHAR(10);
  DECLARE v_ErrMsg          VARCHAR(128);

  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

  SET p_NewProductID = NULL;

  -- 1. Requester must exist and be Active
  IF p_RequesterID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Acting user (RequesterID) is required.';
  END IF;

  SELECT u.Account_Status, IF(a.User_ID IS NOT NULL, 1, 0)
    INTO v_RequesterStatus, v_IsAdmin
  FROM USER u
  LEFT JOIN ADMINISTRATOR a ON a.User_ID = u.User_ID
  WHERE u.User_ID = p_RequesterID;

  IF v_RequesterStatus IS NULL OR v_RequesterStatus <> 'Active' THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Only the active owning seller or an active administrator can create a product.';
  END IF;

  -- 2. Target seller must exist and be Active
  IF p_SellerID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Seller_ID does not exist or seller account is not Active (received NULL).';
  END IF;

  SELECT u.Account_Status
    INTO v_SellerStatus
  FROM SELLER s
  JOIN USER u ON u.User_ID = s.User_ID
  WHERE s.User_ID = p_SellerID;

  IF v_SellerStatus IS NULL OR v_SellerStatus <> 'Active' THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Seller_ID does not exist or seller account is not Active (received ', p_SellerID, ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  -- 3. Authorization: requester must be the owning seller or an administrator
  IF p_RequesterID <> p_SellerID AND v_IsAdmin = 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Only the active owning seller or an active administrator can create a product.';
  END IF;

  -- 4. Category must exist
  IF p_CategoryID IS NULL
     OR NOT EXISTS (SELECT 1 FROM CATEGORY WHERE Category_ID = p_CategoryID) THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Category_ID does not exist (received ', COALESCE(CAST(p_CategoryID AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  -- 5. Product_Name: 1..200 non-blank characters and unique per seller
  IF p_ProductName IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name cannot be empty.';
  END IF;

  SET v_NameLen = CHAR_LENGTH(TRIM(p_ProductName));
  IF v_NameLen = 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name cannot be empty.';
  END IF;
  IF v_NameLen > 200 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Product_Name must not exceed 200 characters (received ', v_NameLen, ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  SET v_CleanName = TRIM(p_ProductName);

  IF EXISTS (
    SELECT 1 FROM PRODUCT
    WHERE Seller_ID = p_SellerID AND Product_Name = v_CleanName
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name already exists for this seller (duplicate listing).';
  END IF;

  -- 6. Unit_Price > 0, Stock_Quantity >= 0, optional Image_URL <= 500 chars
  IF p_UnitPrice IS NULL OR p_UnitPrice <= 0 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Unit_Price must be greater than 0 VND (received ', COALESCE(CAST(p_UnitPrice AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  IF p_StockQuantity IS NULL OR p_StockQuantity < 0 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Stock_Quantity cannot be negative (received ', COALESCE(CAST(p_StockQuantity AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  IF p_ImageURL IS NOT NULL THEN
    SET v_ImgLen = CHAR_LENGTH(TRIM(p_ImageURL));
    IF v_ImgLen > 500 THEN
      SET v_ErrMsg = LEFT(CONCAT(
        'Image_URL must not exceed 500 characters (received ', v_ImgLen, ').'
      ), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
    END IF;
  END IF;

  SET v_CleanDesc     = NULLIF(TRIM(COALESCE(p_Description, '')), '');
  SET v_CleanImageURL = NULLIF(TRIM(COALESCE(p_ImageURL, '')), '');

  -- 7. Atomic multi-table insert: PRODUCT (+ optional PRODUCT_IMAGE)
  BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
      ROLLBACK;
      RESIGNAL;
    END;

    START TRANSACTION;
      INSERT INTO PRODUCT (
        Product_Name, Unit_Price, Stock_Quantity, Description,
        Seller_ID, Category_ID
      ) VALUES (
        v_CleanName, p_UnitPrice, p_StockQuantity, v_CleanDesc,
        p_SellerID, p_CategoryID
      );

      SET p_NewProductID = LAST_INSERT_ID();

      IF v_CleanImageURL IS NOT NULL THEN
        INSERT INTO PRODUCT_IMAGE (Product_ID, Image_URL)
        VALUES (p_NewProductID, v_CleanImageURL);
      END IF;
    COMMIT;
  END;

  SELECT p_NewProductID AS Product_ID;
END$$

-- ---------------------------------------------------------------------
-- 2. sp_UpdateProduct  (Seller_ID is immutable and intentionally omitted)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_UpdateProduct(
  IN p_RequesterID   INT,
  IN p_ProductID     INT,
  IN p_CategoryID    INT,
  IN p_ProductName   TEXT,
  IN p_UnitPrice     DECIMAL(15,0),
  IN p_StockQuantity INT,
  IN p_Description   TEXT
)
BEGIN
  DECLARE v_OwnerSellerID   INT;
  DECLARE v_RequesterStatus VARCHAR(10);
  DECLARE v_IsAdmin         TINYINT(1) DEFAULT 0;
  DECLARE v_NameLen         INT;
  DECLARE v_CleanName       VARCHAR(200);
  DECLARE v_CleanDesc       TEXT;
  DECLARE v_ErrMsg          VARCHAR(128);

  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

  -- 1. Target product must exist
  IF p_ProductID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_ID does not exist (received NULL).';
  END IF;

  SELECT Seller_ID INTO v_OwnerSellerID
  FROM PRODUCT
  WHERE Product_ID = p_ProductID;

  IF v_OwnerSellerID IS NULL THEN
    SET v_ErrMsg = LEFT(CONCAT('Product_ID does not exist (received ', p_ProductID, ').'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  -- 2. Authorization: active owning seller or active administrator
  IF p_RequesterID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Acting user (RequesterID) is required.';
  END IF;

  SELECT u.Account_Status, IF(a.User_ID IS NOT NULL, 1, 0)
    INTO v_RequesterStatus, v_IsAdmin
  FROM USER u
  LEFT JOIN ADMINISTRATOR a ON a.User_ID = u.User_ID
  WHERE u.User_ID = p_RequesterID;

  IF v_RequesterStatus IS NULL
     OR v_RequesterStatus <> 'Active'
     OR (p_RequesterID <> v_OwnerSellerID AND v_IsAdmin = 0) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Only the active owning seller or an active administrator can update this product.';
  END IF;

  -- 3. Category must exist
  IF p_CategoryID IS NULL
     OR NOT EXISTS (SELECT 1 FROM CATEGORY WHERE Category_ID = p_CategoryID) THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Category_ID does not exist (received ', COALESCE(CAST(p_CategoryID AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  -- 4. Product_Name: 1..200 non-blank characters and unique per seller (excluding current row)
  IF p_ProductName IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name cannot be empty.';
  END IF;

  SET v_NameLen = CHAR_LENGTH(TRIM(p_ProductName));
  IF v_NameLen = 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name cannot be empty.';
  END IF;
  IF v_NameLen > 200 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Product_Name must not exceed 200 characters (received ', v_NameLen, ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  SET v_CleanName = TRIM(p_ProductName);

  IF EXISTS (
    SELECT 1 FROM PRODUCT
    WHERE Seller_ID = v_OwnerSellerID
      AND Product_Name = v_CleanName
      AND Product_ID <> p_ProductID
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_Name already exists for this seller (duplicate listing).';
  END IF;

  -- 5. Unit_Price > 0 and Stock_Quantity >= 0
  IF p_UnitPrice IS NULL OR p_UnitPrice <= 0 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Unit_Price must be greater than 0 VND (received ', COALESCE(CAST(p_UnitPrice AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  IF p_StockQuantity IS NULL OR p_StockQuantity < 0 THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Stock_Quantity cannot be negative (received ', COALESCE(CAST(p_StockQuantity AS CHAR), 'NULL'), ').'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  SET v_CleanDesc = NULLIF(TRIM(COALESCE(p_Description, '')), '');

  UPDATE PRODUCT
  SET Category_ID    = p_CategoryID,
      Product_Name   = v_CleanName,
      Unit_Price     = p_UnitPrice,
      Stock_Quantity = p_StockQuantity,
      Description    = v_CleanDesc
  WHERE Product_ID = p_ProductID;

  SELECT p_ProductID AS Product_ID;
END$$

-- ---------------------------------------------------------------------
-- 3. sp_DeleteProduct  (Decision D10)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_DeleteProduct(
  IN p_RequesterID INT,
  IN p_ProductID   INT
)
BEGIN
  DECLARE v_OwnerSellerID   INT;
  DECLARE v_ProductName     VARCHAR(200);
  DECLARE v_RequesterStatus VARCHAR(10);
  DECLARE v_IsAdmin         TINYINT(1) DEFAULT 0;
  DECLARE v_ErrMsg          VARCHAR(128);

  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

  -- 1. Target product must exist
  IF p_ProductID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Product_ID does not exist (received NULL).';
  END IF;

  SELECT Seller_ID, Product_Name
    INTO v_OwnerSellerID, v_ProductName
  FROM PRODUCT
  WHERE Product_ID = p_ProductID;

  IF v_OwnerSellerID IS NULL THEN
    SET v_ErrMsg = LEFT(CONCAT('Product_ID does not exist (received ', p_ProductID, ').'), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;

  -- 2. Authorization: active owning seller or active administrator
  IF p_RequesterID IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Acting user (RequesterID) is required.';
  END IF;

  SELECT u.Account_Status, IF(a.User_ID IS NOT NULL, 1, 0)
    INTO v_RequesterStatus, v_IsAdmin
  FROM USER u
  LEFT JOIN ADMINISTRATOR a ON a.User_ID = u.User_ID
  WHERE u.User_ID = p_RequesterID;

  IF v_RequesterStatus IS NULL
     OR v_RequesterStatus <> 'Active'
     OR (p_RequesterID <> v_OwnerSellerID AND v_IsAdmin = 0) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Unauthorized: Only the active owning seller or an active administrator can delete this product.';
  END IF;

  -- 3. Block deletion if referenced by HAS_ITEM or REVIEW
  IF EXISTS (SELECT 1 FROM HAS_ITEM WHERE Product_ID = p_ProductID) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Cannot delete product referenced by existing orders. Set Stock_Quantity to 0 to discontinue it instead.';
  END IF;

  IF EXISTS (SELECT 1 FROM REVIEW WHERE Product_ID = p_ProductID) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Cannot delete product referenced by customer reviews. Set Stock_Quantity to 0 to discontinue it instead.';
  END IF;

  -- 4. Atomic multi-table cleanup per D10 (explicit even with ON DELETE CASCADE)
  BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
      ROLLBACK;
      RESIGNAL;
    END;

    START TRANSACTION;
      DELETE FROM CONTAINS      WHERE Product_ID = p_ProductID;
      DELETE FROM PRODUCT_IMAGE WHERE Product_ID = p_ProductID;
      DELETE FROM INSPECT       WHERE Product_ID = p_ProductID;
      DELETE FROM PRODUCT       WHERE Product_ID = p_ProductID;

      IF v_IsAdmin = 1 THEN
        INSERT IGNORE INTO AUDIT_LOG (User_ID, Audit_Date, Action, Reason, Admin_ID)
        VALUES (
          v_OwnerSellerID,
          CURRENT_TIMESTAMP,
          'Delete Product',
          LEFT(CONCAT('Deleted Product #', p_ProductID, ' (', v_ProductName, ')'), 500),
          p_RequesterID
        );
      END IF;
    COMMIT;
  END;

  SELECT p_ProductID AS Deleted_Product_ID;
END$$

DELIMITER ;
