-- =====================================================================
-- 02f_trigger_review.sql | Owner: Hieu (Le Mai Minh Hieu) | Plan: M17 + A1 c.4
-- Triggers on REVIEW:
--   1. trg_review_bi / trg_review_bu : Verified review rule (A1 Constraint 4)
--      A buyer may only review a product if they have at least one
--      'Delivered Successfully' order containing that product.
--   2. trg_review_ai / trg_review_au / trg_review_ad : Maintain PRODUCT.Avg_Rating
--      Recomputes PRODUCT.Avg_Rating = COALESCE(ROUND(AVG(Rating_Stars), 2), 0.00)
--      after every INSERT, UPDATE, or DELETE on REVIEW.
--
-- DML EVENT / VIOLATION / BEHAVIOUR SUMMARY:
--   * BEFORE INSERT ON REVIEW : No matching Delivered Successfully order
--                               -> SIGNAL '45000' (reject unverified review)
--   * BEFORE UPDATE ON REVIEW : Buyer_ID or Product_ID changed to an
--                               unverified pair -> SIGNAL '45000'
--   * AFTER INSERT ON REVIEW  : Recompute PRODUCT.Avg_Rating for NEW.Product_ID
--   * AFTER UPDATE ON REVIEW  : Recompute PRODUCT.Avg_Rating for NEW.Product_ID
--                               (and OLD.Product_ID if Product_ID changed)
--   * AFTER DELETE ON REVIEW  : Recompute PRODUCT.Avg_Rating for OLD.Product_ID
--                               (resets to 0.00 when no reviews remain)
--
-- RECOMMENDED DEMO TEST CASES (for M15 / 04_demo_test_cases.sql):
--   1. Valid INSERT: Buyer with a 'Delivered Successfully' order for Product P
--      inserts a 5-star review -> succeeds, PRODUCT.Avg_Rating updates to 5.00.
--   2. Validation failure: Buyer without a 'Delivered Successfully' order
--      (e.g. Pending/Cancelled/never bought) tries to insert -> SIGNAL '45000'.
--   3. UPDATE + DELETE edge case: Update rating 5 -> 3 (Avg_Rating recalculates),
--      then delete last review for that product (Avg_Rating resets to 0.00).
-- =====================================================================

DROP TRIGGER IF EXISTS trg_review_bi;
DROP TRIGGER IF EXISTS trg_review_bu;
DROP TRIGGER IF EXISTS trg_review_ai;
DROP TRIGGER IF EXISTS trg_review_au;
DROP TRIGGER IF EXISTS trg_review_ad;

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. Verified Review Condition (A1 Constraint 4)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_review_bi
BEFORE INSERT ON REVIEW
FOR EACH ROW
BEGIN
  DECLARE v_ErrMsg VARCHAR(128);

  IF NOT EXISTS (
    SELECT 1
    FROM ORDERS o
    JOIN ORDER_ITEM oi ON oi.Order_ID = o.Order_ID
    WHERE o.Buyer_ID = NEW.Buyer_ID
      AND oi.Product_ID = NEW.Product_ID
      AND o.Order_Status = 'Delivered Successfully'
  ) THEN
    SET v_ErrMsg = LEFT(CONCAT(
      'Verified review required: Buyer_ID ', NEW.Buyer_ID,
      ' has no Delivered Successfully order for Product_ID ', NEW.Product_ID, '.'
    ), 128);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
  END IF;
END$$

CREATE TRIGGER trg_review_bu
BEFORE UPDATE ON REVIEW
FOR EACH ROW
BEGIN
  DECLARE v_ErrMsg VARCHAR(128);

  IF NEW.Buyer_ID <> OLD.Buyer_ID OR NEW.Product_ID <> OLD.Product_ID THEN
    IF NOT EXISTS (
      SELECT 1
      FROM ORDERS o
      JOIN ORDER_ITEM oi ON oi.Order_ID = o.Order_ID
      WHERE o.Buyer_ID = NEW.Buyer_ID
        AND oi.Product_ID = NEW.Product_ID
        AND o.Order_Status = 'Delivered Successfully'
    ) THEN
      SET v_ErrMsg = LEFT(CONCAT(
        'Verified review required: Buyer_ID ', NEW.Buyer_ID,
        ' has no Delivered Successfully order for Product_ID ', NEW.Product_ID, '.'
      ), 128);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_ErrMsg;
    END IF;
  END IF;
END$$

-- ---------------------------------------------------------------------
-- 2. Derived Attribute Maintenance: PRODUCT.Avg_Rating (M17)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_review_ai
AFTER INSERT ON REVIEW
FOR EACH ROW
BEGIN
  UPDATE PRODUCT
  SET Avg_Rating = COALESCE(
    (SELECT ROUND(AVG(Rating_Stars), 2)
     FROM REVIEW
     WHERE Product_ID = NEW.Product_ID),
    0.00
  )
  WHERE Product_ID = NEW.Product_ID;
END$$

CREATE TRIGGER trg_review_au
AFTER UPDATE ON REVIEW
FOR EACH ROW
BEGIN
  IF NEW.Rating_Stars <> OLD.Rating_Stars OR NEW.Product_ID <> OLD.Product_ID THEN
    UPDATE PRODUCT
    SET Avg_Rating = COALESCE(
      (SELECT ROUND(AVG(Rating_Stars), 2)
       FROM REVIEW
       WHERE Product_ID = NEW.Product_ID),
      0.00
    )
    WHERE Product_ID = NEW.Product_ID;

    IF OLD.Product_ID <> NEW.Product_ID THEN
      UPDATE PRODUCT
      SET Avg_Rating = COALESCE(
        (SELECT ROUND(AVG(Rating_Stars), 2)
         FROM REVIEW
         WHERE Product_ID = OLD.Product_ID),
        0.00
      )
      WHERE Product_ID = OLD.Product_ID;
    END IF;
  END IF;
END$$

CREATE TRIGGER trg_review_ad
AFTER DELETE ON REVIEW
FOR EACH ROW
BEGIN
  UPDATE PRODUCT
  SET Avg_Rating = COALESCE(
    (SELECT ROUND(AVG(Rating_Stars), 2)
     FROM REVIEW
     WHERE Product_ID = OLD.Product_ID),
    0.00
  )
  WHERE Product_ID = OLD.Product_ID;
END$$

DELIMITER ;
