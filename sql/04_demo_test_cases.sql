-- =====================================================================
-- 04_demo_test_cases.sql | Owner: Huy | Plan: M15
-- Hand-written (not built). For EVERY procedure, trigger and function:
-- one valid case, one validation failure, one edge case, each with a
-- comment stating the expected result. Must run top to bottom live.
-- =====================================================================
USE shopee_vn;
SET NAMES utf8mb4;
-- TODO

-- Test 1: Valid Product Search with Pagination and Category Filter
CALL sp_SearchProducts(
    'Phone', NULL, 1000000, 30000000, 1, 'price_asc', 1, 10
);


-- Test 2: Search Input Validation Error Case (MinPrice > MaxPrice)
-- EXPECTED RESULT:
-- Fails with SIGNAL 'Minimum price cannot exceed maximum price.'
CALL sp_SearchProducts(
    NULL, NULL, 5000000, 1000000, 0, 'newest', 1, 10
);


-- Test 3: Trigger 2.2.1 - Insufficient Stock Rejection
-- EXPECTED RESULT:
-- Fails with SIGNAL 'Requested quantity exceeds available stock quantity.'
INSERT INTO ORDER_ITEM (
    Order_ID, Product_ID, Quantity, Unit_Price
)
VALUES (
    1, 1, 999999, 15000000
);
