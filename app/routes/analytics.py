"""Screen 3.3 - Analytics (Hung-D UI, Huy SQL, M10).
Panels: top shops (sp_GetTopSellingShops), buyer tier (stored vs fn_CalculateBuyerTier),
product net revenue (fn_CalculateProductNetRevenue). Validate dates and thresholds.
"""
from flask import Blueprint, render_template

bp = Blueprint("analytics", __name__, url_prefix="/analytics")


@bp.route("/")
def dashboard():
    # TODO: db.call_proc("sp_GetTopSellingShops", (...)); db.call_fn("fn_CalculateBuyerTier", (id,))
    return render_template("analytics.html")
