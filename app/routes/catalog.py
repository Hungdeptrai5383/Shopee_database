"""Screen 3.2 - Catalog list (Hung-D, M9).
Search box, category dropdown, price range, sort, paging -> sp_SearchProducts.
Edit opens 3.1 prefilled; Delete asks confirmation and shows the blocked-delete message.
"""

from flask import (Blueprint, render_template, request, redirect, url_for, session, flash)

import db

bp = Blueprint("catalog", __name__, url_prefix="/products")


@bp.route("", methods=["GET"])
def list_products():
    """
    Screen 3.2: Product Catalog List (Gọi sp_SearchProducts).
    """
    page = request.args.get("page", 1, type=int)
    page_size = 10
    page = max(page, 1)

    keyword = request.args.get("keyword", "").strip() or None
    category_id = request.args.get("category_id", type=int)
    min_price = request.args.get("min_price", type=int)
    max_price = request.args.get("max_price", type=int)
    in_stock = 1 if request.args.get("in_stock") == "1" else 0
    sort_by = request.args.get("sort_by", "newest")

    if (
        min_price is not None
        and max_price is not None
        and min_price > max_price
    ):
        raise db.DBError(
            "Minimum price cannot exceed maximum price."
        )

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

    return render_template(
        "catalog.html",
        products=products,
        page=page,
        keyword=keyword,
        category_id=category_id,
        min_price=min_price,
        max_price=max_price,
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

    if product_id is None:
        raise db.DBError("Product_ID is required.")

    if not requester_id:
        raise db.DBError(
            "Unauthorized: Please select an Acting User "
            "from the top navbar dropdown first."
        )

    # Gọi Stored Procedure sp_DeleteProduct (the only way the app deletes data)
    db.call_proc("sp_DeleteProduct", [requester_id, product_id])

    flash(
        f"Product #{product_id} was successfully deleted.",
        "success"
    )

    return redirect(url_for("catalog.list_products"))
