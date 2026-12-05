# BUSINESS_RULES.md — Shopee Vietnam Marketplace (Group 7)

## 1. Platform & Schema Alignment
* **DBMS:** MySQL 8.0.16+ (`InnoDB`, `utf8mb4_unicode_ci`).
* **Canonical Schema:** Follows **Assignment 1 (19 tables)** implemented in `01_create_tables.sql`.
  * **Tables:** `USER`, `BUYER`, `SELLER`, `SHIPPER`, `ADMINISTRATOR`, `SELLER_PHONE`, `CATEGORY`, `PRODUCT`, `PRODUCT_IMAGE`, `PROMOTION`, `CART`, `CONTAINS`, `ORDERS`, `HAS_ITEM`, `USE_VOUCHER`, `DELIVERY_TRACKING`, `REVIEW`, `AUDIT_LOG`, `INSPECT`.
  * **Composite Keys:** `SELLER_PHONE(User_ID, Phone_Number)`, `PRODUCT_IMAGE(Product_ID, Image_URL)`, `CONTAINS(Cart_ID, Product_ID)`, `HAS_ITEM(Order_ID, Product_ID)`, `USE_VOUCHER(Order_ID, Promotion_ID)`, `DELIVERY_TRACKING(Order_ID, Tracking_ID)`, `REVIEW(Buyer_ID, Product_ID, Review_ID)`, `AUDIT_LOG(User_ID, Audit_Date, Admin_ID)`, `INSPECT(Admin_ID, Product_ID)`.
* **Script Execution Order:**
  1. `01_create_tables.sql` (DDL + `v_user_age` view)
  2. `02_programmability.sql` (Triggers, Stored Procedures, Stored Functions)
  3. `03_insert_data.sql` (Inserted via normal DML lifecycle so triggers compute derived fields)
  4. `04_demo_test_cases.sql` (Live defense verification suite)

---

## 2. Status Domains & State Transitions

### 2.1 `USER.Account_Status`
* **Allowed Values:** `'Active'`, `'Inactive'`, `'Banned'` (default `'Active'`).
* **Rules:**
  * Only `'Active'` sellers can receive new product listings in `PRODUCT`; creating, updating, or deleting a listing requires an `'Active'` owning seller or an `'Active'` administrator (`p_RequesterID`).
  * Only `'Active'` buyers can redeem `Reward_Points` when placing or updating an order (Assignment 1, Constraint 5).

### 2.2 `ORDERS.Order_Status`
* **Allowed Values:** `'Pending'`, `'Processing'`, `'In Transit'`, `'Delivered Successfully'`, `'Cancelled'` (default `'Pending'`).
* **Lifecycle & Cancellation Rules:**
  * Standard forward flow: `Pending` $\rightarrow$ `Processing` $\rightarrow$ `In Transit` $\rightarrow$ `Delivered Successfully`.
  * **Cancellation Eligibility (Assignment 1, Constraint 2):** An order can only transition to `'Cancelled'` when its current status is `'Pending'` or `'Processing'`. Cancelling an `'In Transit'` or `'Delivered Successfully'` order is strictly forbidden.
  * **Delivery Alignment:** An order may only transition to `'Delivered Successfully'` if its latest `DELIVERY_TRACKING` row has `Delivery_Status = 'Delivered'`.

### 2.3 `DELIVERY_TRACKING.Delivery_Status`
* **Allowed Values:** `'Picked Up'`, `'In Transit'`, `'Out for Delivery'`, `'Delivered'`, `'Failed Attempt'`.
* **Rules:**
  * `Status_Timestamp` must be $\ge$ `ORDERS.Order_Date` (Assignment 1, Constraint 8).
  * Only users registered in `SHIPPER` can log tracking entries.

---

## 3. Inventory & Stock Management (`PRODUCT.Stock_Quantity`)
* **Stock Model:** `PRODUCT.Stock_Quantity` represents **immediately available stock** ($\ge 0$).
* **Trigger 2.2.1 (`HAS_ITEM` & `ORDERS`):**
  * **On `HAS_ITEM` `INSERT`:** Verify `PRODUCT.Seller_ID = ORDERS.Seller_ID` and `NEW.Quantity <= PRODUCT.Stock_Quantity`. Deduct `NEW.Quantity` from `PRODUCT.Stock_Quantity`.
  * **On `HAS_ITEM` `UPDATE`:** Compute $\Delta = \text{NEW.Quantity} - \text{OLD.Quantity}$. If $\Delta > 0$, verify $\Delta \le \text{PRODUCT.Stock\_Quantity}$ before deducting; if $\Delta < 0$, restore $|\Delta|$ to `PRODUCT.Stock_Quantity`.
  * **On `HAS_ITEM` `DELETE`:** Restore `OLD.Quantity` to `PRODUCT.Stock_Quantity`.
  * **On `ORDERS` `UPDATE` (`Order_Status`):** When an order transitions into `'Cancelled'`, restore `Quantity` for all associated `HAS_ITEM` rows back to `PRODUCT.Stock_Quantity`.

---

## 4. Pricing, Vouchers & Derived Attributes (`Trigger 2.2.2`)

### 4.1 Derived Attribute Dependency Chain
$$\text{HAS\_ITEM} + \text{USE\_VOUCHER} + \text{Points\_Redeemed} \implies \text{ORDERS.Total\_Amount} \implies \text{ORDERS.Points\_Earned} \implies \text{BUYER.Reward\_Points}$$

### 4.2 Formulas
1. **Order Subtotal:**
   $$\text{Subtotal} = \sum_{p \in \text{HAS\_ITEM}} (\text{Quantity}_p \times \text{Unit\_Price}_p)$$
2. **Voucher Discount (`USE_VOUCHER` $\bowtie$ `PROMOTION`):**
   * Each applied promotion must satisfy $\text{PROMOTION.Start\_Date} \le \text{DATE}(\text{ORDERS.Order\_Date}) \le \text{PROMOTION.End\_Date}$.
   * Per-voucher discount:
     $$D_i = \min\left(\left\lfloor \text{Subtotal} \times \frac{\text{Discount\_Percentage}_i}{100} \right\rfloor,\ \text{Max\_Discount\_Value}_i\right)$$
   * Total voucher discount is capped at $\text{Subtotal}$:
     $$D_{\text{voucher}} = \min\left(\text{Subtotal},\ \sum D_i\right)$$
3. **Loyalty Points Redemption:**
   * Conversion rate: **$1\text{ point} = 100\text{ VND}$**.
   * Validation: $\text{ORDERS.Points\_Redeemed} \le \text{BUYER.Reward\_Points}$ (for `'Active'` buyers).
   * Points discount: $D_{\text{points}} = \text{Points\_Redeemed} \times 100$.
4. **Final Order Total (`ORDERS.Total_Amount`):**
   $$\text{Total\_Amount} = \max\left(0,\ \text{Subtotal} - D_{\text{voucher}} - D_{\text{points}}\right)$$
5. **Points Earned (`ORDERS.Points_Earned`):**
   * Rate: **$1\text{ point per } 10{,}000\text{ VND}$** of `Total_Amount`:
     $$\text{Points\_Earned} = \left\lfloor \frac{\text{Total\_Amount}}{10{,}000} \right\rfloor$$
6. **Buyer Reward Points (`BUYER.Reward_Points`):**
   * Redeemed points (`Points_Redeemed`) are deducted when an active order is placed/updated, and refunded if the order becomes `'Cancelled'`.
   * `Points_Earned` is added to `BUYER.Reward_Points` **only when `Order_Status` becomes `'Delivered Successfully'`** (and adjusted if `Total_Amount` changes while delivered).

---

## 5. Buyer Membership Tiers & Revenue Definitions

### 5.1 `BUYER.Membership_Tier` (Computed by `fn_CalculateBuyerTier`)
Calculated over all orders of the buyer where `Order_Status = 'Delivered Successfully'`:
* **Platinum:** $\text{Delivered Spending} \ge 50{,}000{,}000\text{ VND}$ **AND** $\text{Delivered Order Count} \ge 10$
* **Gold:** $\text{Delivered Spending} \ge 20{,}000{,}000\text{ VND}$ (or $\ge 50{,}000{,}000\text{ VND}$ with $< 10$ orders)
* **Silver:** $\text{Delivered Spending} \ge 5{,}000{,}000\text{ VND}$
* **Member:** $\text{Delivered Spending} < 5{,}000{,}000\text{ VND}$

### 5.2 Revenue Definitions (Avoiding Duplicate Logic)
* **Shop Gross Revenue (`sp_GetTopSellingShops`):**
  $$\sum (\text{HAS\_ITEM.Quantity} \times \text{HAS\_ITEM.Unit\_Price}) \quad \text{across orders with } \text{Order\_Status} = \text{'Delivered Successfully'}$$
* **Product Net Revenue (`fn_CalculateProductNetRevenue`):**
  For each `'Delivered Successfully'` order in the target year containing `Product_ID`, allocate the order's effective discount ($\text{Order\_Effective\_Discount} = \text{Order\_Subtotal} - \text{Total\_Amount} = \min(\text{Order\_Subtotal},\ D_{\text{voucher}} + D_{\text{points}})$) proportionally to the line item's share of the order subtotal (guaranteeing $\text{Line\_Net} \ge 0$):
  $$\text{Line\_Net} = \text{Line\_Gross} - \left(\text{Order\_Effective\_Discount} \times \frac{\text{Line\_Gross}}{\text{Order\_Subtotal}}\right)$$

---

## 6. Product Deletion & Authorization Policy
* **Authorization (`p_RequesterID`):** `sp_UpdateProduct` and `sp_DeleteProduct` verify that `p_RequesterID` is either the owning `PRODUCT.Seller_ID` or exists in `ADMINISTRATOR`. `Seller_ID` is immutable on update.
* **Deletion Rule (`sp_DeleteProduct`):**
  * **Purpose & Necessity:** Allows sellers and administrators to remove mistakenly created, draft, or discontinued listings that have never participated in any order or review, keeping the storefront catalog clean and accurate while preserving referential integrity and financial/review audit trails.
  * **Blocked** if any row exists in `HAS_ITEM` or `REVIEW` referencing `Product_ID` (preserves historical order receipts and verified reviews; error advises setting `Stock_Quantity = 0` instead).
  * **Allowed** otherwise: atomically deletes dependent rows in `CONTAINS`, `PRODUCT_IMAGE`, and `INSPECT`, then deletes the row in `PRODUCT`.