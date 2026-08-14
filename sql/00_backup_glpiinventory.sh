#!/usr/bin/env bash
# =============================================================================
# Back up the glpiinventory plugin tables BEFORE dropping them (Path B).
#
# Dumps all glpi_plugin_glpiinventory_* tables to a single .sql file so the
# real data -- notably glpi_plugin_glpiinventory_inventorycomputerstats
# (~8760 rows of computer stats), _configs, and _agentmodules -- can be
# restored or queried later if ever needed. Run this before
# sql/02_cleanup_glpiinventory.sql.
#
# Usage:
#   DB=cmdb ./sql/00_backup_glpiinventory.sh
#   DB=cmdb DB_USER=glpi DB_HOST=127.0.0.1 ./sql/00_backup_glpiinventory.sh
#
# Reads the MySQL password from the MYSQL_PWD env var if set, otherwise mysql
# prompts / uses ~/.my.cnf as usual.
# =============================================================================
set -euo pipefail

DB="${DB:-cmdb}"
DB_USER="${DB_USER:-root}"
DB_HOST="${DB_HOST:-localhost}"
OUT="glpiinventory-tables-backup-$(date +%Y%m%d-%H%M%S).sql"

mysql_args=(-h "$DB_HOST" -u "$DB_USER" "$DB")

# Discover the exact set of tables (count may differ from 32 on other installs).
mapfile -t TABLES < <(
  mysql "${mysql_args[@]}" -N -B -e \
    "SELECT table_name
       FROM information_schema.tables
      WHERE table_schema = '${DB}'
        AND table_name LIKE 'glpi\\_plugin\\_glpiinventory\\_%'
      ORDER BY table_name;"
)

if [[ ${#TABLES[@]} -eq 0 ]]; then
  echo "No glpi_plugin_glpiinventory_* tables found in '${DB}'. Nothing to back up."
  exit 0
fi

echo "Backing up ${#TABLES[@]} table(s) from '${DB}' to ${OUT} ..."
mysqldump -h "$DB_HOST" -u "$DB_USER" --single-transaction --quick \
  "$DB" "${TABLES[@]}" > "$OUT"

echo "Done: ${OUT} ($(du -h "$OUT" | cut -f1))"
echo "Restore later (if ever needed) with:  mysql ${DB} < ${OUT}"
