"""Flask entry point. Run from the repo root:  python app/app.py"""
from urllib.parse import urlparse
from flask import Flask, render_template, request, redirect, session, flash, url_for, jsonify

import db
from config import SECRET_KEY
from routes.product_form import bp as product_form_bp   # screen 3.1 (Hieu)
from routes.catalog import bp as catalog_bp             # screen 3.2 (Hung-D)
from routes.analytics import bp as analytics_bp         # screen 3.3 (Hung-D)


def _safe_redirect_target(referrer, fallback):
    """Return a safe same-origin redirect URL, avoiding GET self-redirect loops."""
    if not referrer:
        return fallback
    ref = urlparse(referrer)
    cur = urlparse(request.url)
    if ref.netloc and ref.netloc != cur.netloc:
        return fallback
    if request.method == "GET" and ref.path == cur.path and ref.query == cur.query:
        return fallback
    return referrer


def create_app():
    app = Flask(__name__)
    app.secret_key = SECRET_KEY
    for bp in (product_form_bp, catalog_bp, analytics_bp):
        app.register_blueprint(bp)

    @app.context_processor
    def inject_acting_user():
        """Acting-user dropdown (decision D5): supplies p_RequesterID to 2.1 procedures."""
        try:
            users = db.query(
                "SELECT u.User_ID, CONCAT(u.First_Name,' ',u.Last_Name) AS Name, "
                "u.Account_Status, "
                "CONCAT_WS('/', IF(s.User_ID IS NULL, NULL, 'Seller'), "
                "              IF(a.User_ID IS NULL, NULL, 'Admin')) AS Roles "
                "FROM USER u "
                "LEFT JOIN SELLER s ON s.User_ID = u.User_ID "
                "LEFT JOIN ADMINISTRATOR a ON a.User_ID = u.User_ID "
                "WHERE s.User_ID IS NOT NULL OR a.User_ID IS NOT NULL ORDER BY Name")
        except db.DBError:
            users = []
        return dict(acting_users=users, acting_user_id=session.get("acting_user_id"))

    @app.route("/")
    def index():
        return render_template("index.html")

    @app.route("/health")
    def health():
        """Proof that the app is connected to the live database (required for app points)."""
        try:
            info = db.query_one(
                "SELECT DATABASE() AS db, VERSION() AS version, "
                "(SELECT COUNT(*) FROM information_schema.tables "
                " WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE') AS tables_count")
            return jsonify(connected=True, **info)
        except db.DBError as err:
            return jsonify(connected=False, error=str(err)), 503

    @app.post("/set-user")
    def set_user():
        uid = request.form.get("user_id", type=int)
        session["acting_user_id"] = uid
        return redirect(_safe_redirect_target(request.referrer, url_for("index")))

    @app.errorhandler(db.DBError)
    def handle_db_error(err):
        flash(str(err), "danger")          # database message, verbatim
        home = url_for("index")
        if request.method == "GET" and request.path == home:
            return render_template("index.html"), 500
        return redirect(_safe_redirect_target(request.referrer, home))

    return app


if __name__ == "__main__":
    create_app().run(debug=True)
