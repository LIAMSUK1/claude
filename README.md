# GLPI `glpiinventory` plugin load-error fix

Diagnosis and remediation for the repeating GLPI 11 warning:

```
User Warning: Unable to load plugin "glpiinventory" information. at Plugin.php line 882
```

## TL;DR

The `glpi_plugins` row for `glpiinventory` is `state = 1` (**ACTIVATED**) and pinned to version
**1.4.0** (a GLPI-10 build), but this stack is **GLPI 11**. GLPI can't load the plugin's files, so
on every boot it logs the warning and returns without changing anything — the warning never clears
on its own. 32 `glpi_plugin_glpiinventory_*` tables remain, and the schema is partial (the
`configsecurities` SNMP table is missing).

**Fix:** either install a GLPI-11-compatible build (1.6.x) and let GLPI upgrade the schema, or —
since GLPI 11 ships native inventory — remove the plugin cleanly.

## Contents

| File | Purpose |
|------|---------|
| [`docs/glpiinventory-load-error.md`](docs/glpiinventory-load-error.md) | Full diagnosis, source references, and step-by-step fix (Paths A / B). |
| [`sql/01_diagnose.sql`](sql/01_diagnose.sql) | Read-only checks: registration row, tables, references. |
| [`sql/02_cleanup_glpiinventory.sql`](sql/02_cleanup_glpiinventory.sql) | Fallback manual DB cleanup (back up first). |

Start with the [runbook](docs/glpiinventory-load-error.md).
