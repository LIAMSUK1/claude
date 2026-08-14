-- =============================================================================
-- Manual removal of the stale "glpiinventory" plugin (GLPI 11).
--
-- Use this ONLY as the fallback described in Path B2 of
-- docs/glpiinventory-load-error.md -- i.e. when you cannot restore compatible
-- plugin files and therefore cannot run the plugin's own uninstaller (which is
-- the only 100% complete removal). This script drops the plugin's tables and
-- clears the common GLPI core references, which is enough to stop the
-- "Unable to load plugin information" warning.
--
--   *** BACK UP THE DATABASE FIRST ***
--   mysqldump --single-transaction --routines --triggers cmdb > cmdb-backup.sql
--
-- DDL (DROP TABLE) is NOT transactional in MySQL and cannot be rolled back, so
-- the backup is your only undo. Run connected to the correct GLPI schema:
--
--   mysql cmdb < sql/02_cleanup_glpiinventory.sql
--
-- Review sql/01_diagnose.sql output before running this.
-- =============================================================================

-- --- Preview: exactly which tables will be dropped -------------------------
SELECT CONCAT('Will drop ', COUNT(*), ' table(s).') AS notice
FROM   information_schema.tables
WHERE  table_schema = DATABASE()
  AND  table_name LIKE 'glpi\_plugin\_glpiinventory\_%';

-- --- 1. Clear core-table references (child rows before parents) -------------
-- Cron tasks (delete logs first: glpi_crontasklogs.crontasks_id -> glpi_crontasks.id)
DELETE FROM glpi_crontasklogs
WHERE crontasks_id IN (SELECT id FROM glpi_crontasks WHERE itemtype LIKE 'PluginGlpiinventory%');
DELETE FROM glpi_crontasks WHERE itemtype LIKE 'PluginGlpiinventory%';

-- Notifications (children before templates)
DELETE FROM glpi_notifications_notificationtemplates
WHERE notifications_id IN (SELECT id FROM glpi_notifications WHERE itemtype LIKE 'PluginGlpiinventory%');
DELETE FROM glpi_notificationtemplatetranslations
WHERE notificationtemplates_id IN (SELECT id FROM glpi_notificationtemplates WHERE itemtype LIKE 'PluginGlpiinventory%');
DELETE FROM glpi_notifications         WHERE itemtype LIKE 'PluginGlpiinventory%';
DELETE FROM glpi_notificationtemplates WHERE itemtype LIKE 'PluginGlpiinventory%';

-- Rules (criteria/actions before the rules themselves)
DELETE FROM glpi_rulecriterias
WHERE rules_id IN (SELECT id FROM glpi_rules WHERE sub_type LIKE 'PluginGlpiinventory%');
DELETE FROM glpi_ruleactions
WHERE rules_id IN (SELECT id FROM glpi_rules WHERE sub_type LIKE 'PluginGlpiinventory%');
DELETE FROM glpi_rules WHERE sub_type LIKE 'PluginGlpiinventory%';

-- Profiles, UI preferences, saved searches
DELETE FROM glpi_profilerights      WHERE name     LIKE 'plugin_glpiinventory%';
DELETE FROM glpi_displaypreferences WHERE itemtype LIKE 'PluginGlpiinventory%';
DELETE FROM glpi_savedsearches      WHERE itemtype LIKE 'PluginGlpiinventory%';

-- History logs (can be large; comment out to keep audit history)
DELETE FROM glpi_logs WHERE itemtype LIKE 'PluginGlpiinventory%';

-- --- 2. Drop all glpi_plugin_glpiinventory_* tables ------------------------
-- Built dynamically so it covers exactly what exists, whatever the count.
SET SESSION group_concat_max_len = 1024 * 1024;

SELECT GROUP_CONCAT(CONCAT('`', table_name, '`') SEPARATOR ', ')
INTO   @tables_to_drop
FROM   information_schema.tables
WHERE  table_schema = DATABASE()
  AND  table_name LIKE 'glpi\_plugin\_glpiinventory\_%';

SET @drop_sql = IF(
    @tables_to_drop IS NULL,
    'SELECT ''No glpiinventory tables found -- nothing to drop.'' AS notice',
    CONCAT('DROP TABLE IF EXISTS ', @tables_to_drop)
);

SET FOREIGN_KEY_CHECKS = 0;
PREPARE stmt FROM @drop_sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;
SET FOREIGN_KEY_CHECKS = 1;

-- --- 3. Remove the plugin registration row ---------------------------------
DELETE FROM glpi_plugins WHERE directory = 'glpiinventory';

-- --- 4. Verify (all counts should now be 0) --------------------------------
SELECT
  (SELECT COUNT(*) FROM glpi_plugins
     WHERE directory = 'glpiinventory')                            AS plugin_rows,
  (SELECT COUNT(*) FROM information_schema.tables
     WHERE table_schema = DATABASE()
       AND table_name LIKE 'glpi\_plugin\_glpiinventory\_%')       AS remaining_tables;

-- After this completes, restart PHP-FPM / clear the GLPI cache
-- (php bin/console cache:clear) so the boot listener stops re-checking the plugin.
