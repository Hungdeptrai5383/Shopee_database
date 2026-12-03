# CONTRACT.md — Programmable Objects & UI Interface Contracts (M0)

All stored procedures and functions in `02_programmability.sql` target **MySQL 8.0.16+** (`shopee_vn` database) and raise validation/business errors using:
```sql
SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '<Specific descriptive error message>';
```
The Flask application helper catches `mysql.connector.Error` and displays `err.msg` verbatim to the user.

---

## 1. Section 2.1 — CRUD Stored Procedures on `PRODUCT` (Owner: Hiếu)

### 1.1 `sp_InsertProduct`
* **Signature:**
  ```sql
  CALL sp_InsertProduct(
    IN  p_RequesterID    INT,
    IN  p_SellerID       INT,
    IN  p_CategoryID     INT,
    IN  p_ProductName    VARCHAR(200),
    IN  p_UnitPrice      DECIMAL(15,0),
    IN  p_StockQuantity  INT,
    IN  p_Description    TEXT,
    IN  p_ImageURL       VARCHAR(500), -- Optional (NULL or empty skips PRODUCT_IMAGE insert)
    OUT p_NewProductID   INT
  );
  ```
* **Validation & Error Messages (`SIGNAL SQLSTATE '45000'`):**
  1. `p_RequesterID` must exist in `USER` with `Account_Status = 'Active'`, and either `p_RequesterID = p_SellerID` or `p_RequesterID` exists in `ADMINISTRATOR`.
     * *Error:* `'Unauthorized: Only the owning seller or an active administrator can create a product.'`
  2. `p_SellerID` must exist in `SELLER` and its corresponding `USER.Account_Status` must be `'Active'`.
     * *Error:* `'Seller does not exist or seller account is not Active.'`
  3. `p_CategoryID` must exist in `CATEGORY`.
     * *Error:* `'Selected category does not exist.'`
  4. `p_ProductName` must be non-null, `CHAR_LENGTH(TRIM(p_ProductName)) BETWEEN 1 AND 200`, and not duplicate an existing `Product_Name` under the same `Seller_ID`.
     * *Error:* `'Product name cannot be empty.'` / `'This seller already has a product with the same name.'`
  5. `p_UnitPrice > 0`.
     * *Error:* `'Unit price must be greater than 0 VND.'`
  6. `p_StockQuantity >= 0`.
     * *Error:* `'Stock quantity cannot be negative.'`
* **Behavior:** Inserts into `PRODUCT`, optionally inserts `(p_NewProductID, p_ImageURL)` into `PRODUCT_IMAGE` inside a single `TRANSACTION`, sets `p_NewProductID = LAST_INSERT_ID()`, and also returns a single-row result set `SELECT p_NewProductID AS Product_ID;`.

### 1.2 `sp_UpdateProduct`
* **Signature:**
  ```sql
  CALL sp_UpdateProduct(
    IN p_RequesterID   INT,
    IN p_ProductID     INT,
    IN p_CategoryID    INT,
    IN p_ProductName   VARCHAR(200),
    IN p_UnitPrice     DECIMAL(15,0),
    IN p_StockQuantity INT,
    IN p_Description   TEXT
  );
  ```
  *(Note: `Seller_ID` is intentionally omitted—it cannot be changed after creation.)*
* **Validation & Error Messages (`SIGNAL SQLSTATE '45000'`):**
  1. `p_ProductID` must exist in `PRODUCT`.
     * *Error:* `'Product ID does not exist.'`
  2. Authorization: `p_RequesterID` must equal the product's `Seller_ID` OR exist in `ADMINISTRATOR` (and `USER.Account_Status = 'Active'`).
     * *Error:* `'Unauthorized: Only the owning seller or an administrator can update this product.'`
  3. `p_CategoryID` exists in `CATEGORY`.
     * *Error:* `'Selected category does not exist.'`
  4. `CHAR_LENGTH(TRIM(p_ProductName)) BETWEEN 1 AND 200` and no other product of the same `Seller_ID` (`Product_ID <> p_ProductID`) has `p_ProductName`.
     * *Error:* `'Product name cannot be empty.'` / `'This seller already has a product with the same name.'`
  5. `p_UnitPrice > 0` and `p_StockQuantity >= 0`.
     * *Error:* `'Unit price must be greater than 0 VND.'` / `'Stock quantity cannot be negative.'`

### 1.3 `sp_DeleteProduct`
* **Signature:**
  ```sql
  CALL sp_DeleteProduct(
    IN p_RequesterID INT,
    IN p_ProductID   INT
  );
  ```
* **Validation & Error Messages (`SIGNAL SQLSTATE '45000'`):**
  1. `p_ProductID` exists in `PRODUCT`.
     * *Error:* `'Product ID does not exist.'`
  2. Authorization: `p_RequesterID` owns the product (`Seller_ID`) or exists in `ADMINISTRATOR`.
     * *Error:* `'Unauthorized: Only the owning seller or an administrator can delete this product.'`
  3. Referential History Check: Block deletion if `EXISTS (SELECT 1 FROM HAS_ITEM WHERE Product_ID = p_ProductID)` OR `EXISTS (SELECT 1 FROM REVIEW WHERE Product_ID = p_ProductID)`.
     * *Error:* `'Cannot delete product because it is referenced by existing orders or customer reviews. Set Stock_Quantity to 0 to discontinue it instead.'`
* **Behavior:** Inside a `TRANSACTION`, deletes from `CONTAINS`, `PRODUCT_IMAGE`, and `INSPECT` for `p_ProductID`, then deletes from `PRODUCT`.

---

## 2. Section 2.2 — Triggers (Owners: Hùng Đ, Hùng P, Hiếu)

### 2.1 Trigger 2.2.1 — Inventory & Seller Ownership Constraint (Owner: Hùng Đ)
* **Trigger Names:**
  * `trg_hasitem_before_insert` (`BEFORE INSERT ON HAS_ITEM`)
  * `trg_hasitem_after_insert` (`AFTER INSERT ON HAS_ITEM`)
  * `trg_hasitem_before_update` (`BEFORE UPDATE ON HAS_ITEM`)
  * `trg_hasitem_after_update` (`AFTER UPDATE ON HAS_ITEM`)
  * `trg_hasitem_after_delete` (`AFTER DELETE ON HAS_ITEM`)
  * `trg_orders_after_update_stock` (`AFTER UPDATE ON ORDERS`)
* **Rules Enforced:**
  * Verify `PRODUCT.Seller_ID = ORDERS.Seller_ID` (`SIGNAL '45000'` if mismatched).
  * Verify requested quantity (or positive delta) $\le$ `PRODUCT.Stock_Quantity` (`SIGNAL '45000'` if insufficient).
  * Deduct stock on insert/increase; restore stock on delete/decrease or when `ORDERS.Order_Status` changes to `'Cancelled'`.

### 2.2 Trigger 2.2.2 — Derived Attributes Chain (Owner: Hùng P)
* **Trigger Names:**
  * `trg_hasitem_derived_ai` / `trg_hasitem_derived_au` / `trg_hasitem_derived_ad` (on `HAS_ITEM`)
  * `trg_voucher_derived_ai` / `trg_voucher_derived_ad` (on `USE_VOUCHER`)
  * `trg_orders_derived_bu` (`BEFORE UPDATE ON ORDERS`) & `trg_orders_derived_au` (`AFTER UPDATE ON ORDERS`)
* **Rules Enforced:**
  * Recomputes `ORDERS.Total_Amount`, then `ORDERS.Points_Earned`, then adjusts `BUYER.Reward_Points` when `Order_Status` enters `'Delivered Successfully'` or when `Points_Redeemed` changes/cancels.

### 2.3 Trigger M17 — Product Average Rating (Owner: Hiếu)
* **Trigger Names:** `trg_review_ai`, `trg_review_au`, `trg_review_ad` (on `REVIEW`)
* **Behavior:** Recomputes `PRODUCT.Avg_Rating = COALESCE(AVG(Rating_Stars), 0)` for the affected `Product_ID`.

---

## 3. Section 2.3 — Retrieval Stored Procedures (Owners: Hùng Đ, Huy)

### 3.1 `sp_SearchProducts` (Owner: Hùng Đ)
* **Signature:**
  ```sql
  CALL sp_SearchProducts(
    IN p_Keyword     VARCHAR(200),  -- NULL or '' = no keyword filter (matches Product_Name, Description, Shop_Name)
    IN p_CategoryID  INT,           -- NULL = all categories; non-null includes all descendant subcategories via recursive CTE
    IN p_MinPrice    DECIMAL(15,0), -- NULL = no lower bound
    IN p_MaxPrice    DECIMAL(15,0), -- NULL = no upper bound
    IN p_InStockOnly TINYINT(1),    -- 1 = Stock_Quantity > 0; 0 or NULL = all
    IN p_SortBy      VARCHAR(20),   -- 'price_asc' | 'price_desc' | 'name_asc' | 'rating_desc' | 'newest' (default 'newest')
    IN p_Page        INT,           -- 1-based page number (default 1)
    IN p_PageSize    INT            -- rows per page (default 10)
  );
  ```
* **Validation:**
  * If `p_MinPrice IS NOT NULL AND p_MaxPrice IS NOT NULL AND p_MinPrice > p_MaxPrice`, `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Minimum price cannot exceed maximum price.'`.
  * If `p_Page < 1` or `p_PageSize < 1`, raise `'Page and PageSize must be at least 1.'`.
* **Returned Columns:**
  `Product_ID`, `Product_Name`, `Unit_Price`, `Stock_Quantity`, `Avg_Rating`, `Description`, `Category_ID`, `Category_Name`, `Seller_ID`, `Shop_Name`, `Seller_Status`, `Primary_Image_URL`, `Total_Count` (window `COUNT(*) OVER()` for UI pagination).

### 3.2 `sp_GetTopSellingShops` (Owner: Huy)
* **Signature:**
  ```sql
  CALL sp_GetTopSellingShops(
    IN p_FromDate   DATE,          -- NULL = no start date filter
    IN p_ToDate     DATE,          -- NULL = no end date filter
    IN p_MinRevenue DECIMAL(15,0), -- NULL or 0 = HAVING Gross_Revenue >= p_MinRevenue
    IN p_MinOrders  INT,           -- NULL or 0 = HAVING Delivered_Orders >= p_MinOrders
    IN p_TopN       INT            -- NULL or <= 0 defaults to 10
  );
  ```
* **Validation:**
  * If `p_FromDate IS NOT NULL AND p_ToDate IS NOT NULL AND p_FromDate > p_ToDate`, `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'FromDate cannot be later than ToDate.'`.
  * If `p_MinRevenue < 0` or `p_MinOrders < 0`, raise `'Minimum thresholds cannot be negative.'`.
* **Returned Columns:**
  `Seller_ID`, `Shop_Name`, `Owner_Full_Name`, `Delivered_Orders` (`COUNT(DISTINCT o.Order_ID)`), `Total_Units_Sold` (`SUM(hi.Quantity)`), `Gross_Revenue` (`SUM(hi.Quantity * hi.Unit_Price)`).

---

## 4. Section 2.4 — Stored Functions (Owner: Huy)

*(Invoked via `SELECT fn_Name(...)`, never `CALL`.)*

### 4.1 `fn_CalculateBuyerTier`
* **Signature:**
  ```sql
  CREATE FUNCTION fn_CalculateBuyerTier(p_BuyerID INT)
  RETURNS VARCHAR(10)
  READS SQL DATA
  ```
* **Validation:** If `p_BuyerID IS NULL` or `NOT EXISTS (SELECT 1 FROM BUYER WHERE User_ID = p_BuyerID)`, raise `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Buyer ID does not exist.'`.
* **Logic & Return Value:** Opens a `CURSOR` over `ORDERS` where `Buyer_ID = p_BuyerID AND Order_Status = 'Delivered Successfully'`, loops to accumulate `v_TotalSpent` and `v_OrderCount`, and returns `'Platinum'`, `'Gold'`, `'Silver'`, or `'Member'` per Section 5.1 of `BUSINESS_RULES.md`.

### 4.2 `fn_CalculateProductNetRevenue`
* **Signature:**
  ```sql
  CREATE FUNCTION fn_CalculateProductNetRevenue(p_ProductID INT, p_Year INT)
  RETURNS DECIMAL(15,0)
  READS SQL DATA
  ```
* **Validation:**
  * If `p_ProductID IS NULL` or `NOT EXISTS (SELECT 1 FROM PRODUCT WHERE Product_ID = p_ProductID)`, `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Product ID does not exist.'`.
  * If `p_Year IS NULL OR p_Year < 2000 OR p_Year > 2100`, `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Year must be between 2000 and 2100.'`.
* **Logic & Return Value:** Opens a `CURSOR` over `'Delivered Successfully'` order items for `p_ProductID` in `YEAR(Order_Date) = p_Year` (using a distinct loop construct from `fn_CalculateBuyerTier`), proportionally deducts each order's voucher + points discount (`Line_Gross / Order_Subtotal`), and returns `ROUND(v_NetRevenue, 0)` (returns `0` if no delivered sales exist in that year).

---

## 5. Section 3 — Flask UI Screen Contracts (Owners: Hùng P, Hiếu, Hùng Đ)

| Screen | Route | SQL Objects Called | Required UI Controls & Behavior |
|---|---|---|---|
| **Shared Layout** | All | `SELECT User_ID, First_Name, Last_Name FROM USER` | Top navbar **Acting User (`RequesterID`)** selector stored in session/form, passed to all 2.1 procedures. |
| **3.1 Product Form** | `/products/new`, `/products/<id>/edit`, `POST /products/<id>/delete` | `sp_InsertProduct`, `sp_UpdateProduct`, `sp_DeleteProduct` | Fields: `Product_Name`, `Unit_Price`, `Stock_Quantity`, `Description`, `Seller_ID` (locked on edit), `Category_ID`, `Image_URL` (on create). Displays DB `SIGNAL` errors verbatim in an alert banner. |
| **3.2 Catalog List** | `/products` | `sp_SearchProducts`, `sp_DeleteProduct` | Search input, hierarchical Category dropdown, Min/Max price inputs, In-Stock checkbox, Sort dropdown, Pagination controls. Row actions: **Edit** (opens 3.1), **Delete** (confirmation modal + verbatim blocked-delete message). |
| **3.3 Analytics** | `/analytics` | `sp_GetTopSellingShops`, `fn_CalculateBuyerTier`, `fn_CalculateProductNetRevenue` | 3 panels: (1) Top Shops table with date/threshold/Top-N inputs; (2) Buyer Tier comparison table (`BUYER.Membership_Tier` stored vs `SELECT fn_CalculateBuyerTier(User_ID)` computed); (3) Product + Year Net Revenue calculator (`SELECT fn_CalculateProductNetRevenue(...)`). |