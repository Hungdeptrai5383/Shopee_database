# Shopee Vietnam Marketplace: Database Systems, Assignment 2 (Group 7)

HCMUT, Database Systems. DBMS: **MySQL 8.0.16+** (CHECK constraints are only enforced from 8.0.16). App: Flask + Bootstrap.

## Run it in 3 commands

Requirements: MySQL 8.0.16+ running locally, the `mysql` command-line client on your PATH, Python 3.10+.

```bash
cp .env.example .env                 # 1. then edit DB_USER / DB_PASSWORD
./scripts/run_all.sh                 # 2. rebuilds the database from scratch (01 -> 04)
pip install -r app/requirements.txt && python app/app.py   # 3. app at http://127.0.0.1:5000
```

Proof the app is connected to the live database: open <http://127.0.0.1:5000/health>. It returns the database name, MySQL version and table count (19 expected).
`./scripts/run_all.sh --no-demo` skips `04_demo_test_cases.sql`.

## Repository layout

```
sql/
  01_create_tables.sql        19 tables, hand-written (Hung-P)
  02_programmability.sql      BUILT from parts/02*  (do not edit by hand)
  03_insert_data.sql          BUILT from parts/03*  (do not edit by hand)
  04_demo_test_cases.sql      hand-written live-demo script (Huy)
  parts/                      one file per owner, so nobody edits the same file
app/
  app.py  db.py  config.py    Flask entry, DB helper (call_proc / call_fn), settings
  routes/  templates/         screens 3.1, 3.2, 3.3
scripts/
  build_sql.sh                concatenates parts/ into 02 and 03
  run_all.sh                  build + drop/recreate the database through the mysql client
```

## Who owns what

| File | Owner | Plan item |
|---|---|---|
| `sql/01_create_tables.sql` | Hung-P | M1 |
| `sql/parts/02a_product_crud.sql` | Hieu | M4 (2.1) |
| `sql/parts/02b_triggers_order_derived.sql` | Hung-P | M2 (2.2.2) |
| `sql/parts/02c_trigger_inventory.sql` | Hung-D | M7 (2.2.1) |
| `sql/parts/02d_retrieval_procs.sql` | Hung-D (search) + Huy (top shops) | M8, M11 (2.3) |
| `sql/parts/02e_functions.sql` | Huy | M12, M13 (2.4) |
| `sql/parts/02f_trigger_review.sql` | Hieu | M17 + verified-review rule |
| `sql/parts/03a_catalog_data.sql` | Hieu | M5 |
| `sql/parts/03b_order_data.sql` | Huy | M14 |
| `sql/04_demo_test_cases.sql` | Huy | M15 |
| `app/db.py`, `app/app.py`, scripts | Hung-P | M3 |
| `app/routes/product_form.py` | Hieu | M6 (3.1) |
| `app/routes/catalog.py`, `analytics.py` | Hung-D | M9, M10 (3.2, 3.3) |

## Working rules

- **Edit only your own part file.** Run `./scripts/build_sql.sh` (or `run_all.sh`) and **commit the rebuilt `02_` and `03_` files too**, so a fresh clone is complete.
- Every `parts/*.sql` file that uses `DELIMITER $$` must end with `DELIMITER ;`.
- Errors: `SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '<Field> <rule> (received <value>)'`. No generic messages.
- The app writes data **only** through `sp_InsertProduct`, `sp_UpdateProduct`, `sp_DeleteProduct`. Functions are called with `SELECT`, never `CALL`.
- Scripts must stay re-runnable (`DROP ... IF EXISTS` header) and run with no errors from a clean database.

## Git conventions

- `main` is always runnable. Work on `feat/<name>-<task>` (e.g. `feat/hung-p-m2-triggers`) and open a pull request.
- Commit messages start with the plan ID: `M2: add trg_orders_bu_derive`.
- Any change to a procedure/function signature is announced to the team the same day.
- Cross-review pairs: Hung-P reviews Hieu's M4. Hieu reviews Hung-D's M7 and M8. Hung-D reviews Huy's M11-M13. Huy reviews Hung-P's M1 and M2.
