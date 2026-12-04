
#!/usr/bin/env bash

# Rebuilds the whole database from scratch: 01 -> 02 -> 03 -> 04.
# Uses the mysql CLIENT (not Python) because the scripts use DELIMITER.
# Usage: ./scripts/run_all.sh [--no-demo]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -f "$ROOT/.env" ]; then
    set -a
    . "$ROOT/.env"
    set +a
fi

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-3306}"
DB_USER="${DB_USER:-root}"
DB_NAME="${DB_NAME:-shopee_vn}"

export MYSQL_PWD="${DB_PASSWORD:-}"

MYSQL=(
    mysql
    -h "$DB_HOST"
    -P "$DB_PORT"
    -u "$DB_USER"
    --default-character-set=utf8mb4
    "$DB_NAME"
)

"$ROOT/scripts/build_sql.sh"

for f in 01_create_tables 02_programmability 03_insert_data; do
    echo ">> running sql/$f.sql"

    "${MYSQL[@]}" < "$ROOT/sql/$f.sql"
done

if [ "${1:-}" != "--no-demo" ]; then
    echo ">> running sql/04_demo_test_cases.sql"

    "${MYSQL[@]}" < "$ROOT/sql/04_demo_test_cases.sql"
fi
echo "Database rebuilt OK"
