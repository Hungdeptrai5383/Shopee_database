"""DB helper (M3, Hung-P).

* call_proc / call_fn are THE way the app talks to stored programs.
* Database error text (SIGNAL MESSAGE_TEXT) is passed to the UI verbatim.
* query() is for READ-ONLY lookups (dropdowns, health check). All
  insert/update/delete must go through the 2.1 procedures.
"""
import mysql.connector
from mysql.connector import Error
from config import DB_CONFIG


class DBError(Exception):
    """Carries the database's own message, unchanged, for display in the UI."""


def get_conn():
    try:
        return mysql.connector.connect(**DB_CONFIG)
    except Error as e:
        raise DBError(f"Cannot connect to database: {e.msg}") from e


def call_proc(name, args=()):
    """CALL a stored procedure. Returns all result-set rows as a list of dicts."""
    conn = get_conn()
    try:
        cur = conn.cursor(dictionary=True)
        cur.callproc(name, list(args))
        rows = []
        for rs in cur.stored_results():
            rows.extend(rs.fetchall())
        conn.commit()
        return rows
    except Error as e:
        conn.rollback()
        raise DBError(e.msg) from e
    finally:
        conn.close()


def call_fn(name, args=()):
    """Call a stored function with SELECT (never CALL). Returns the value."""
    placeholders = ", ".join(["%s"] * len(args))
    return query_one(f"SELECT {name}({placeholders}) AS result", tuple(args))["result"]


def query(sql, params=()):
    conn = get_conn()
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        return cur.fetchall()
    except Error as e:
        raise DBError(e.msg) from e
    finally:
        conn.close()


def query_one(sql, params=()):
    rows = query(sql, params)
    return rows[0] if rows else None
