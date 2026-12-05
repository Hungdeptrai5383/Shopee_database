"""Screen 3.3 - Analytics (Hung-D UI, Huy SQL, M10).
Panels: top shops (sp_GetTopSellingShops), buyer tier (stored vs fn_CalculateBuyerTier),
product net revenue (fn_CalculateProductNetRevenue). Validate dates and thresholds.
"""

from datetime import datetime
from flask import (
    Blueprint,
    render_template,
    request,
    flash
)

import db


bp = Blueprint("analytics", __name__, url_prefix="/analytics")

MAX_REVENUE = 999_999_999_999_999   # DECIMAL(15,0)
MAX_INT32 = 2_147_483_647           # MySQL signed INT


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


def _parse_optional_date(raw, label):
    """Parse an optional YYYY-MM-DD query date -> (str_or_None, error_or_None)."""
    text = (raw or "").strip()
    if not text:
        return None, None
    try:
        datetime.strptime(text, "%Y-%m-%d")
    except ValueError:
        return None, f"{label} must be a valid date in YYYY-MM-DD format (received '{text}')."
    return text, None


@bp.route("", methods=["GET"])
def dashboard():
    """
    Screen 3.3: Performance & Sales Analytics Dashboard.
    """

    # -----------------------------------------------------------------
    # PANEL 1: Top Performing Shops (Gọi sp_GetTopSellingShops)
    # -----------------------------------------------------------------
    from_date_raw = request.args.get("from_date", "2026-01-01")
    to_date_raw = request.args.get("to_date", "2026-12-31")
    min_revenue_raw = request.args.get("min_revenue", "0")
    min_orders_raw = request.args.get("min_orders", "0")
    top_n_raw = request.args.get("top_n", "5")

    from_date, e_from = _parse_optional_date(from_date_raw, "From date")
    to_date, e_to = _parse_optional_date(to_date_raw, "To date")
    min_revenue, e_rev = _parse_optional_int(min_revenue_raw, "Minimum revenue", MAX_REVENUE)
    min_orders, e_ord = _parse_optional_int(min_orders_raw, "Minimum orders")
    top_n, e_topn = _parse_optional_int(top_n_raw, "Number of shops")

    top_shops = []
    panel1_errors = [e for e in (e_from, e_to, e_rev, e_ord, e_topn) if e]
    if panel1_errors:
        for msg in panel1_errors:
            flash(msg, "danger")
    else:
        try:
            top_shops = db.call_proc(
                "sp_GetTopSellingShops",
                [from_date, to_date, min_revenue, min_orders, top_n]
            )
        except db.DBError as err:
            # show the database's own validation message instead of hiding it
            flash(str(err), "danger")
            top_shops = []

    # -----------------------------------------------------------------
    # PANEL 2: Buyer Tier Comparison (Gọi fn_CalculateBuyerTier)
    # -----------------------------------------------------------------
    buyer_id_raw = request.args.get("buyer_id", "")
    buyer_id, e_buyer = _parse_optional_int(buyer_id_raw, "Buyer ID")
    buyer_tier_info = None

    if e_buyer:
        flash(e_buyer, "danger")
    elif buyer_id is not None:
        try:
            calculated_tier = db.call_fn("fn_CalculateBuyerTier", [buyer_id])
            stored = db.query_one(
                "SELECT Membership_Tier FROM BUYER WHERE User_ID = %s",
                [buyer_id]
            )

            if stored:
                buyer_tier_info = {
                    "buyer_id": buyer_id,
                    "stored_tier": stored.get("Membership_Tier", "N/A"),
                    "calculated_tier": calculated_tier
                }
        except db.DBError as err:
            flash(str(err), "danger")

    # -----------------------------------------------------------------
    # PANEL 3: Product Net Revenue (Gọi fn_CalculateProductNetRevenue)
    # -----------------------------------------------------------------
    net_prod_id_raw = request.args.get("net_prod_id", "")
    net_year_raw = request.args.get("net_year", "2026")
    net_prod_id, e_prod = _parse_optional_int(net_prod_id_raw, "Product ID")
    net_year, e_year = _parse_optional_int(net_year_raw, "Year")

    net_revenue = None
    panel3_errors = [e for e in (e_prod, e_year) if e]
    if panel3_errors:
        for msg in panel3_errors:
            flash(msg, "danger")
    elif net_prod_id is not None:
        try:
            net_revenue = db.call_fn(
                "fn_CalculateProductNetRevenue",
                [net_prod_id, net_year]
            )
        except db.DBError as err:
            flash(str(err), "danger")

    try:
        buyers = db.query(
            "SELECT b.User_ID, CONCAT(u.First_Name, ' ', u.Last_Name) AS Buyer_Name "
            "FROM BUYER b JOIN USER u ON u.User_ID = b.User_ID "
            "ORDER BY u.First_Name, u.Last_Name, b.User_ID"
        )
        products = db.query(
            "SELECT Product_ID, Product_Name FROM PRODUCT ORDER BY Product_Name, Product_ID"
        )
    except db.DBError as err:
        flash(str(err), "danger")
        buyers = []
        products = []

    # -----------------------------------------------------------------
    # Render Analytics Dashboard
    # -----------------------------------------------------------------
    return render_template(
        "analytics.html",
        top_shops=top_shops,
        buyer_tier_info=buyer_tier_info,
        net_revenue=net_revenue,
        buyers=buyers,
        products=products,
        from_date_input=from_date_raw.strip(),
        to_date_input=to_date_raw.strip(),
        min_revenue_input=min_revenue_raw.strip(),
        min_orders_input=min_orders_raw.strip(),
        top_n_input=top_n_raw.strip(),
        buyer_id=buyer_id,
        buyer_id_input=buyer_id_raw.strip(),
        net_prod_id=net_prod_id,
        net_prod_id_input=net_prod_id_raw.strip(),
        net_year=net_year,
        net_year_input=net_year_raw.strip()
    )
