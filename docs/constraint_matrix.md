# CONSTRAINT_MATRIX.md — Assignment 1 to MySQL 8.0 Traceability (M1)

## 1. Assignment 1 Semantic Constraints Traceability Matrix

| # | Constraint Name (A1) | Business Rule Specification | Enforced In | Mechanism / Object Name |
|---|---|---|---|---|
| **1** | **Self-Purchase Restriction** | A user who is both Buyer and Seller cannot buy from their own shop (`Buyer_ID <> Seller_ID`). | `01_create_tables.sql` | `ORDERS` table-level `CHECK` constraint: `chk_orders_self CHECK (Buyer_ID <> Seller_ID)`. |
| **2** | **Order Cancellation Eligibility** | An order can only transition to `'Cancelled'` if its prior status is `'Pending'` or `'Processing'`. | `02_programmability.sql` | `BEFORE UPDATE` trigger on `ORDERS` (`trg_orders_before_update`) checking `OLD.Order_Status IN ('Pending', 'Processing')` when `NEW.Order_Status = 'Cancelled'`. |
| **3** | **Price & Discount Bounds** | `PRODUCT.Unit_Price > 0`, `HAS_ITEM.Unit_Price > 0`, and `PROMOTION.Discount_Percentage` $\in [0, 100]$. | `01_create_tables.sql` | `chk_product_price`, `chk_hasitem_price`, `chk_promo_pct`, `chk_promo_max` (`CHECK` constraints). |
| **4** | **Verified Review Condition** | A buyer can only review a product if they have a `'Delivered Successfully'` order containing that product. | `02_programmability.sql` | `BEFORE INSERT` trigger on `REVIEW` (`trg_review_before_insert`) querying `ORDERS` $\bowtie$ `HAS_ITEM`. |
| **5** | **Reward Points Redemption State** | `Points_Redeemed > 0` is only permitted if `USER.Account_Status = 'Active'` and `Points_Redeemed <= BUYER.Reward_Points`. | `02_programmability.sql` | `BEFORE INSERT` & `BEFORE UPDATE` triggers on `ORDERS` checking `USER.Account_Status` and `BUYER.Reward_Points`. |
| **6** | **Inventory Stock & Seller Match Check** | Requested `HAS_ITEM.Quantity <= PRODUCT.Stock_Quantity`, and `PRODUCT.Seller_ID = ORDERS.Seller_ID`. | `02_programmability.sql` | Trigger 2.2.1 (`trg_hasitem_before_insert`, `trg_hasitem_before_update`, `trg_hasitem_after_*`, `trg_orders_after_update_stock`). |
| **7** | **Promotional Timeframe Logic** | `PROMOTION.End_Date >= PROMOTION.Start_Date`, and applied vouchers must be valid on `ORDERS.Order_Date`. | `01_create_tables.sql` & `02_programmability.sql` | Date range enforced in `01_create_tables.sql` (`chk_promo_dates`); active order-date window enforced in `BEFORE INSERT` trigger on `USE_VOUCHER`. |
| **8** | **Delivery Timestamp Order** | `DELIVERY_TRACKING.Status_Timestamp >= ORDERS.Order_Date`. | `02_programmability.sql` | `BEFORE INSERT` & `BEFORE UPDATE` triggers on `DELIVERY_TRACKING` comparing `NEW.Status_Timestamp` against `ORDERS.Order_Date`. |
| **9** | **Promotion Code Frequency** | A specific `Promotion_ID` can be applied at most once per `Order_ID`. | `01_create_tables.sql` | Composite `PRIMARY KEY (Order_ID, Promotion_ID)` on `USE_VOUCHER`. |
| **10** | **Registration Age Limit** | User must be at least 15 years old at account creation (`Created_At`). | `01_create_tables.sql` | `USER` table `CHECK` constraint: `check_users_age15 CHECK (TIMESTAMPDIFF(YEAR, Date_Of_Birth, Created_At) >= 15)`. |

---

## 2. Additional Single-Table Domain & Integrity Constraints (`01_create_tables.sql`)

| Table | Constraint Name | Rule Enforced |
|---|---|---|
| `USER` | `uq_users_email`, `check_users_email` | Unique, valid email format (`^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$`) |
| `USER` | `check_users_status` | `Account_Status IN ('Active', 'Inactive', 'Banned')` |
| `USER` | `check_users_pwd`, `check_users_names` | Hashed password length $\ge 32$; non-empty trimmed `First_Name` and `Last_Name` |
| `BUYER` | `check_buyer_tier`, `check_buyer_points` | `Membership_Tier IN ('Member', 'Silver', 'Gold', 'Platinum')`; `Reward_Points >= 0` |
| `SELLER` | `uq_seller_shop`, `check_seller_shop` | Unique, non-empty `Shop_Name` |
| `ADMINISTRATOR` | `chk_admin_level` | `Security_Level BETWEEN 1 AND 5` |
| `SELLER_PHONE` | `chk_phone_format` | Vietnamese phone format: `^(0|\+84)[0-9]{9}$` |
| `PRODUCT` | `uq_product_seller_name`, `chk_product_stock`, `chk_product_rating` | Unique `Product_Name` per `Seller_ID`; `Stock_Quantity >= 0`; `Avg_Rating BETWEEN 0 AND 5` |
| `CART` | `uq_cart_buyer`, `chk_cart_dates` | Enforces 1:1 `BUYER`–`CART`; `Update_At >= Creation_Date` |
| `CONTAINS` / `HAS_ITEM` | `chk_contains_qty`, `chk_hasitem_qty` | `Quantity > 0` |
| `ORDERS` | `chk_orders_status`, `chk_orders_payment`, `chk_orders_redeem`, `chk_orders_total`, `chk_orders_earned` | Valid order status & payment method enums; non-negative points & totals |
| `DELIVERY_TRACKING` | `chk_track_status` | `Delivery_Status IN ('Picked Up', 'In Transit', 'Out for Delivery', 'Delivered', 'Failed Attempt')` |
| `REVIEW` | `chk_review_stars` | `Rating_Stars BETWEEN 1 AND 5` |

---

## 3. Total-Participation & Structural Rules Not Enforceable in Static DDL

Because standard relational DDL (`CREATE TABLE`) cannot enforce mandatory participation on the parent/referencing side without circular foreign keys or deferred constraints (which MySQL InnoDB does not support), the following EERD double-line participation rules are documented and enforced via **sample data (`03_insert_data.sql`)**, **stored procedures (`02_programmability.sql`)**, and **application logic**:

1. **Total Specialization of `USER` (`BUYER` $\cup$ `SELLER` $\cup$ `SHIPPER` $\cup$ `ADMINISTRATOR`):**
   * Every `USER` row must belong to at least one subclass table (overlapping allowed). Enforced by account registration procedures and verified in `03_insert_data.sql`.
2. **Mandatory `BUYER`–`CART` 1:1 Participation:**
   * `CART.Buyer_ID` is `UNIQUE NOT NULL` (every cart has one buyer), while every `BUYER` must own a `CART` row. Enforced by inserting a `CART` row whenever a `BUYER` is created.
3. **Mandatory `AUDIT_LOG` Participation on `USER`:**
   * EERD specifies total participation of `USER` in `TARGET` (`AUDIT_LOG`). Every `USER` in `03_insert_data.sql` has at least one `AUDIT_LOG` entry.
4. **Mandatory `INSPECT` Participation on `PRODUCT`:**
   * EERD specifies total participation of `PRODUCT` in `INSPECT`. Every `PRODUCT` in `03_insert_data.sql` has at least one `INSPECT` row (and `sp_DeleteProduct` cleans up `INSPECT` when deleting an un-ordered product).
5. **Mandatory `ORDERS`–`HAS_ITEM` Participation:**
   * Every `ORDERS` record must contain at least one `HAS_ITEM` row. Enforced at checkout/insertion in `03_insert_data.sql` and application checkout flow.
6. **Non-Cyclic `CATEGORY` Hierarchy (`Parent_Category_ID`):**
   * While `Parent_Category_ID` is a self-referencing FK on `CATEGORY`, preventing cycles (`A -> B -> A`) is enforced in `sp_SearchProducts` (recursive CTE depth guard) and category management.