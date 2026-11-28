"""Screen 3.2 - Catalog list (Hung-D, M9).
Search box, category dropdown, price range, sort, paging -> sp_SearchProducts.
Edit opens 3.1 prefilled; Delete asks confirmation and shows the blocked-delete message.
"""
from flask import Blueprint, render_template

bp = Blueprint("catalog", __name__, url_prefix="/catalog")


@bp.route("/")
def list_products():
    # TODO: rows = db.call_proc("sp_SearchProducts", (keyword, category, min, max, in_stock, sort, page, size))
    return render_template("catalog.html")
