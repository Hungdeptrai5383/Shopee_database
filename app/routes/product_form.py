"""Screen 3.1 - Product form: Create / Edit / Delete (Hieu, M6).

All inserts, updates, and deletes execute ONLY through:
  * sp_InsertProduct
  * sp_UpdateProduct
  * sp_DeleteProduct

session['acting_user_id'] is passed as p_RequesterID.
Database SIGNAL error messages are flashed verbatim to the UI.
"""
from flask import Blueprint, render_template, request, redirect, url_for, session, flash

import db

bp = Blueprint("product_form", __name__, url_prefix="/products")

MAX_UNIT_PRICE = 999_999_999_999_999   # DECIMAL(15,0)
MAX_INT32 = 2_147_483_647              # MySQL signed INT


def _parse_int(raw, label="Value", max_val=MAX_INT32):
    """Parse an integer form value -> (int_or_None, error_or_None)."""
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


def _safe_next_url(candidate, fallback):
    if candidate and candidate.startswith("/") and not candidate.startswith("//"):
        return candidate
    return fallback


def _load_lookups():
    """Read-only lookups for dropdowns (sellers, 3-level categories, products)."""
    sellers = db.query(
        "SELECT s.User_ID, s.Shop_Name, "
        "       CONCAT(u.First_Name, ' ', u.Last_Name) AS Owner_Name, "
        "       u.Account_Status "
        "FROM SELLER s "
        "JOIN USER u ON u.User_ID = s.User_ID "
        "ORDER BY s.Shop_Name"
    )
    categories = db.query(
        "WITH RECURSIVE cat_tree AS ( "
        "  SELECT Category_ID, Category_Name, Parent_Category_ID, "
        "         0 AS Depth, CAST(Category_Name AS CHAR(500)) AS Full_Path "
        "  FROM CATEGORY "
        "  WHERE Parent_Category_ID IS NULL "
        "  UNION ALL "
        "  SELECT c.Category_ID, c.Category_Name, c.Parent_Category_ID, "
        "         ct.Depth + 1, CONCAT(ct.Full_Path, ' > ', c.Category_Name) "
        "  FROM CATEGORY c "
        "  JOIN cat_tree ct ON c.Parent_Category_ID = ct.Category_ID "
        "  WHERE ct.Depth < 10 "
        ") "
        "SELECT Category_ID, Full_Path FROM cat_tree ORDER BY Full_Path"
    )
    products = db.query(
        "SELECT p.Product_ID, p.Product_Name, s.Shop_Name "
        "FROM PRODUCT p "
        "JOIN SELLER s ON s.User_ID = p.Seller_ID "
        "ORDER BY p.Product_ID"
    )
    return sellers, categories, products


def _load_product(product_id):
    """Read-only load of a single product with seller info and images."""
    product = db.query_one(
        "SELECT p.Product_ID, p.Product_Name, p.Unit_Price, p.Stock_Quantity, "
        "       p.Description, p.Avg_Rating, p.Seller_ID, p.Category_ID, "
        "       s.Shop_Name, CONCAT(u.First_Name, ' ', u.Last_Name) AS Owner_Name, "
        "       u.Account_Status AS Seller_Status "
        "FROM PRODUCT p "
        "JOIN SELLER s ON s.User_ID = p.Seller_ID "
        "JOIN USER u ON u.User_ID = s.User_ID "
        "WHERE p.Product_ID = %s",
        (product_id,),
    )
    if not product:
        return None, []
    images = db.query(
        "SELECT Image_URL FROM PRODUCT_IMAGE WHERE Product_ID = %s ORDER BY Image_URL",
        (product_id,),
    )
    return product, images


@bp.route("/new", methods=["GET", "POST"])
def new():
    acting_user_id = session.get("acting_user_id")
    fields = (
        "Product_Name",
        "Unit_Price",
        "Stock_Quantity",
        "Description",
        "Seller_ID",
        "Category_ID",
        "Image_URL",
    )

    if request.method == "POST":
        form_data = {k: request.form.get(k, "") for k in fields}
        seller_id, e1 = _parse_int(form_data["Seller_ID"], "Seller_ID")
        category_id, e2 = _parse_int(form_data["Category_ID"], "Category_ID")
        unit_price, e3 = _parse_int(form_data["Unit_Price"], "Unit_Price", MAX_UNIT_PRICE)
        stock_qty, e4 = _parse_int(form_data["Stock_Quantity"], "Stock_Quantity")

        errors = [e for e in (e1, e2, e3, e4) if e]
        if errors:
            for msg in errors:
                flash(msg, "danger")
        else:
            try:
                rows = db.call_proc(
                    "sp_InsertProduct",
                    (
                        acting_user_id,
                        seller_id,
                        category_id,
                        form_data["Product_Name"],
                        unit_price,
                        stock_qty,
                        form_data["Description"],
                        form_data["Image_URL"],
                        0,  # OUT p_NewProductID placeholder
                    ),
                )
                new_id = rows[0]["Product_ID"] if rows else None
                flash(
                    f"Product #{new_id} ('{form_data['Product_Name'].strip()}') created successfully.",
                    "success",
                )
                if new_id is not None:
                    return redirect(url_for("product_form.edit", product_id=new_id))
                return redirect(url_for("product_form.new"))
            except db.DBError as err:
                flash(str(err), "danger")

        sellers, categories, products = _load_lookups()
    else:
        sellers, categories, products = _load_lookups()
        default_seller = (
            str(acting_user_id)
            if acting_user_id in {s["User_ID"] for s in sellers}
            else ""
        )
        form_data = {
            "Product_Name": "",
            "Unit_Price": "",
            "Stock_Quantity": "0",
            "Description": "",
            "Seller_ID": default_seller,
            "Category_ID": "",
            "Image_URL": "",
        }

    return render_template(
        "product_form.html",
        mode="new",
        product=None,
        images=[],
        form_data=form_data,
        sellers=sellers,
        categories=categories,
        products=products,
    )


@bp.route("/<int:product_id>/edit", methods=["GET", "POST"])
def edit(product_id):
    acting_user_id = session.get("acting_user_id")
    fields = ("Product_Name", "Unit_Price", "Stock_Quantity", "Description", "Category_ID")

    if request.method == "POST":
        form_data = {k: request.form.get(k, "") for k in fields}
        category_id, e1 = _parse_int(form_data["Category_ID"], "Category_ID")
        unit_price, e2 = _parse_int(form_data["Unit_Price"], "Unit_Price", MAX_UNIT_PRICE)
        stock_qty, e3 = _parse_int(form_data["Stock_Quantity"], "Stock_Quantity")

        errors = [e for e in (e1, e2, e3) if e]
        if errors:
            for msg in errors:
                flash(msg, "danger")
        else:
            try:
                db.call_proc(
                    "sp_UpdateProduct",
                    (
                        acting_user_id,
                        product_id,
                        category_id,
                        form_data["Product_Name"],
                        unit_price,
                        stock_qty,
                        form_data["Description"],
                    ),
                )
                flash(f"Product #{product_id} updated successfully.", "success")
                return redirect(url_for("product_form.edit", product_id=product_id))
            except db.DBError as err:
                flash(str(err), "danger")

        product, images = _load_product(product_id)
        if not product:
            return redirect(url_for("product_form.new"))
    else:
        product, images = _load_product(product_id)
        if not product:
            flash(f"Product_ID {product_id} does not exist.", "danger")
            return redirect(url_for("product_form.new"))

        form_data = {
            "Product_Name": product["Product_Name"],
            "Unit_Price": str(int(product["Unit_Price"])),
            "Stock_Quantity": str(product["Stock_Quantity"]),
            "Description": product["Description"] or "",
            "Category_ID": str(product["Category_ID"]),
        }

    sellers, categories, products = _load_lookups()
    return render_template(
        "product_form.html",
        mode="edit",
        product=product,
        images=images,
        form_data=form_data,
        sellers=sellers,
        categories=categories,
        products=products,
    )


@bp.post("/<int:product_id>/delete")
def delete(product_id):
    acting_user_id = session.get("acting_user_id")
    next_url = request.form.get("next")

    try:
        db.call_proc("sp_DeleteProduct", (acting_user_id, product_id))
        flash(f"Product #{product_id} deleted successfully.", "success")
        return redirect(_safe_next_url(next_url, url_for("product_form.new")))
    except db.DBError as err:
        flash(str(err), "danger")
        return redirect(
            _safe_next_url(next_url, url_for("product_form.edit", product_id=product_id))
        )
