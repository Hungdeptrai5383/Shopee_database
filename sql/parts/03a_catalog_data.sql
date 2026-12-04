-- =====================================================================
-- 03a_catalog_data.sql | Owner: Hieu | Plan: M5
-- USER, BUYER, SELLER, SHIPPER, ADMINISTRATOR, SELLER_PHONE, CATEGORY, PRODUCT, PRODUCT_IMAGE, PROMOTION, CART, CART_ITEM, AUDIT, INSPECT
-- Rules: end the file with "DELIMITER ;" if you used DELIMITER $$.
--        Errors: SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '...';
-- TODO: implement (this stub is comments only so the build runs clean).
-- =====================================================================
-- DATA MAP (Which rows serve which demo / teammate requirement)
-- =====================================================================
-- 1. USER (22 rows, all ages >= 15 at Created_At; every user >= 1 role):
--    * Buyers only (1..6):
--        - User 1 (Nguyen Minh Anh, Active)    : Target Platinum buyer (>=50M VND & >=10 delivered orders in 03b)
--        - User 2 (Tran Quoc Bao, Active)      : Target Gold buyer (>=20M VND in 03b)
--        - User 3 (Le Thu Ha, Active)          : Target Silver buyer (>=5M VND in 03b)
--        - User 4 (Pham Hoang Nam, Active)     : Target Member buyer (<5M VND in 03b)
--        - User 5 (Bui Thanh Thao, Inactive)   : Inactive buyer (tests Constraint 5: cannot redeem points)
--        - User 6 (Hoang Van Kien, Banned)     : Banned buyer (tests Constraint 5: cannot redeem points)
--    * Multi-role Buyer + Seller (7..8) [Total + Overlapping specialization]:
--        - User 7 (Phan Minh Hung, Active)     : Buyer + Seller ('HungTech Official Store') -> Self-purchase test
--        - User 8 (Dao Nguyen Hung, Active)    : Buyer + Seller ('Saigon Home & Living')    -> Self-purchase test
--    * Sellers only (9..12):
--        - User 9  (Do Quang Vinh, Active)     : 'Vinh Audio & Accessories' (Active top-tier shop)
--        - User 10 (Ngo Thuy Duong, Active)    : 'Duong Beauty & Fashion'   (Active mid-tier shop)
--        - User 11 (Ly Hai Yen, Active)        : 'Yen Fashion Boutique'     (Small shop: below HAVING threshold)
--        - User 12 (Trinh Cong Son, Inactive)  : 'Old Books & Vintage Tech' (Inactive seller: sp_InsertProduct blocked)
--    * Shippers (13..17) [User 13 is also Buyer -> 3rd multi-role user]:
--        - Users 13..17 (5 Active shippers covering HCMC districts)
--    * Administrators (18..22):
--        - Users 18..21 (4 Active admins, Security_Level 5, 4, 3, 2)
--        - User 22 (Inactive admin, Security_Level 1 -> tests inactive requester rejection)
--
-- 2. CATEGORY (9 rows, 3-level tree; EVERY category has >= 1 product):
--    * Level 1 (Root) : 1 (Dien tu & Cong nghe), 2 (Thoi trang & Phu kien), 3 (Nha cua & Doi song)
--    * Level 2        : 4 (Dien thoai & MTB < 1), 5 (Am thanh & Phu kien < 1),
--                       6 (Thoi trang Nam & Nu < 2), 7 (Do gia dung thong minh < 3)
--    * Level 3 (Leaf) : 8 (Dien thoai thong minh < 4), 9 (Tai nghe khong day < 5)
--    -> Filtering Category_ID = 1 via recursive CTE hits 1, 4, 5, 8, 9.
--
-- 3. PRODUCT (18 rows):
--    * Products 1..13 : Active sellers (7..10), ample stock -> intended for orders & reviews in 03b
--                       (sp_DeleteProduct will be BLOCKED on these).
--    * Product 14     : Seller 11, Stock_Quantity = 0 (out-of-stock demo for sp_SearchProducts & inventory trigger).
--    * Products 15..16: Seller 11, RESERVED with NO orders & NO reviews -> sp_DeleteProduct ALLOWED!
--                       (03b_order_data.sql should NOT reference Products 15..16.)
--                       Product 15 is intentionally placed in CONTAINS, PRODUCT_IMAGE, INSPECT
--                       to demonstrate atomic multi-table deletion.
--    * Products 17..18: Seller 12 (Inactive). Seller 12 cannot update/delete; Active Admin (18..21) can.
--
-- 4. PROMOTION (7 rows):
--    * 1..4 : Active in 2025-2026 (Promo 1 & 3 test Max_Discount_Value cap; 2 & 4 higher cap)
--    * 5..6 : Expired (2024 & Nov 2025) -> valid on old orders in 03b, rejected on 2026 orders
--    * 7    : Future (2027) -> tests not-yet-started voucher rejection
--
-- 5. TOTAL PARTICIPATION (Decision D9):
--    * Every USER (1..22) has >= 1 role and >= 1 AUDIT_LOG row (22 rows).
--    * Every BUYER (1..8, 13) has exactly 1 CART row (9 rows; auto-created by trg_buyer_ai_create_cart).
--    * Every PRODUCT (1..18) has >= 1 PRODUCT_IMAGE row and >= 1 INSPECT row (18 rows).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. USER (22 rows)
-- ---------------------------------------------------------------------
INSERT INTO USER (
  User_ID, Email, Password, First_Name, Last_Name,
  Street, Ward, District, City, Date_Of_Birth, Created_At, Account_Status
) VALUES
  -- Dedicated Buyers (1..6)
  (1,  'minhanh.nguyen@gmail.com',  '$2b$12$KIX01MinhAnhNguyenShopeeVNHashValue000000000000000001', 'Minh Anh',   'Nguyễn', '128 Nguyễn Huệ',       'Bến Nghé',    'Quận 1',      'TP. Hồ Chí Minh', '1998-04-12', '2023-03-10 09:15:00', 'Active'),
  (2,  'quocbao.tran@gmail.com',    '$2b$12$KIX02QuocBaoTranShopeeVNHashValue0000000000000000002',   'Quốc Bảo',   'Trần',   '45 Võ Văn Tần',        'Võ Thị Sáu',  'Quận 3',      'TP. Hồ Chí Minh', '1995-08-22', '2023-06-05 14:20:00', 'Active'),
  (3,  'thuha.le@gmail.com',        '$2b$12$KIX03ThuHaLeShopeeVNHashValue00000000000000000000003',   'Thu Hà',     'Lê',     '210 Điện Biên Phủ',    'Phường 17',   'Bình Thạnh',  'TP. Hồ Chí Minh', '2000-11-03', '2023-09-18 11:00:00', 'Active'),
  (4,  'hoangnam.pham@gmail.com',   '$2b$12$KIX04HoangNamPhamShopeeVNHashValue0000000000000000004',  'Hoàng Nam',  'Phạm',   '88 Võ Văn Ngân',       'Bình Thọ',    'Thủ Đức',     'TP. Hồ Chí Minh', '2003-02-19', '2024-01-12 08:30:00', 'Active'),
  (5,  'thanhthao.bui@gmail.com',   '$2b$12$KIX05ThanhThaoBuiShopeeVNHashValue0000000000000000005',  'Thanh Thảo', 'Bùi',    '15 Phan Xích Long',    'Phường 2',    'Phú Nhuận',   'TP. Hồ Chí Minh', '1999-07-07', '2024-02-20 16:45:00', 'Inactive'),
  (6,  'vankien.hoang@gmail.com',   '$2b$12$KIX06VanKienHoangShopeeVNHashValue0000000000000000006',  'Văn Kiên',   'Hoàng',  '302 Cộng Hòa',         'Phường 13',   'Tân Bình',    'TP. Hồ Chí Minh', '1997-12-30', '2024-03-01 10:10:00', 'Banned'),

  -- Multi-role: Buyer + Seller (7..8)
  (7,  'minhhung.phan@shopeevn.vn', '$2b$12$KIX07MinhHungPhanShopeeVNHashValue0000000000000000007',  'Minh Hùng',  'Phan',   '268 Lý Thường Kiệt',   'Phường 14',   'Quận 10',     'TP. Hồ Chí Minh', '1994-05-14', '2023-01-15 08:00:00', 'Active'),
  (8,  'nguyenhung.dao@shopeevn.vn','$2b$12$KIX08NguyenHungDaoShopeeVNHashValue000000000000000008',  'Nguyên Hưng','Đào',    '72 Nguyễn Thị Minh Khai','Đa Kao',    'Quận 1',      'TP. Hồ Chí Minh', '1996-09-25', '2023-02-10 09:30:00', 'Active'),

  -- Dedicated Sellers (9..12)
  (9,  'quangvinh.do@shopeevn.vn',  '$2b$12$KIX09QuangVinhDoShopeeVNHashValue0000000000000000009',  'Quang Vinh', 'Đỗ',     '19 Nguyễn Hữu Thọ',    'Tân Hưng',    'Quận 7',      'TP. Hồ Chí Minh', '1991-03-08', '2023-04-01 10:00:00', 'Active'),
  (10, 'thuyduong.ngo@shopeevn.vn', '$2b$12$KIX10ThuyDuongNgoShopeeVNHashValue0000000000000000010', 'Thùy Dương', 'Ngô',    '104 Lê Văn Sỹ',        'Phường 11',   'Phú Nhuận',   'TP. Hồ Chí Minh', '1995-10-16', '2023-05-20 13:15:00', 'Active'),
  (11, 'haiyen.ly@shopeevn.vn',     '$2b$12$KIX11HaiYenLyShopeeVNHashValue00000000000000000000011', 'Hải Yến',    'Lý',     '56 Quang Trung',       'Phường 10',   'Gò Vấp',      'TP. Hồ Chí Minh', '1999-01-28', '2024-04-10 15:00:00', 'Active'),
  (12, 'congson.trinh@shopeevn.vn', '$2b$12$KIX12CongSonTrinhShopeeVNHashValue0000000000000000012', 'Công Sơn',   'Trịnh',  '90 Trần Hưng Đạo',     'Phạm Ngũ Lão','Quận 1',      'TP. Hồ Chí Minh', '1988-06-02', '2023-07-01 09:00:00', 'Inactive'),

  -- Shippers (13..17; User 13 is also Buyer)
  (13, 'vantung.nguyen@spx.vn',     '$2b$12$KIX13VanTungNguyenShopeeVNHashValue000000000000000013', 'Văn Tùng',   'Nguyễn', '14 Hoàng Văn Thụ',     'Phường 9',    'Phú Nhuận',   'TP. Hồ Chí Minh', '1993-08-11', '2023-03-01 07:30:00', 'Active'),
  (14, 'hoangphuc.le@spx.vn',       '$2b$12$KIX14HoangPhucLeShopeeVNHashValue00000000000000000014', 'Hoàng Phúc', 'Lê',     '320 Kha Vạn Cân',      'Hiệp Bình Chánh','Thủ Đức',  'TP. Hồ Chí Minh', '1996-11-20', '2023-04-15 07:45:00', 'Active'),
  (15, 'thanhphong.tran@spx.vn',    '$2b$12$KIX15ThanhPhongTranShopeeVNHashValue00000000000000015', 'Thanh Phong','Trần',   '85 Huỳnh Tấn Phát',    'Tân Thuận Đông','Quận 7',    'TP. Hồ Chí Minh', '1990-02-14', '2023-05-05 08:00:00', 'Active'),
  (16, 'ducmanh.pham@spx.vn',       '$2b$12$KIX16DucManhPhamShopeeVNHashValue00000000000000000016', 'Đức Mạnh',   'Phạm',   '212 Xô Viết Nghệ Tĩnh','Phường 21',   'Bình Thạnh',  'TP. Hồ Chí Minh', '1989-09-09', '2023-06-12 08:15:00', 'Active'),
  (17, 'minhquan.vu@spx.vn',        '$2b$12$KIX17MinhQuanVuShopeeVNHashValue00000000000000000017', 'Minh Quân',  'Vũ',     '67 Trường Chinh',      'Phường 12',   'Tân Bình',    'TP. Hồ Chí Minh', '1997-04-04', '2023-08-22 08:30:00', 'Active'),

  -- Administrators (18..22)
  (18, 'minhhieu.admin@shopeevn.vn','$2b$12$KIX18MinhHieuAdminShopeeVNHashValue000000000000000018', 'Minh Hiếu',  'Lê',     '65 Lê Lợi',            'Bến Nghé',    'Quận 1',      'TP. Hồ Chí Minh', '2002-01-15', '2023-01-01 08:00:00', 'Active'),
  (19, 'quanghuy.admin@shopeevn.vn','$2b$12$KIX19QuangHuyAdminShopeeVNHashValue000000000000000019', 'Quang Huy',  'Phạm',   '115 Nguyễn Trãi',      'Bến Thành',   'Quận 1',      'TP. Hồ Chí Minh', '2001-07-19', '2023-01-02 08:00:00', 'Active'),
  (20, 'ngocanh.admin@shopeevn.vn', '$2b$12$KIX20NgocAnhAdminShopeeVNHashValue0000000000000000020', 'Ngọc Ánh',   'Đinh',   '42 Hai Bà Trưng',      'Bến Nghé',    'Quận 1',      'TP. Hồ Chí Minh', '1994-12-01', '2023-01-05 08:00:00', 'Active'),
  (21, 'tuananh.admin@shopeevn.vn', '$2b$12$KIX21TuanAnhAdminShopeeVNHashValue0000000000000000021', 'Tuấn Anh',   'Vương',  '28 Pasteur',           'Nguyễn Thái Bình','Quận 1',  'TP. Hồ Chí Minh', '1992-03-23', '2023-01-10 08:00:00', 'Active'),
  (22, 'thanhbinh.admin@shopeevn.vn','$2b$12$KIX22ThanhBinhAdminShopeeVNHashValue0000000000000022', 'Thanh Bình', 'Tạ',     '99 Cách Mạng Tháng 8', 'Phường 7',    'Quận 3',      'TP. Hồ Chí Minh', '1990-10-10', '2023-02-01 08:00:00', 'Inactive');

-- ---------------------------------------------------------------------
-- 2. BUYER (9 rows: Users 1..8 and multi-role Shipper+Buyer 13)
--    Initialized to Member / 0 points; 03b orders + triggers update them.
--    Note: trg_buyer_ai_create_cart (02b) automatically creates 1 CART per buyer.
-- ---------------------------------------------------------------------
INSERT INTO BUYER (User_ID, Membership_Tier, Reward_Points) VALUES
  (1,  'Member', 0),
  (2,  'Member', 0),
  (3,  'Member', 0),
  (4,  'Member', 0),
  (5,  'Member', 0),
  (6,  'Member', 0),
  (7,  'Member', 0),
  (8,  'Member', 0),
  (13, 'Member', 0);

-- ---------------------------------------------------------------------
-- 3. SELLER (6 rows: Users 7..12; User 12 is Inactive)
-- ---------------------------------------------------------------------
INSERT INTO SELLER (User_ID, Shop_Name, Shop_Description, Activation_Date) VALUES
  (7,  'HungTech Official Store',   'Đại lý ủy quyền điện thoại, máy tính bảng và phụ kiện công nghệ chính hãng tại TP.HCM.', '2023-01-20'),
  (8,  'Saigon Home & Living',      'Thiết bị gia dụng thông minh, đèn LED và nội thất tiện ích cho gia đình Việt.',          '2023-02-15'),
  (9,  'Vinh Audio & Accessories',  'Chuyên tai nghe chống ồn, loa Bluetooth và bàn phím cơ cao cấp bảo hành 24 tháng.',      '2023-04-05'),
  (10, 'Duong Beauty & Fashion',    'Thời trang công sở, phụ kiện cao cấp và túi xách chính hãng phong cách tối giản.',       '2023-05-25'),
  (11, 'Yen Fashion Boutique',      'Cửa hàng thời trang thiết kế trẻ trung, cập nhật xu hướng mới mỗi tuần.',                '2024-04-15'),
  (12, 'Old Books & Vintage Tech',  'Gian hàng đồ công nghệ sưu tầm và phụ kiện cổ điển (tạm ngưng hoạt động).',              '2023-07-05');

-- ---------------------------------------------------------------------
-- 4. SHIPPER (5 rows: Users 13..17)
-- ---------------------------------------------------------------------
INSERT INTO SHIPPER (User_ID, Vehicle_Type, Service_Area) VALUES
  (13, 'Motorbike', 'Quận 1, Quận 3, Phú Nhuận'),
  (14, 'Motorbike', 'TP. Thủ Đức, Bình Thạnh'),
  (15, 'Van',       'Quận 7, Quận 4, Nhà Bè'),
  (16, 'Truck',     'Nội thành TP. Hồ Chí Minh'),
  (17, 'Motorbike', 'Tân Bình, Gò Vấp, Quận 10');

-- ---------------------------------------------------------------------
-- 5. ADMINISTRATOR (5 rows: Users 18..22; User 22 is Inactive)
-- ---------------------------------------------------------------------
INSERT INTO ADMINISTRATOR (User_ID, Security_Level) VALUES
  (18, 5),
  (19, 4),
  (20, 3),
  (21, 2),
  (22, 1);

-- ---------------------------------------------------------------------
-- 6. SELLER_PHONE (8 rows; Vietnamese format ^(0|+84)[0-9]{9}$)
-- ---------------------------------------------------------------------
INSERT INTO SELLER_PHONE (User_ID, Phone_Number) VALUES
  (7,  '0901234567'),
  (7,  '+84909112233'),
  (8,  '0912345678'),
  (9,  '0938456789'),
  (9,  '+84987654321'),
  (10, '0389123456'),
  (11, '0778234567'),
  (12, '+84903556677');

-- ---------------------------------------------------------------------
-- 7. CATEGORY (9 rows, 3-level hierarchy: Level 1 -> Level 2 -> Level 3)
-- ---------------------------------------------------------------------
INSERT INTO CATEGORY (Category_ID, Category_Name, Description, Parent_Category_ID) VALUES
  -- Level 1 (Root categories)
  (1, 'Điện tử & Công nghệ',       'Thiết bị điện tử tiêu dùng, di động và phụ kiện công nghệ', NULL),
  (2, 'Thời trang & Phụ kiện',     'Quần áo, túi xách, kính mát và phụ kiện thời trang',        NULL),
  (3, 'Nhà cửa & Đời sống',        'Đồ dùng gia đình, đèn chiếu sáng và thiết bị gia dụng',     NULL),
  -- Level 2
  (4, 'Điện thoại & Máy tính bảng','Smartphone, tablet và bộ sạc nhanh chính hãng',             1),
  (5, 'Thiết bị âm thanh & Gaming','Tai nghe, loa, bàn phím cơ và phụ kiện máy tính',           1),
  (6, 'Thời trang Nam & Nữ',       'Áo khoác, áo sơ mi, quần jeans và trang phục thường ngày',  2),
  (7, 'Đồ gia dụng thông minh',    'Máy lọc không khí, robot hút bụi và thiết bị nhà thông minh',3),
  -- Level 3 (Leaf categories)
  (8, 'Điện thoại thông minh',     'Flagship và điện thoại 5G chính hãng VN/A',                 4),
  (9, 'Tai nghe không dây',        'Tai nghe True Wireless và chụp tai chống ồn chủ động ANC',  5);

-- ---------------------------------------------------------------------
-- 8. PRODUCT (18 rows; every Category 1..9 has >= 1 product)
-- ---------------------------------------------------------------------
INSERT INTO PRODUCT (
  Product_ID, Product_Name, Unit_Price, Stock_Quantity,
  Description, Avg_Rating, Seller_ID, Category_ID
) VALUES
  -- Seller 7: HungTech Official Store (Active) — flagship tech items
  (1,  'iPhone 15 Pro Max 256GB VN/A',            29990000, 60,  'Chip A17 Pro, khung titan tự nhiên, bảo hành chính hãng 12 tháng Apple Việt Nam.', 0.00, 7,  8),
  (2,  'Samsung Galaxy S24 Ultra 512GB',          27490000, 50,  'Màn hình Dynamic AMOLED 2X 6.8 inch, bút S-Pen tích hợp, camera 200MP.',           0.00, 7,  8),
  (3,  'iPad Air M2 11 inch WiFi 128GB',          16490000, 45,  'Chip Apple M2 mạnh mẽ, hỗ trợ Apple Pencil Pro, màn hình Liquid Retina.',          0.00, 7,  4),
  (4,  'Sạc dự phòng Anker Prime 20000mAh 200W',   2490000, 120, 'Sạc nhanh 2 chiều PD 3.1, màn hình OLED hiển thị công suất thời gian thực.',       0.00, 7,  1),

  -- Seller 8: Saigon Home & Living (Active) — home & smart appliances
  (5,  'Máy lọc không khí Xiaomi Air Purifier 4',  3990000, 80,  'Bộ lọc HEPA 3 lớp lọc bụi mịn PM2.5, kết nối ứng dụng Mi Home, êm ái 32dB.',       0.00, 8,  7),
  (6,  'Robot hút bụi lau nhà Roborock Q Revo',   15900000, 40,  'Trạm sạc tự giặt giẻ bằng nước nóng, lực hút 5500Pa, điều hướng LiDAR 3D.',        0.00, 8,  7),
  (7,  'Đèn bàn học chống cận Panasonic LED',       890000, 150, 'Chỉ số hoàn màu CRI > 95, 5 mức độ sáng cảm ứng, bảo vệ mắt tiêu chuẩn Nhật.',     0.00, 8,  3),

  -- Seller 9: Vinh Audio & Accessories (Active) — audio & gaming gear
  (8,  'Tai nghe Apple AirPods Pro Gen 2 USB-C',   5690000, 90,  'Chip H2, chống ồn chủ động gấp 2 lần, âm thanh không gian cá nhân hóa.',           0.00, 9,  9),
  (9,  'Tai nghe chụp tai Sony WH-1000XM5',        7490000, 55,  '8 micro chống ồn hàng đầu phân khúc, pin 30 giờ, hỗ trợ LDAC Hi-Res Audio.',       0.00, 9,  9),
  (10, 'Bàn phím cơ Keychron K2 Pro QMK/VIA',      2390000, 75,  'Layout 75% không dây Bluetooth 5.1, hotswap switch Gateron, keycap PBT.',          0.00, 9,  5),

  -- Seller 10: Duong Beauty & Fashion (Active) — fashion & accessories
  (11, 'Áo khoác Kaki Unisex Form Rộng',            550000, 140, 'Chất vải kaki cotton thoáng mát, đường may tỉ mỉ, phù hợp đi làm và dạo phố.',     0.00, 10, 6),
  (12, 'Túi xách da công sở Minimalist Tote',      1250000, 85,  'Da microfiber chống thấm, ngăn chống sốc vừa laptop 14 inch, khóa kéo YKK.',       0.00, 10, 2),
  (13, 'Kính mát chống tia UV400 Polarized',        420000, 110, 'Tròng phân cực giảm chói khi lái xe, gọng hợp kim titan siêu nhẹ 18g.',            0.00, 10, 2),

  -- Seller 11: Yen Fashion Boutique (Active, small shop) — Stock-0 & Deletable demos
  (14, 'Áo sơ mi Linen trắng tay dài (Hết hàng)',   380000, 0,   'Chất liệu linen bột tự nhiên mềm mịn. Mẫu demo sản phẩm hết hàng (Stock = 0).',    0.00, 11, 6),
  (15, 'Khăn lụa họa tiết Sài Gòn Limited',         290000, 35,  'Khăn lụa tơ tằm 90x90cm. Mẫu demo sản phẩm CHƯA có đơn/review (xóa được).',        0.00, 11, 2),
  (16, 'Bộ hộp đựng mỹ phẩm Acrylic trong suốt',    310000, 40,  'Nhựa acrylic dày 4mm chống trầy. Mẫu demo sản phẩm CHƯA có đơn/review (xóa được).',0.00, 11, 3),

  -- Seller 12: Old Books & Vintage Tech (Inactive seller) — Auth & Inactive seller demos
  (17, 'Cáp sạc USB-C bện dù cổ điển 2m',           180000, 25,  'Sản phẩm tồn kho cũ của gian hàng Inactive (dùng kiểm thử phân quyền Admin).',     0.00, 12, 1),
  (18, 'Loa Bluetooth Vintage Retro Mini',          650000, 15,  'Thiết kế đài radio cổ điển, pin 8 giờ. Chưa có đơn hàng (Admin có thể xóa).',      0.00, 12, 5);

-- ---------------------------------------------------------------------
-- 9. PRODUCT_IMAGE (22 rows; >= 1 image per product)
-- ---------------------------------------------------------------------
INSERT INTO PRODUCT_IMAGE (Product_ID, Image_URL) VALUES
  (1,  'https://cdn.shopeevn.example/products/p01-iphone15promax-front.jpg'),
  (1,  'https://cdn.shopeevn.example/products/p01-iphone15promax-back.jpg'),
  (2,  'https://cdn.shopeevn.example/products/p02-s24ultra-main.jpg'),
  (2,  'https://cdn.shopeevn.example/products/p02-s24ultra-spen.jpg'),
  (3,  'https://cdn.shopeevn.example/products/p03-ipadair-m2.jpg'),
  (4,  'https://cdn.shopeevn.example/products/p04-anker-prime-200w.jpg'),
  (5,  'https://cdn.shopeevn.example/products/p05-xiaomi-airpurifier4.jpg'),
  (5,  'https://cdn.shopeevn.example/products/p05-xiaomi-filter.jpg'),
  (6,  'https://cdn.shopeevn.example/products/p06-roborock-qrevo.jpg'),
  (7,  'https://cdn.shopeevn.example/products/p07-panasonic-led.jpg'),
  (8,  'https://cdn.shopeevn.example/products/p08-airpods-pro2-usbc.jpg'),
  (8,  'https://cdn.shopeevn.example/products/p08-airpods-case.jpg'),
  (9,  'https://cdn.shopeevn.example/products/p09-sony-wh1000xm5.jpg'),
  (10, 'https://cdn.shopeevn.example/products/p10-keychron-k2pro.jpg'),
  (11, 'https://cdn.shopeevn.example/products/p11-kaki-jacket.jpg'),
  (12, 'https://cdn.shopeevn.example/products/p12-minimalist-tote.jpg'),
  (13, 'https://cdn.shopeevn.example/products/p13-uv400-sunglasses.jpg'),
  (14, 'https://cdn.shopeevn.example/products/p14-linen-shirt.jpg'),
  (15, 'https://cdn.shopeevn.example/products/p15-saigon-silk-scarf.jpg'),
  (16, 'https://cdn.shopeevn.example/products/p16-acrylic-organizer.jpg'),
  (17, 'https://cdn.shopeevn.example/products/p17-braided-usbc.jpg'),
  (18, 'https://cdn.shopeevn.example/products/p18-retro-speaker.jpg');

-- ---------------------------------------------------------------------
-- 10. PROMOTION (7 rows: Active capped/uncapped, Expired, Future)
-- ---------------------------------------------------------------------
INSERT INTO PROMOTION (
  Promotion_ID, Program_Name, Discount_Percentage, Max_Discount_Value, Start_Date, End_Date
) VALUES
  (1, 'SHOPEE SALE 10% (Tối đa 100K)',      10.00,  100000, '2025-01-01', '2026-12-31'),
  (2, 'VOUCHER HỘI VIÊN 5% (Tối đa 500K)',   5.00,  500000, '2025-01-01', '2026-12-31'),
  (3, 'FLASH SALE 50% (Tối đa 50K)',        50.00,   50000, '2025-06-01', '2026-12-31'),
  (4, 'SIÊU SALE CÔNG NGHỆ 15% (Max 1TR)',  15.00, 1000000, '2025-01-01', '2026-12-31'),
  (5, 'TẾT 2024 MEGA SALE 20% (Hết hạn)',   20.00,  300000, '2024-01-15', '2024-02-28'),
  (6, 'BLACK FRIDAY 2025 25% (Hết hạn)',    25.00,  400000, '2025-11-20', '2025-11-30'),
  (7, 'TẾT 2027 EARLY BIRD 12% (Sắp mở)',   12.00,  200000, '2027-01-01', '2027-02-15');

-- ---------------------------------------------------------------------
-- 11. CART (9 rows — 1:1 mandatory participation for every BUYER)
--     Fallback INSERT IGNORE if 03a is ever executed without 02b's
--     trg_buyer_ai_create_cart trigger.
-- ---------------------------------------------------------------------
INSERT IGNORE INTO CART (Buyer_ID) VALUES
  (1), (2), (3), (4), (5), (6), (7), (8), (13);

-- ---------------------------------------------------------------------
-- 12. CONTAINS (10 rows; includes deletable products 15 & 16)
-- ---------------------------------------------------------------------
INSERT INTO CONTAINS (Cart_ID, Product_ID, Quantity) VALUES
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 1),  8,  1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 1),  15, 2),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 2),  4,  1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 2),  10, 1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 3),  11, 2),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 3),  15, 1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 4),  7,  1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 4),  16, 1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 7),  5,  1),
  ((SELECT Cart_ID FROM CART WHERE Buyer_ID = 13), 13, 1);

-- ---------------------------------------------------------------------
-- 13. AUDIT_LOG (22 rows — at least 1 row per USER record, Decision D9)
-- ---------------------------------------------------------------------
INSERT INTO AUDIT_LOG (User_ID, Audit_Date, Action, Reason, Admin_ID) VALUES
  (1,  '2023-03-11 09:00:00', 'KYC_VERIFIED',       'Xác minh thông tin tài khoản người mua hợp lệ',       18),
  (2,  '2023-06-06 10:00:00', 'KYC_VERIFIED',       'Xác minh thông tin tài khoản người mua hợp lệ',       18),
  (3,  '2023-09-19 10:30:00', 'KYC_VERIFIED',       'Xác minh thông tin tài khoản người mua hợp lệ',       18),
  (4,  '2024-01-13 09:15:00', 'KYC_VERIFIED',       'Xác minh thông tin tài khoản người mua hợp lệ',       18),
  (5,  '2024-06-01 14:00:00', 'ACCOUNT_DEACTIVATED','Tài khoản tạm ngưng theo yêu cầu người dùng',         18),
  (6,  '2024-05-15 16:30:00', 'ACCOUNT_BANNED',     'Vi phạm chính sách hoàn tiền và lạm dụng mã giảm giá',18),
  (7,  '2023-01-20 08:30:00', 'SELLER_APPROVED',    'Phê duyệt gian hàng HungTech Official Store',         19),
  (8,  '2023-02-15 09:00:00', 'SELLER_APPROVED',    'Phê duyệt gian hàng Saigon Home & Living',            19),
  (9,  '2023-04-05 10:15:00', 'SELLER_APPROVED',    'Phê duyệt gian hàng Vinh Audio & Accessories',        19),
  (10, '2023-05-25 11:00:00', 'SELLER_APPROVED',    'Phê duyệt gian hàng Duong Beauty & Fashion',          19),
  (11, '2024-04-15 15:30:00', 'SELLER_APPROVED',    'Phê duyệt gian hàng Yen Fashion Boutique',            19),
  (12, '2024-08-01 11:20:00', 'SELLER_SUSPENDED',   'Tạm ngưng hoạt động do gian hàng ngừng kinh doanh',   19),
  (13, '2023-03-02 08:00:00', 'SHIPPER_ONBOARDED',  'Hoàn tất hồ sơ đối tác giao hàng SPX Express',        20),
  (14, '2023-04-16 08:00:00', 'SHIPPER_ONBOARDED',  'Hoàn tất hồ sơ đối tác giao hàng SPX Express',        20),
  (15, '2023-05-06 08:00:00', 'SHIPPER_ONBOARDED',  'Hoàn tất hồ sơ đối tác giao hàng SPX Express',        20),
  (16, '2023-06-13 08:00:00', 'SHIPPER_ONBOARDED',  'Hoàn tất hồ sơ đối tác giao hàng SPX Express',        20),
  (17, '2023-08-23 08:00:00', 'SHIPPER_ONBOARDED',  'Hoàn tất hồ sơ đối tác giao hàng SPX Express',        20),
  (18, '2023-01-11 08:30:00', 'ADMIN_GRANTED',      'Khởi tạo quyền quản trị cấp cao (Level 5)',           21),
  (19, '2023-01-02 08:30:00', 'ADMIN_GRANTED',      'Khởi tạo quyền quản trị vận hành (Level 4)',          18),
  (20, '2023-01-05 08:30:00', 'ADMIN_GRANTED',      'Khởi tạo quyền quản trị giao vận (Level 3)',          18),
  (21, '2023-01-10 08:30:00', 'ADMIN_GRANTED',      'Khởi tạo quyền kiểm duyệt nội dung (Level 2)',        18),
  (22, '2024-01-05 09:00:00', 'ADMIN_DEACTIVATED',  'Thu hồi quyền quản trị viên đã nghỉ việc',            18);

-- ---------------------------------------------------------------------
-- 14. INSPECT (18 rows — at least 1 row per PRODUCT record, Decision D9)
-- ---------------------------------------------------------------------
INSERT INTO INSPECT (Admin_ID, Product_ID) VALUES
  (18, 1),  (18, 2),  (18, 3),  (18, 4),  (18, 5),
  (19, 6),  (19, 7),  (19, 8),  (19, 9),  (19, 10),
  (20, 11), (20, 12), (20, 13), (20, 14),
  (21, 15), (21, 16), (21, 17), (21, 18);
