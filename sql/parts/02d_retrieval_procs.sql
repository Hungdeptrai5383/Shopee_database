-- =====================================================================
-- 02d_retrieval_procs.sql | Owner: Hung-D + Huy | Plan: M8 + M11 (2.3)
-- sp_SearchProducts (Hung-D), sp_GetTopSellingShops (Huy)
-- =====================================================================

USE shopee_vn;
SET NAMES utf8mb4;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_SearchProducts$$

CREATE PROCEDURE sp_SearchProducts(
    IN p_Keyword VARCHAR(200),
    IN p_CategoryID INT,
    IN p_MinPrice DECIMAL(15,0),
    IN p_MaxPrice DECIMAL(15,0),
    IN p_InStockOnly TINYINT(1),
    IN p_SortBy VARCHAR(20),
    IN p_Page INT,
    IN p_PageSize INT
)
BEGIN
    DECLARE v_Offset INT;

    -- 1. Input Validation
    IF p_MinPrice IS NOT NULL AND p_MinPrice < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Minimum price cannot be negative.';
    END IF;

    IF p_MaxPrice IS NOT NULL AND p_MaxPrice < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Maximum price cannot be negative.';
    END IF;

    IF p_MinPrice IS NOT NULL
       AND p_MaxPrice IS NOT NULL
       AND p_MinPrice > p_MaxPrice THEN

        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Minimum price cannot exceed maximum price.';

    END IF;

    IF p_Page IS NULL
       OR p_Page < 1
       OR p_PageSize IS NULL
       OR p_PageSize < 1 THEN

        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Page and PageSize must be at least 1.';

    END IF;

    SET v_Offset = (p_Page - 1) * p_PageSize;


    -- 2. Query Execution with Recursive Subcategory CTE
    WITH RECURSIVE CategoryTree AS (
        SELECT Category_ID, 0 AS Depth
        FROM CATEGORY
        WHERE Category_ID = p_CategoryID

        UNION ALL

        SELECT c.Category_ID, ct.Depth + 1
        FROM CATEGORY c
        JOIN CategoryTree ct
            ON c.Parent_Category_ID = ct.Category_ID
        WHERE ct.Depth < 10
    )

    SELECT
        p.Product_ID,
        p.Product_Name,
        p.Unit_Price,
        p.Stock_Quantity,
        p.Avg_Rating,
        p.Description,
        p.Category_ID,
        c.Category_Name,
        p.Seller_ID,
        s.Shop_Name,
        CONCAT(u.First_Name, ' ', u.Last_Name) AS Seller_Name,
        u.Account_Status AS Seller_Status,

        (
            SELECT Image_URL
            FROM PRODUCT_IMAGE pi
            WHERE pi.Product_ID = p.Product_ID
            LIMIT 1
        ) AS Primary_Image_URL,

        COUNT(*) OVER() AS Total_Count

    FROM PRODUCT p

    JOIN CATEGORY c
        ON p.Category_ID = c.Category_ID

    JOIN SELLER s
        ON p.Seller_ID = s.User_ID

    JOIN USER u
        ON s.User_ID = u.User_ID

    WHERE
        (
            p_Keyword IS NULL
            OR p_Keyword = ''
            OR p.Product_Name LIKE CONCAT('%', p_Keyword, '%')
            OR p.Description LIKE CONCAT('%', p_Keyword, '%')
            OR s.Shop_Name LIKE CONCAT('%', p_Keyword, '%')
        )

        AND (
            p_CategoryID IS NULL
            OR p.Category_ID IN (
                SELECT Category_ID
                FROM CategoryTree
            )
        )

        AND (
            p_MinPrice IS NULL
            OR p.Unit_Price >= p_MinPrice
        )

        AND (
            p_MaxPrice IS NULL
            OR p.Unit_Price <= p_MaxPrice
        )

        AND (
            p_InStockOnly IS NULL
            OR p_InStockOnly = 0
            OR p.Stock_Quantity > 0
        )

    ORDER BY
        CASE
            WHEN p_SortBy = 'price_asc'
            THEN p.Unit_Price
        END ASC,

        CASE
            WHEN p_SortBy = 'price_desc'
            THEN p.Unit_Price
        END DESC,

        CASE
            WHEN p_SortBy = 'name_asc'
            THEN p.Product_Name
        END ASC,

        CASE
            WHEN p_SortBy = 'rating_desc'
            THEN p.Avg_Rating
        END DESC,

        CASE
            WHEN p_SortBy IS NULL
                 OR p_SortBy = 'newest'
            THEN p.Product_ID
        END DESC,

        p.Product_ID ASC

    LIMIT p_PageSize OFFSET v_Offset;

END$$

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
    JOIN USER u ON u.User_ID = s.User_ID
    JOIN ORDERS o ON o.Seller_ID = s.User_ID
    JOIN HAS_ITEM hi ON hi.Order_ID = o.Order_ID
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
