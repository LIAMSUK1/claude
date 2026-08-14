# Fixing `Unable to load plugin "glpiinventory" information.` (GLPI 11)

## Symptom

Every boot and every `bin/console` invocation logs:

```
glpi.WARNING:   *** User Warning: Unable to load plugin "glpiinventory" information. at Plugin.php line 882
  Backtrace :
  ./src/Plugin.php:882
  ./src/Plugin.php:751                               Plugin->checkPluginState()
  ...ener/PostBootListener/CheckPluginsStates.php:67 Plugin->checkStates()
  ...
```

The same warning also appears when you run `bin/console glpi:plugin:deactivate glpiinventory`
(the `DeactivateCommand` calls `checkPluginState()` too), so the deactivate command **does not**
clear it.

## Root cause

This is **not** a broken GLPI install — it is a stale plugin registration.

1. In GLPI 11 the `glpi_plugins.state` values are:

   | value | constant         | meaning                    |
   |------:|------------------|----------------------------|
   |    -1 | `UNKNOWN`        |                            |
   |     0 | `ANEW`           | newly discovered on disk   |
   |     1 | `ACTIVATED`      | installed **and** active   |
   |     2 | `NOTINSTALLED`   | present on disk, not installed |
   |     3 | `TOBECONFIGURED` |                            |
   |     4 | `NOTACTIVATED`   | installed, disabled        |
   |     5 | `TOBECLEANED`    | files gone, DB row pending cleanup |
   |     6 | `NOTUPDATED`     | files newer than DB schema |
   |     7 | `REPLACED`       | superseded by a renamed plugin |

   Your row is `state = 1` → **ACTIVATED**. GLPI believes glpiinventory is an active plugin.

2. On boot, `CheckPluginsStates` → `Plugin::checkStates()` → `checkPluginState('glpiinventory')`
   tries to read the plugin's `setup.php` via `getPluginInformation()`. That returns `[]`
   (empty), so `$is_loadable` is `false`. The relevant branch in `checkPluginState()` is:

   ```php
   if (!$is_loadable) {
       trigger_error(
           sprintf('Unable to load plugin "%s" information.', $plugin_key),
           E_USER_WARNING
       );
       // Plugin is known but we are unable to load information, we ignore it
       return;
   }
   ```

   Because the plugin is **known** (a `glpi_plugins` row exists) but **not loadable**
   (files missing/unreadable/unparsable), GLPI logs the warning and returns **without touching
   the database**. Nothing self-heals, so the warning repeats forever.

3. Why is it not loadable? The DB says version **1.4.0**. That release targets **GLPI 10.0.x**.
   The current plugin (1.6.9) declares:

   ```php
   'PLUGIN_GLPI_INVENTORY_GLPI_MIN_VERSION' => '11.0.2',  // inclusive
   'PLUGIN_GLPI_INVENTORY_GLPI_MAX_VERSION' => '11.0.99', // exclusive
   ```

   Your stack is **GLPI 11** (the backtrace goes through `src/Glpi/Kernel/Kernel.php` and the
   Symfony `EventDispatcher` / `PostBootListener`, which only exist in GLPI 11). So the old 1.4.0
   files were almost certainly removed (or left unreadable) during the 10 → 11 upgrade, but the
   `glpi_plugins` row and the plugin's tables were left behind.

The database evidence matches this exactly:

- `glpi_plugins` still has `directory = glpiinventory`, `version = 1.4.0`, `state = 1`.
- 32 `glpi_plugin_glpiinventory_*` tables still exist.
- `glpi_plugin_glpiinventory_configsecurities` (SNMP credentials) is **missing** — the schema is
  partial, consistent with an aborted/removed install rather than a healthy one.

## Confirm the diagnosis (read-only)

On the GLPI server, from the GLPI root (adjust the path to your install):

```bash
# Files present? Expect BOTH of these to be empty / "No such file or directory"
ls -la plugins/glpiinventory/setup.php 2>&1
ls -la marketplace/glpiinventory/setup.php 2>&1

# What GLPI thinks the state is
php bin/console glpi:plugin:list
```

And run [`sql/01_diagnose.sql`](../sql/01_diagnose.sql) against the `cmdb` schema to dump the
registration row, the 32 tables, and any lingering references.

## This install: what the diagnostics showed

Running `sql/01_diagnose.sql` against `cmdb` confirmed the diagnosis and revealed that this is a
plugin that was **actively collecting inventory**, not a purely empty leftover:

- `glpi_plugins`: one row, `glpiinventory` `1.4.0`, `state = 1` (ACTIVATED).
- 32 `glpi_plugin_glpiinventory_*` tables. Most are empty; three hold real data:
  `inventorycomputerstats` (**8760 rows** — ~1 year of hourly computer stats),
  `configs` (43), `agentmodules` (6).
- `configsecurities` (SNMP creds) is **missing** → partial schema.
- Core references to clean: `glpi_displaypreferences` (35), `glpi_profilerights` (135),
  `glpi_crontasks` (4), `glpi_logs` (2). `savedsearches`, `notifications`,
  `notificationtemplates`, `rules` are all 0.

**Chosen plan: Path B (remove), backing up the plugin tables first.** GLPI 11 provides native
inventory, so the plugin is being retired. The only irreplaceable data is the 8760-row stats
history; it is dumped to a file before the tables are dropped so it can be restored later if ever
needed.

### Selected procedure (Path B, backup + manual cleanup)

```bash
# 0. Full DB safety net
mysqldump --single-transaction --routines --triggers cmdb > cmdb-backup-$(date +%F).sql

# 1. Targeted backup of the 32 glpiinventory tables (incl. the 8760-row stats)
DB=cmdb ./sql/00_backup_glpiinventory.sh
#    -> glpiinventory-tables-backup-YYYYMMDD-HHMMSS.sql

# 2. Remove: drop tables + clear core references + delete the registration row
mysql cmdb < sql/02_cleanup_glpiinventory.sql   # review it first

# 3. Clear GLPI cache so the boot listener stops re-checking the plugin
php bin/console cache:clear
```

After step 2, `sql/02_cleanup_glpiinventory.sql`'s final verification query should report
`plugin_rows = 0` and `remaining_tables = 0`, and the boot warning stops.

---

## Reference: both fix paths

Pick **one** path (Path B, above, is the one chosen for this install).

### Path A — You still want the plugin (keep inventory via glpiinventory)

Install a **GLPI-11-compatible** build and let GLPI upgrade the schema. This clears the warning
*and* repairs the partial schema (creates the missing `configsecurities` table).

1. Download a release whose `setup.php` allows your exact GLPI 11 point version
   (the 1.6.x line — e.g. **1.6.9** supports 11.0.2–11.0.98). Match the plugin to your GLPI
   patch level.
2. Unpack into `plugins/glpiinventory/` (the folder name **must** be exactly `glpiinventory`).
3. Fix ownership/permissions so the web/CLI user can read it, e.g.
   `chown -R www-data:www-data plugins/glpiinventory`.
4. Install/upgrade the schema:
   ```bash
   php bin/console glpi:plugin:install  glpiinventory   # runs the upgrade from 1.4.0
   php bin/console glpi:plugin:activate glpiinventory
   ```
   (Or do it from **Setup → Plugins** in the UI.)

The warning disappears once the files load.

### Path B — You no longer need the plugin (recommended on GLPI 11)

GLPI 11 has **native inventory** built in, so the plugin is usually redundant after upgrade.
Remove it cleanly.

**B1 — the clean way (preferred): let the plugin uninstall itself.**
The plugin's own uninstaller is the only thing that removes *every* table and reference correctly.
But it can only run when the files load — so temporarily restore compatible files, then uninstall:

1. Drop a GLPI-11-compatible `plugins/glpiinventory/` in place (as in Path A, steps 1–3).
2. **Setup → Plugins → GLPI Inventory → Uninstall** (or `php bin/console glpi:plugin:uninstall glpiinventory`).
   This drops all `glpi_plugin_glpiinventory_*` tables and cleans profiles, cron tasks,
   notifications, rules, display preferences, etc.
3. Delete the files: `rm -rf plugins/glpiinventory`.

**B2 — the manual way (fallback): if you cannot obtain compatible files.**
Clean the database by hand with [`sql/02_cleanup_glpiinventory.sql`](../sql/02_cleanup_glpiinventory.sql).
It removes the registration row, drops the 32 orphan tables, and clears the common core-table
references. Read the safety notes at the top of that file first.

> **Back up first.** Both B1 and B2 delete data. Take a full dump, plus a targeted dump of the
> plugin tables (so the stats history survives), before running anything:
> ```bash
> mysqldump --single-transaction --routines --triggers cmdb > cmdb-backup-$(date +%F).sql
> DB=cmdb ./sql/00_backup_glpiinventory.sh
> ```

## Why `glpi:plugin:deactivate` didn't help

`DeactivateCommand` calls `checkPluginState()`, which hits the same `!$is_loadable` early-return
shown above and emits the same warning without changing the row. To silence it you must make the
plugin loadable again (Path A / B1) or remove the DB registration (Path B2) — deactivation alone
cannot, because GLPI won't act on a plugin whose information it can't read.
