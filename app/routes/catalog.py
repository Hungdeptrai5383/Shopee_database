"""Screen 3.2 - Catalog list (Hung-D, M9).
Search box, category dropdown, price range, sort, paging -> sp_SearchProducts.
Edit opens 3.1 prefilled; Delete asks confirmation and shows the blocked-delete message.
"""

from urllib.parse import urlparse
from flask import (Blueprint, render_template, request, redirect, url_for, session, flash)

import db

bp = Blueprint("catalog", __name__, url_prefix="/products")

MAX_UNIT_PRICE = 999_999_999_999_999   # DECIMAL(15,0)
MAX_INT32 = 2_147_483_647              # MySQL signed INT


def _parse_optional_int(raw, label, max_val=MAX_INT32):
    """Parse an optional query integer -> (int_or_None, error_or_None)."""
    text = (raw or "").strip()
    if not text:
        return None, None
    try:
        val = int(text)
    except ValueError:
        return None, f"{label} must be a valid integer (received '{text}')."
    if max_val is not None and abs(val) > max_val:
        return None, f"{label} is out of allowed numeric range (received '{text}')."
    return val, None


def _safe_back_url(referrer, fallback):
    if not referrer:
        return fallback
    ref = urlparse(referrer)
    cur = urlparse(request.url)
    if ref.netloc and ref.netloc != cur.netloc:
        return fallback
    return referrer


@bp.route("", methods=["GET"])
def list_products():
    """
    Screen 3.2: Product Catalog List (Gọi sp_SearchProducts).
    """
    page_raw = request.args.get("page", "")
    page_val, page_err = _parse_optional_int(page_raw, "Page")
    page = max(page_val, 1) if page_val is not None else 1
    page_size = 10

    keyword = request.args.get("keyword", "").strip() or None
    category_raw = request.args.get("category_id", "")
    min_price_raw = request.args.get("min_price", "")
    max_price_raw = request.args.get("max_price", "")

    category_id, cat_err = _parse_optional_int(category_raw, "Category")
    min_price, min_err = _parse_optional_int(min_price_raw, "Minimum price", MAX_UNIT_PRICE)
    max_price, max_err = _parse_optional_int(max_price_raw, "Maximum price", MAX_UNIT_PRICE)
    in_stock = 1 if request.args.get("in_stock") == "1" else 0
    sort_by = request.args.get("sort_by", "newest")

    try:
        categories = db.query(
            "WITH RECURSIVE CategoryTree AS ("
            "  SELECT Category_ID, Category_Name, Parent_Category_ID, "
            "         0 AS Depth, CAST(LPAD(Category_ID, 10, '0') AS CHAR(255)) AS Sort_Path "
            "  FROM CATEGORY "
            "  WHERE Parent_Category_ID IS NULL "
            "  UNION ALL "
            "  SELECT c.Category_ID, c.Category_Name, c.Parent_Category_ID, "
            "         ct.Depth + 1, CONCAT(ct.Sort_Path, '.', LPAD(c.Category_ID, 10, '0')) "
            "  FROM CATEGORY c "
            "  JOIN CategoryTree ct ON c.Parent_Category_ID = ct.Category_ID "
            "  WHERE ct.Depth < 10 "
            ") "
            "SELECT Category_ID, Category_Name, Depth "
            "FROM CategoryTree "
            "ORDER BY Sort_Path"
        )
    except db.DBError as err:
        flash(str(err), "danger")
        categories = []

    products = []
    parse_errors = [e for e in (page_err, cat_err, min_err, max_err) if e]
    if parse_errors:
        for msg in parse_errors:
            flash(msg, "danger")
    else:
        try:
            # Let sp_SearchProducts validate price bounds (e.g. min > max, negative)
            # and surface its exact SIGNAL message verbatim in the UI.
            products = db.call_proc(
                "sp_SearchProducts",
                [
                    keyword,
                    category_id,
                    min_price,
                    max_price,
                    in_stock,
                    sort_by,
                    page,
                    page_size
                ]
            )
        except db.DBError as err:
            flash(str(err), "danger")
            products = []

    return render_template(
        "catalog.html",
        products=products,
        page=page,
        keyword=keyword,
        category_id=category_id,
        min_price=min_price,
        max_price=max_price,
        min_price_input=min_price_raw.strip(),
        max_price_input=max_price_raw.strip(),
        in_stock=in_stock,
        sort_by=sort_by,
        categories=categories,
        page_size=page_size
    )


@bp.route("/delete", methods=["POST"])
def delete_product():
    """
    Screen 3.2: Delete product (Gọi sp_DeleteProduct).
    """
    product_id = request.form.get("product_id", type=int)
    requester_id = session.get("acting_user_id")
    back_url = _safe_back_url(request.referrer, url_for("catalog.list_products"))

    if product_id is None:
        flash("Product_ID is required.", "danger")
        return redirect(back_url)

    try:
        # Gọi Stored Procedure sp_DeleteProduct (the only way the app deletes data)
        db.call_proc("sp_DeleteProduct", [requester_id, product_id])
        flash(
            f"Product #{product_id} was successfully deleted.",
            "success"
        )
    except db.DBError as err:
        flash(str(err), "danger")

    return redirect(back_url)


@bp.route("/shop/<int:seller_id>", methods=["GET"])
def shop_detail(seller_id):
    """Shop storefront page: seller profile + all products from this seller."""
    shop = db.query_one(
        "SELECT s.User_ID AS Seller_ID, s.Shop_Name, s.Shop_Description, s.Activation_Date, "
        "       CONCAT(u.First_Name, ' ', u.Last_Name) AS Owner_Name, "
        "       u.Email, u.City, u.Account_Status AS Seller_Status "
        "FROM SELLER s "
        "JOIN USER u ON u.User_ID = s.User_ID "
        "WHERE s.User_ID = %s",
        (seller_id,),
    )
    if not shop:
        flash(f"Seller #{seller_id} does not exist.", "danger")
        return redirect(url_for("catalog.list_products"))

    phones = db.query(
        "SELECT Phone_Number FROM SELLER_PHONE WHERE User_ID = %s ORDER BY Phone_Number",
        (seller_id,),
    )
    products = db.query(
        "SELECT p.Product_ID, p.Product_Name, p.Unit_Price, p.Stock_Quantity, "
        "       p.Avg_Rating, p.Description, c.Category_Name "
        "FROM PRODUCT p "
        "JOIN CATEGORY c ON c.Category_ID = p.Category_ID "
        "WHERE p.Seller_ID = %s "
        "ORDER BY p.Product_ID DESC",
        (seller_id,),
    )
    return render_template(
        "shop.html",
        shop=shop,
        phones=[row["Phone_Number"] for row in phones],
        products=products,
    )
