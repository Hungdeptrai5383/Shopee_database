"""Screen 3.1 - Product form: Create / Edit / Delete (Hieu, M6).
Insert/update/delete ONLY through sp_InsertProduct / sp_UpdateProduct / sp_DeleteProduct.
Pass session['acting_user_id'] as p_RequesterID. Show server errors verbatim.
"""
from flask import Blueprint, render_template

bp = Blueprint("product_form", __name__, url_prefix="/products")


@bp.route("/new")
def new():
    # TODO: GET form / POST -> db.call_proc("sp_InsertProduct", (...))
    return render_template("product_form.html", mode="new")


@bp.route("/<int:product_id>/edit")
def edit(product_id):
    # TODO: load by ID; POST -> db.call_proc("sp_UpdateProduct", (...))
    return render_template("product_form.html", mode="edit", product_id=product_id)

# TODO: POST /products/<id>/delete -> db.call_proc("sp_DeleteProduct", (requester, id))
