-- =============================================================================
-- Diagnose the "Unable to load plugin \"glpiinventory\" information." warning.
-- READ-ONLY: this script makes no changes. Run it connected to the GLPI schema.
--
--   mysql cmdb < sql/01_diagnose.sql
--
-- =============================================================================

-- 1. The registration row. state=1 means ACTIVATED in GLPI 11, so GLPI keeps
--    trying (and failing) to load the plugin on every boot.
SELECT id, directory, name, version, state
FROM   glpi_plugins
WHERE  directory = 'glpiinventory';

-- 2. Every leftover table for the plugin (expected: 32).
SELECT table_name, table_rows, engine
FROM   information_schema.tables
WHERE  table_schema = DATABASE()
  AND  table_name LIKE 'glpi\_plugin\_glpiinventory\_%'
ORDER  BY table_name;

-- 3. Is the SNMP credentials table present? (0 = missing => partial schema.)
SELECT COUNT(*) AS configsecurities_exists
FROM   information_schema.tables
WHERE  table_schema = DATABASE()
  AND  table_name = 'glpi_plugin_glpiinventory_configsecurities';

-- 4. Core-table references that a clean uninstall would normally remove.
--    Non-zero counts here are what the manual cleanup (02) targets.
SELECT 'glpi_displaypreferences' AS core_table,
       COUNT(*) AS refs
FROM   glpi_displaypreferences WHERE itemtype LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_savedsearches',   COUNT(*) FROM glpi_savedsearches   WHERE itemtype LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_profilerights',   COUNT(*) FROM glpi_profilerights   WHERE name     LIKE 'plugin_glpiinventory%'
UNION ALL
SELECT 'glpi_crontasks',       COUNT(*) FROM glpi_crontasks       WHERE itemtype LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_notifications',   COUNT(*) FROM glpi_notifications   WHERE itemtype LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_notificationtemplates', COUNT(*) FROM glpi_notificationtemplates WHERE itemtype LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_rules',           COUNT(*) FROM glpi_rules           WHERE sub_type LIKE 'PluginGlpiinventory%'
UNION ALL
SELECT 'glpi_logs',            COUNT(*) FROM glpi_logs            WHERE itemtype LIKE 'PluginGlpiinventory%';
