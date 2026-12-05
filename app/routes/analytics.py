"""Screen 3.3 - Analytics (Hung-D UI, Huy SQL, M10).
Panels: top shops (sp_GetTopSellingShops), buyer tier (stored vs fn_CalculateBuyerTier),
product net revenue (fn_CalculateProductNetRevenue). Validate dates and thresholds.
"""

from flask import (
    Blueprint,
    render_template,
    request,
    flash
)

import db


bp = Blueprint("analytics", __name__, url_prefix="/analytics")


@bp.route("", methods=["GET"])
def dashboard():
    """
    Screen 3.3: Performance & Sales Analytics Dashboard.
    """

    # -----------------------------------------------------------------
    # PANEL 1: Top Performing Shops (Gọi sp_GetTopSellingShops)
    # -----------------------------------------------------------------
    from_date = request.args.get("from_date", "2026-01-01") or None
    to_date = request.args.get("to_date", "2026-12-31") or None
    min_revenue = request.args.get("min_revenue", 0, type=float)
    min_orders = request.args.get("min_orders", 0, type=int)
    top_n = request.args.get("top_n", 5, type=int)

    top_shops = []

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
    buyer_id = request.args.get("buyer_id", type=int)
    buyer_tier_info = None

    if buyer_id is not None:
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


    # -----------------------------------------------------------------
    # PANEL 3: Product Net Revenue (Gọi fn_CalculateProductNetRevenue)
    # -----------------------------------------------------------------
    net_prod_id = request.args.get("net_prod_id", type=int)
    net_year = request.args.get("net_year", 2026, type=int)

    net_revenue = None

    if net_prod_id is not None:
        net_revenue = db.call_fn(
            "fn_CalculateProductNetRevenue",
            [net_prod_id, net_year]
        )

    buyers = db.query(
        "SELECT b.User_ID, CONCAT(u.First_Name, ' ', u.Last_Name) AS Buyer_Name "
        "FROM BUYER b JOIN USER u ON u.User_ID = b.User_ID "
        "ORDER BY u.First_Name, u.Last_Name, b.User_ID"
    )
    products = db.query(
        "SELECT Product_ID, Product_Name FROM PRODUCT ORDER BY Product_Name, Product_ID"
    )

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
        buyer_id=buyer_id,
        net_prod_id=net_prod_id,
        net_year=net_year
    )
