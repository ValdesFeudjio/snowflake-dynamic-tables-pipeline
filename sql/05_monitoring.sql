-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 05 · OBSERVABILITÉ : l'historique des rafraîchissements, en clair
-- Crée : la vue SUIVI.RAFRAICHISSEMENTS (lue par 06, 07 et l'application).
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';

CREATE OR REPLACE VIEW STREAMPUB.SUIVI.RAFRAICHISSEMENTS AS
SELECT REFRESH_START_TIME                                            AS DEBUT_TS,
       TO_CHAR(REFRESH_START_TIME, 'HH24:MI:SS')                     AS DEBUT,
       NAME                                                          AS TABLE_DYNAMIQUE,
       REFRESH_TRIGGER                                               AS DECLENCHEMENT,
       REFRESH_ACTION                                                AS MODE,
       STATE                                                         AS ETAT,
       STATISTICS:numInsertedRows::NUMBER                            AS LIGNES_AJOUTEES,
       STATISTICS:numDeletedRows::NUMBER                             AS LIGNES_SUPPRIMEES,
       STATISTICS:numCopiedRows::NUMBER                              AS LIGNES_GARDEES,
       DATEDIFF('millisecond', REFRESH_START_TIME, REFRESH_END_TIME) AS DUREE_MS
FROM TABLE(STREAMPUB.INFORMATION_SCHEMA.DYNAMIC_TABLE_REFRESH_HISTORY(
       NAME_PREFIX => 'STREAMPUB.PIPELINE', RESULT_LIMIT => 10000));
