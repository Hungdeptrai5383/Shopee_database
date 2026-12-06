# Hướng dẫn Demo Test Cases theo Rubric (`tests/demo/`)

Thư mục này chia toàn bộ kịch bản demo SQL thành **7 file nhỏ, độc lập**, bám sát 1-đối-1 theo bảng chấm điểm Rubric (Phần 1 + Phần 2 = 7/10 điểm) và tách riêng 3 cụm trigger của mục **2.2** để từng thành viên dễ trình bày.

> **Đặc điểm thiết kế:**
> - **Độc lập & chạy lại thoải mái (Idempotent):** Mọi file có ghi dữ liệu đều bọc trong `START TRANSACTION ... ROLLBACK` (hoặc tự dọn bản ghi tạm / khôi phục nguyên trạng), không làm sai lệch dữ liệu gốc trong `shopee_vn`.
> - **Đủ 3 nhóm test case (Valid / Error / Edge):** Tổng hợp tinh gọn từ `sql/04_demo_test_cases.sql` và 4 bộ regression test trong `tests/`.
> - **Kết quả dễ đọc khi thuyết trình:** Hiển thị bảng tổng hợp `Case_ID | Test_Case | Status | Observed/Detail` kèm dữ liệu truy vấn trực tiếp.

---

## 1. Bản đồ 7 file Demo theo Rubric

| Thứ tự | File SQL | Mục Rubric | Điểm | Thành viên phụ trách | Tính chất dữ liệu |
|---|---|---|---:|---|---|
| 1 | `demo_1_schema_data.sql` | **Part 1:** Schema, Seed Data & Table Constraints | 3.0 | Hưng-P (M1), Hiếu (M5), Huy (M14) | Đọc + `ROLLBACK` |
| 2 | `demo_2_1_crud.sql` | **Part 2.1:** Product CRUD Stored Procedures | 1.0 | Hiếu (M4) | Ghi tạm + tự xóa/khôi phục |
| 3 | `demo_2_2a_inventory.sql` | **Part 2.2 (1/3):** Inventory Triggers | 1.0 *(chung 2.2)* | Hưng-Đ (M7) | `START TRANSACTION ... ROLLBACK` |
| 4 | `demo_2_2b_derived_order.sql` | **Part 2.2 (2/3):** Derived Order, Voucher, Points & Lifecycle Triggers | *(chung 2.2)* | Hưng-P (M2) | `START TRANSACTION ... ROLLBACK` |
| 5 | `demo_2_2c_review.sql` | **Part 2.2 (3/3):** Verified Review & `Avg_Rating` Triggers *(Bonus)* | *(chung 2.2)* | Hiếu (M17) | `START TRANSACTION ... ROLLBACK` |
| 6 | `demo_2_3_retrieval.sql` | **Part 2.3:** Retrieval Stored Procedures | 1.0 | Hưng-Đ (M8), Huy (M11) | 100% Read-Only |
| 7 | `demo_2_4_functions.sql` | **Part 2.4:** Stored Functions (Cursor + Loop) | 1.0 | Huy (M12, M13) | 100% Read-Only |

*(Phần **Part 3 — 3.0 điểm** demo trực tiếp trên giao diện web Flask tại `http://127.0.0.1:5000`.)*

---

## 2. Cách chạy nhanh khi Demo

### Bước chuẩn bị (chạy 1 lần trước buổi demo)
Khởi tạo sạch database `shopee_vn` (bỏ qua file `04` gốc nếu muốn demo từng phần):

```powershell
# Windows PowerShell
.\scripts\run_all.ps1 -NoDemo
```

```bash
# macOS / Linux / Git Bash
./scripts/run_all.sh --no-demo
```

### Chạy từng file demo theo mục giảng viên hỏi

**Cách 1 — Windows PowerShell (khuyến nghị khi dùng CLI):**
```powershell
Get-Content -Encoding UTF8 tests\demo\demo_1_schema_data.sql       | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_1_crud.sql            | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_2a_inventory.sql      | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_2b_derived_order.sql  | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_2c_review.sql         | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_3_retrieval.sql       | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
Get-Content -Encoding UTF8 tests\demo\demo_2_4_functions.sql       | mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn
```

**Cách 2 — Bash / Git Bash:**
```bash
mysql -u root -p --default-character-set=utf8mb4 --table shopee_vn < tests/demo/demo_1_schema_data.sql
```

**Cách 3 — MySQL Workbench / DBeaver:**
Mở trực tiếp file `.sql` trong `tests/demo/` và bấm **Execute All** (`Ctrl + Shift + Enter`). Mỗi phần xuất ra 1–3 tab kết quả rất gọn.

---

## 3. Giải thích chi tiết từng file & từng Test Case

### File 1: `demo_1_schema_data.sql` — Part 1: Schema, Seed Data & Constraints (3.0đ)

Gồm 3 bảng kết quả:
1. **Bảng A — Đếm dòng cả 19 bảng:** Xác nhận đủ 19 bảng cơ sở (`USER` đến `INSPECT`) và tất cả đều có `>= 5` dòng dữ liệu thực tế.
2. **Bảng B — Kiểm tra cấu trúc & toàn vẹn dữ liệu:**
   - Cả 19 bảng dùng InnoDB và có khóa chính.
   - `Age` không lưu trực tiếp trên `USER` mà tính dẫn xuất qua view `v_user_age`.
   - Cây `CATEGORY` 3 cấp dưới `Category_ID = 1` (`1 -> 4,5 -> 8,9`: 5 nút, độ sâu 2).
   - Chuyên biệt hóa chồng lấp (Overlapping): Users 7, 8 vừa là Buyer + Seller; User 13 vừa là Buyer + Shipper.
   - Tham gia toàn phần (Total Participation): mọi `USER` có `>= 1` role và `>= 1` `AUDIT_LOG`; mọi `BUYER` có đúng 1 `CART`; mọi `PRODUCT` có `>= 1` `PRODUCT_IMAGE` và `>= 1` `INSPECT`.
3. **Bảng C — Demo ràng buộc tầng bảng (`CHECK` / `UNIQUE` / `FK`, tự `ROLLBACK`):**

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `S-01` | Error | Thêm `USER` dưới 15 tuổi tại thời điểm `Created_At` | Bị chặn bởi `chk_users_age15` |
| `S-02` | Error | Thêm `SELLER_PHONE` sai định dạng `'12345'` | Bị chặn bởi `chk_phone_format` |
| `S-03` | Error | Thêm `PRODUCT` với `Unit_Price = 0` | Bị chặn bởi `chk_product_price` |
| `S-04` | Error | Thêm `PRODUCT` trùng tên trong cùng 1 Seller (`Seller 7`) | Bị chặn bởi `uq_product_seller_name` |
| `S-05` | Error | Thêm `PROMOTION` có `End_Date < Start_Date` | Bị chặn bởi `chk_promo_dates` |
| `S-06` | Error | Tạo `ORDERS` tự mua hàng của chính mình (`Buyer 7 = Seller 7`) | Bị chặn bởi `chk_orders_self` |
| `S-07` | Error | Thêm `REVIEW` với `Rating_Stars = 6` (ngoài khoảng `1..5`) | Bị chặn bởi `chk_review_stars` |
| `S-08` | Error | Thêm `PRODUCT` trỏ tới `Category_ID = 999` không tồn tại | Bị chặn bởi `fk_product_category` |
| `S-09` | Edge Valid | Thêm `USER` đúng tròn 15 tuổi tại `Created_At` (giá trị biên) | Thành công (sau đó `ROLLBACK`) |

---

### File 2: `demo_2_1_crud.sql` — Part 2.1: Product CRUD Procedures (1.0đ)

Kiểm thử `sp_InsertProduct`, `sp_UpdateProduct`, `sp_DeleteProduct` (`sql/parts/02a_product_crud.sql`):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `C-01` | Valid | Seller 11 (Active) gọi `sp_InsertProduct` kèm `Image_URL` | Tạo mới thành công 1 dòng `PRODUCT` + 1 dòng `PRODUCT_IMAGE`, trả về `Product_ID` |
| `C-02` | Valid | Seller 11 gọi `sp_UpdateProduct` đổi tên, giá, tồn kho, danh mục | Cập nhật đúng các trường, giữ nguyên `Seller_ID` (bất biến) |
| `C-03` | Edge Valid | Gắn SP tạm vào `CONTAINS` (giỏ hàng) & `INSPECT`, rồi gọi `sp_DeleteProduct` | Xóa nguyên tử (atomic transaction) sạch cả 4 bảng `CONTAINS`, `PRODUCT_IMAGE`, `INSPECT`, `PRODUCT` |
| `C-04` | Valid | Admin Active (18) gọi `sp_UpdateProduct` trên SP 17 của Seller Inactive (12) | Thành công (sau đó tự khôi phục nguyên trạng SP 17) |
| `C-05` | Error | Seller 8 tạo SP giùm Seller 7 (không phải chủ sở hữu / Admin) | `SIGNAL 45000`: `Unauthorized:...` |
| `C-06` | Error | Admin 18 tạo SP cho Seller 12 đang `Inactive` | `SIGNAL 45000`: `Seller_ID does not exist or seller account is not Active...` |
| `C-07` | Error | Seller 7 tạo SP trùng tên `'iPhone 15 Pro Max 256GB VN/A'` | `SIGNAL 45000`: `Product_Name already exists for this seller...` |
| `C-08` | Error | Tạo SP với `Unit_Price = 0` | `SIGNAL 45000`: `Unit_Price must be greater than 0 VND...` |
| `C-09` | Error | Tạo SP với `Stock_Quantity = -5` | `SIGNAL 45000`: `Stock_Quantity cannot be negative...` |
| `C-10` | Error | Seller Inactive (12) tự gọi `sp_UpdateProduct` trên SP 17 của mình | `SIGNAL 45000`: `Unauthorized:...` |
| `C-11` | Error | Gọi `sp_DeleteProduct(7, 1)` xóa SP 1 đã nằm trong `HAS_ITEM` | `SIGNAL 45000`: chặn xóa và hướng dẫn đặt `Stock_Quantity = 0` để ngừng bán |

---

### File 3: `demo_2_2a_inventory.sql` — Part 2.2 (1/3): Inventory Triggers

Kiểm thử cụm trigger tồn kho (`sql/parts/02c_trigger_inventory.sql`) trên đơn hàng tạm của Seller 11 (`ROLLBACK` toàn bộ):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `I-01` | Error | Thêm SP 1 (của Seller 7) vào đơn hàng của Seller 11 | Bị chặn: `Order item product does not belong to the order seller.`; tồn kho SP 1 không đổi |
| `I-02` | Error | Đặt 1 cái SP 14 đang hết hàng (`Stock_Quantity = 0`) | Bị chặn: `Requested quantity exceeds available stock quantity.` |
| `I-03` | Valid | `INSERT HAS_ITEM` mua 5 cái SP 15 (tồn kho ban đầu `35`) | Tồn kho tự giảm `35 -> 30` |
| `I-04` | Valid | `UPDATE HAS_ITEM` tăng số lượng `5 -> 8` | Tồn kho tự trừ phần chênh lệch `30 -> 27` (`-3`) |
| `I-05` | Valid | `UPDATE HAS_ITEM` giảm số lượng `8 -> 3` | Tồn kho tự hoàn phần chênh lệch `27 -> 32` (`+5`) |
| `I-06` | Error | `UPDATE HAS_ITEM` tăng số lượng vượt tổng tồn kho (`36`) | Bị chặn: `Insufficient stock quantity for quantity increase.`; tồn kho giữ nguyên `32` |
| `I-07` | Edge Valid | `UPDATE HAS_ITEM` tăng đúng bằng toàn bộ tồn kho (`35`) | Thành công; tồn kho còn đúng `0` |
| `I-08` | Valid | Chuyển `ORDERS.Order_Status` từ `Pending -> Cancelled` | Tồn kho tự động hoàn lại toàn bộ `0 -> 35` |
| `I-09` | Error | Thử `DELETE` dòng `HAS_ITEM` của đơn hàng đã giao (`Order_ID = 1001`) | Bị chặn bởi `trg_hasitem_before_delete` (bảo vệ lịch sử đơn hoàn tất) |

---

### File 4: `demo_2_2b_derived_order.sql` — Part 2.2 (2/3): Derived Order, Voucher, Points & Lifecycle Triggers

Kiểm thử cụm trigger đơn hàng & giá trị dẫn xuất (`sql/parts/02b_triggers_order_derived.sql`). Gồm 1 bảng snapshot dữ liệu đơn hàng mẫu (`1003, 1011, 1013, 1015`) và 1 bảng kết quả live transaction (`ROLLBACK` toàn bộ):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `O-01` | Valid | Thêm `USER` + `BUYER` mới | `trg_buyer_ai_create_cart` tự tạo đúng 1 `CART` cho buyer mới |
| `O-02` | Valid | Đơn 4 × SP 15 (`1,160,000`) áp đồng thời Promo 1 (10% max 100k) + Promo 3 (50% max 50k) | Tổng giảm `150,000`, `ORDERS.Total_Amount` tự tính = `1,010,000` |
| `O-03a` | Error | Áp Promo 5 (hết hạn năm 2024) cho đơn năm 2026 | Bị chặn bởi `trg_voucher_bi` (`cannot be used`) |
| `O-03b` | Error | Áp Promo 7 (hiệu lực năm 2027 — chưa bắt đầu) cho đơn năm 2026 | Bị chặn bởi `trg_voucher_bi` (`cannot be used`) |
| `O-04` | Valid | Buyer 1 đổi 100 điểm (`-10,000` VND) trên đơn mới, rồi hủy đơn (`Cancelled`) | `Reward_Points` trừ ngay 100, `Total_Amount` giảm `10,000`; khi hủy đơn 100 điểm được hoàn lại đầy đủ |
| `O-05a` | Error | Buyer 6 đang bị `Banned` cố đổi 10 điểm thưởng | Bị chặn: yêu cầu tài khoản `Active` |
| `O-05b` | Error | Buyer 1 cố đổi `999,999` điểm (vượt số dư hiện có) | Bị chặn: vượt số điểm hiện có (`exceeds`) |
| `O-06a` | Error | Nhảy cóc trạng thái `Pending -> Delivered Successfully` | Bị chặn: `Invalid status change` |
| `O-06b` | Error | Thêm `DELIVERY_TRACKING` có `Status_Timestamp < Order_Date` | Bị chặn: `earlier than Order_Date` |
| `O-06c` | Error | Chuyển `In Transit -> Delivered Successfully` khi chưa có bản ghi tracking `Delivered` | Bị chặn: `latest tracking status` không phải `Delivered` |
| `O-06d` | Valid | Thêm tracking `Delivered` rồi cập nhật `Delivered Successfully` | Thành công; `Points_Earned = FLOOR(1,010,000 / 10,000) = 101` điểm và cộng ngay vào `BUYER.Reward_Points` |
| `O-07` | Edge Error | Thử hủy đơn đã `Delivered Successfully` | Bị chặn: trạng thái cuối `(final)` bất biến |
| `O-08` | Consistency | Đối chiếu toàn bộ DB sau khi `ROLLBACK` | `0` sai lệch giữa giá trị lưu trữ (`Total_Amount`, `Points_Earned`, `Reward_Points`) và công thức dẫn xuất |

---

### File 5: `demo_2_2c_review.sql` — Part 2.2 (3/3): Verified Review & `Avg_Rating` Triggers

Kiểm thử trigger đánh giá đã mua hàng và cập nhật `PRODUCT.Avg_Rating` (`sql/parts/02f_trigger_review.sql`) trên SP 15 & SP 16 (`ROLLBACK` toàn bộ):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `R-01` | Error | Buyer 1 (chưa từng mua SP 15) gửi đánh giá | Bị chặn: `Verified review required:...` |
| `R-02` | Error | Buyer 2 (mới có đơn `Pending`, chưa giao) gửi đánh giá SP 15 | Bị chặn: `Verified review required:...` |
| `R-03` | Valid | Buyer 4 (đã `Delivered Successfully`) đánh giá 5★ cho SP 15 | `PRODUCT.Avg_Rating` tự cập nhật = `5.00` |
| `R-04` | Valid | Buyer 3 (đã giao) đánh giá 4★ cho SP 15 | `PRODUCT.Avg_Rating` tự tính trung bình (5 & 4) = `4.50` |
| `R-05` | Valid | Buyer 3 sửa đánh giá `4 -> 2` sao | `PRODUCT.Avg_Rating` tự tính lại (5 & 2) = `3.50` |
| `R-06` | Error | Buyer 4 cố `UPDATE` review chuyển sang SP 16 (chưa từng mua) | Bị chặn bởi `trg_review_bu` (`Verified review required:...`) |
| `R-07` | Edge Valid | Buyer 3 (đã mua cả SP 15 & SP 16) chuyển review 2★ từ SP 15 sang SP 16 | Trigger tính lại **cả 2 sản phẩm**: SP 15 = `5.00`, SP 16 = `2.00` |
| `R-08` | Edge Valid | Xóa đánh giá cuối cùng của SP 15 | `PRODUCT.Avg_Rating` tự reset về `0.00` (không bị `NULL`) |

---

### File 6: `demo_2_3_retrieval.sql` — Part 2.3: Retrieval Stored Procedures (1.0đ)

Kiểm thử `sp_SearchProducts` và `sp_GetTopSellingShops` (`sql/parts/02d_retrieval_procs.sql`, hoàn toàn Read-Only):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `Q-01` | Valid | `sp_SearchProducts`: từ khóa `'Phone'`, giá `1M..30M`, `InStockOnly = 1`, `price_asc` | Trả về các điện thoại còn hàng sắp theo giá tăng dần |
| `Q-02` | Valid | `sp_SearchProducts`: lọc `Category_ID = 1` dùng `WITH RECURSIVE` | Duyệt đủ 3 cấp danh mục (`1 -> 4,5 -> 8,9`), sắp theo `price_desc` |
| `Q-03a/b` | Edge | `sp_SearchProducts`: danh mục `6` với `InStockOnly = 0` vs `1` | `0` hiển thị cả SP 14 (`Stock = 0`); `1` ẩn SP 14 |
| `Q-04` | Edge | `sp_SearchProducts`: phân trang `Page = 2, PageSize = 5` | Trả về đúng 5 dòng trang 2 kèm cột cửa sổ `Total_Count` |
| `Q-05` | Valid | `sp_GetTopSellingShops`: năm 2026, `MinRevenue = 0` | Hiển thị tất cả shop có đơn giao năm 2026 (gồm cả shop nhỏ Seller 10) |
| `Q-06` | Valid | `sp_GetTopSellingShops`: năm 2026, `HAVING MinRevenue >= 10,000,000` | Loại bỏ các shop dưới 10 triệu nhờ mệnh đề `HAVING` |
| `Q-07` | Edge | `sp_GetTopSellingShops(NULL, NULL, NULL, NULL, 0)` | Tham số `TopN <= 0` tự động đưa về mặc định `10` |
| `Q-08` | Error | `sp_SearchProducts` với `MinPrice = 5M > MaxPrice = 1M` | `SIGNAL 45000`: `Minimum price cannot exceed maximum price.` |
| `Q-09` | Error | `sp_SearchProducts` với `Page = 0` | `SIGNAL 45000`: `Page and PageSize must be at least 1.` |
| `Q-10` | Error | `sp_GetTopSellingShops` với `FromDate = 2026-12-31 > ToDate = 2026-01-01` | `SIGNAL 45000`: `FromDate cannot be later than ToDate.` |
| `Q-11` | Error | `sp_GetTopSellingShops` với `MinRevenue = -1` | `SIGNAL 45000` chặn ngưỡng doanh thu âm |

---

### File 7: `demo_2_4_functions.sql` — Part 2.4: Stored Functions (1.0đ)

Kiểm thử `fn_CalculateBuyerTier` (Cursor + `LOOP`) và `fn_CalculateProductNetRevenue` (Cursor + `REPEAT`) (`sql/parts/02e_functions.sql`, hoàn toàn Read-Only):

| Case ID | Loại | Mô tả | Kết quả mong đợi |
|---|---|---|---|
| `F-01` | Valid | `fn_CalculateBuyerTier(1..4)` đối chiếu với `BUYER.Membership_Tier` | Buyer 1 = `Platinum`, Buyer 2 = `Gold`, Buyer 3 = `Silver`, Buyer 4 = `Member` (`MATCH` 100%) |
| `F-02a` | Valid | `fn_CalculateProductNetRevenue(8, 2026)` — 10 đơn đã giao có áp voucher | `56,515,500` VND |
| `F-02b` | Valid | `fn_CalculateProductNetRevenue(1, 2026)` — đơn có voucher bị trần `Max_Discount_Value` | `28,990,000` VND |
| `F-02c` | Valid | `fn_CalculateProductNetRevenue(5, 2026)` — đơn nhiều mặt hàng, phân bổ chiết khấu theo tỷ lệ | `7,935,017` VND |
| `F-02d` | Valid | `fn_CalculateProductNetRevenue(12, 2024)` — đơn lịch sử dùng voucher 2024 đã hết hạn | `1,000,000` VND |
| `F-02e` | Edge Valid | `fn_CalculateProductNetRevenue(1, 2025)` — SP hợp lệ nhưng không có doanh số năm 2025 | `0` VND |
| `F-03` | Error | `fn_CalculateBuyerTier(999999)` | `SIGNAL 45000`: `Buyer ID does not exist.` |
| `F-04` | Error | `fn_CalculateProductNetRevenue(999999, 2026)` | `SIGNAL 45000`: `Product ID does not exist.` |
| `F-05` | Error | `fn_CalculateProductNetRevenue(1, 1999)` | `SIGNAL 45000`: `Year must be between 2000 and 2100.` |

---

## 4. Phân biệt với các bộ Regression Test trong `tests/`

- **`tests/demo/*.sql`** *(thư mục này)*: dùng khi **demo trực tiếp trước giảng viên** — ngắn gọn, chia đúng mục Rubric, kết quả trực quan.
- **`tests/test_*.sql`** *(thư mục cha)*: dùng để **kiểm thử tự động chuyên sâu (regression)** bao phủ hàng trăm case biên khi phát triển hoặc khi giảng viên muốn xem độ phủ kiểm thử:
  - `tests/test_hung.sql` — Kiểm thử sâu M1 & M2 (schema + 15 triggers đơn hàng).
  - `tests/test_hieu_m4_m5_m17.sql` — Kiểm thử sâu M4, M5, M17 (catalog data + CRUD + review triggers).
  - `tests/test_hungd_m7_m8.sql` — Kiểm thử sâu M7 & M8 (inventory triggers + search proc).
  - `tests/test_huy_m11_m14.sql` — Kiểm thử sâu M11–M14 (top shops + functions + order fixtures).
