-- =====================================================================
-- 02d_retrieval_procs.sql | Owner: Hung-D + Huy | Plan: M8 + M11 (2.3)
-- sp_SearchProducts (Hung-D), sp_GetTopSellingShops (Huy)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_GetTopSellingShops$$

CREATE PROCEDURE sp_GetTopSellingShops(
    IN p_FromDate   DATE,
    IN p_ToDate     DATE,
    IN p_MinRevenue DECIMAL(15,0),
    IN p_MinOrders  INT,
    IN p_TopN       INT
)
BEGIN
    DECLARE v_MinRevenue DECIMAL(15,0);
    DECLARE v_MinOrders  INT;
    DECLARE v_TopN       INT;

    IF p_FromDate IS NOT NULL
       AND p_ToDate IS NOT NULL
       AND p_FromDate > p_ToDate THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'FromDate cannot be later than ToDate.';
    END IF;

    IF (p_MinRevenue IS NOT NULL AND p_MinRevenue < 0)
       OR (p_MinOrders IS NOT NULL AND p_MinOrders < 0) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Minimum thresholds cannot be negative.';
    END IF;

    SET v_MinRevenue = IFNULL(p_MinRevenue, 0);
    SET v_MinOrders = IFNULL(p_MinOrders, 0);
    SET v_TopN = IF(p_TopN IS NULL OR p_TopN <= 0, 10, p_TopN);

    SELECT
        s.User_ID AS Seller_ID,
        s.Shop_Name,
        CONCAT(u.First_Name, ' ', u.Last_Name) AS Owner_Full_Name,
        COUNT(DISTINCT o.Order_ID) AS Delivered_Orders,
        SUM(hi.Quantity) AS Total_Units_Sold,
        SUM(hi.Quantity * hi.Unit_Price) AS Gross_Revenue
    FROM SELLER s
    JOIN USERS u ON u.User_ID = s.User_ID
    JOIN ORDERS o ON o.Seller_ID = s.User_ID
    JOIN ORDER_ITEM hi ON hi.Order_ID = o.Order_ID
    WHERE o.Order_Status = 'Delivered Successfully'
      AND (p_FromDate IS NULL OR DATE(o.Order_Date) >= p_FromDate)
      AND (p_ToDate IS NULL OR DATE(o.Order_Date) <= p_ToDate)
    GROUP BY s.User_ID, s.Shop_Name, u.First_Name, u.Last_Name
    HAVING COUNT(DISTINCT o.Order_ID) >= v_MinOrders
       AND SUM(hi.Quantity * hi.Unit_Price) >= v_MinRevenue
    ORDER BY Gross_Revenue DESC,
             Delivered_Orders DESC,
             s.Shop_Name ASC,
             s.User_ID ASC
    LIMIT v_TopN;
END$$

DELIMITER ;
