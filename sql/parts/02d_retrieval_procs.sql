-- =====================================================================
-- 02d_retrieval_procs.sql | Owner: Hung-D + Huy | Plan: M8 + M11 (2.3)
-- sp_SearchProducts (Hung-D), sp_GetTopSellingShops (Huy)
-- Rules: end the file with "DELIMITER ;" if you used DELIMITER $$.
--        Errors: SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '...';
-- TODO: implement (this stub is comments only so the build runs clean).
-- =====================================================================


DELIMITER //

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
        SELECT Category_ID
        FROM CATEGORY
        WHERE Category_ID = p_CategoryID

        UNION ALL

        SELECT c.Category_ID
        FROM CATEGORY c
        JOIN CategoryTree ct
            ON c.Parent_Category_ID = ct.Category_ID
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
        END DESC

    LIMIT p_PageSize OFFSET v_Offset;

END//

DELIMITER ;
