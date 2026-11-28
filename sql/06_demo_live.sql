-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 06 · LA DÉMONSTRATION : les 6 preuves, dans l'ordre
-- 1 les défauts du brut · 3 le DAG · 4 la cascade incrémentale · 5 INCREMENTAL contre FULL
-- 6 le pilote automatique (NO_DATA, TARGET_LAG à 1 minute, rafraîchissement SCHEDULED, fraîcheur, pause)
-- Prérequis : 00 → 05 exécutés. À jouer requête par requête, dans une feuille Snowsight.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';
USE SCHEMA STREAMPUB.PIPELINE;

-- 1. COUCHE RAW · LES DONNÉES BRUTES : 4 tables, et leurs défauts
--    On constate les défauts (doublons, lignes sans campagne) que le pipeline va corriger.
-- ---------------------------------------------------------------------------
SELECT 'IMPRESSIONS' AS TABLE_BRUTE, COUNT(*) AS LIGNES,
       COUNT(*) - COUNT(DISTINCT IMPRESSION_ID) AS DOUBLONS,
       COUNT_IF(CAMPAGNE_ID IS NULL)            AS SANS_CAMPAGNE
FROM STREAMPUB.BRUT.IMPRESSIONS
UNION ALL
SELECT 'CLICS', COUNT(*), COUNT(*) - COUNT(DISTINCT CLIC_ID), COUNT_IF(CAMPAGNE_ID IS NULL)
FROM STREAMPUB.BRUT.CLICS
UNION ALL SELECT 'CAMPAGNES',  COUNT(*), 0, 0 FROM STREAMPUB.BRUT.CAMPAGNES
UNION ALL SELECT 'ANNONCEURS', COUNT(*), 0, 0 FROM STREAMPUB.BRUT.ANNONCEURS;

SELECT * FROM STREAMPUB.BRUT.IMPRESSIONS LIMIT 5;

-- ---------------------------------------------------------------------------
-- 3. LE DAG : Snowflake a compris l'ordre tout seul
-- ---------------------------------------------------------------------------
-- Dans Snowsight : Monitoring › Dynamic Tables › DT_BILAN_ANNONCEURS › onglet « Graph »
--   (ou Catalog › Database Explorer › STREAMPUB › PIPELINE › Dynamic Tables › … › « Graph »).
-- Attention en démonstration : le fil d'Ariane de Snowsight peut afficher l'identifiant du compte.
SHOW DYNAMIC TABLES IN SCHEMA STREAMPUB.PIPELINE;
SELECT "name"             AS TABLE_DYNAMIQUE,
       "target_lag"       AS RETARD_CIBLE,
       "refresh_mode"     AS MODE,
       "scheduling_state" AS ETAT,
       "rows"             AS LIGNES
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY CASE "target_lag" WHEN 'DOWNSTREAM' THEN 0 WHEN '5 minutes' THEN 1 ELSE 2 END, "name";

-- ---------------------------------------------------------------------------
-- 4. LE PIPELINE VIT : de nouvelles impressions et de nouveaux clics arrivent
-- ---------------------------------------------------------------------------
SET DEBUT_PREUVE = CURRENT_TIMESTAMP();     -- pour ne lire que l'historique de cette preuve
CALL STREAMPUB.BRUT.ARRIVAGE(200000, 2);    -- 200 000 impressions des 2 dernières minutes, et leurs clics

-- Pour la démonstration, on n'attend pas : on rafraîchit la table du haut.
-- Snowflake rafraîchit d'abord tout ce dont elle dépend, dans le bon ordre.
ALTER DYNAMIC TABLE DT_PERF_PAR_HEURE REFRESH;

-- L'historique : la cascade, dans l'ordre, et seulement les nouvelles lignes (INCREMENTAL)
SELECT DEBUT, TABLE_DYNAMIQUE, MODE, LIGNES_AJOUTEES, DUREE_MS
FROM STREAMPUB.SUIVI.RAFRAICHISSEMENTS
WHERE DECLENCHEMENT = 'MANUAL' AND DEBUT_TS >= $DEBUT_PREUVE
ORDER BY DEBUT_TS;

-- La performance de l'heure en cours
SELECT TO_CHAR(HEURE, 'HH24:MI') AS HEURE, CAMPAGNE, IMPRESSIONS, CLICS,
       ROUND(100 * CLICS / IMPRESSIONS, 2) AS TAUX_CLIC_PCT, ROUND(MARGE_EUR, 2) AS MARGE_EUR
FROM DT_PERF_PAR_HEURE
WHERE HEURE = DATE_TRUNC('hour', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ)
ORDER BY MARGE_EUR DESC
LIMIT 5;

-- ---------------------------------------------------------------------------
-- 5. INCREMENTAL CONTRE FULL : le bilan (une somme) et le classement
-- ---------------------------------------------------------------------------
SET DEBUT_PREUVE = CURRENT_TIMESTAMP();
ALTER DYNAMIC TABLE DT_BILAN_ANNONCEURS REFRESH;
ALTER DYNAMIC TABLE DT_TOP_CAMPAGNES REFRESH;

SELECT TABLE_DYNAMIQUE, MODE, LIGNES_GARDEES, LIGNES_SUPPRIMEES, LIGNES_AJOUTEES
FROM STREAMPUB.SUIVI.RAFRAICHISSEMENTS
WHERE DECLENCHEMENT = 'MANUAL' AND DEBUT_TS >= $DEBUT_PREUVE
  AND TABLE_DYNAMIQUE IN ('DT_BILAN_ANNONCEURS', 'DT_TOP_CAMPAGNES')
ORDER BY DEBUT_TS;

SELECT JOUR, RANG, CAMPAGNE, ROUND(MARGE_EUR, 2) AS MARGE_EUR
FROM DT_TOP_CAMPAGNES
WHERE JOUR = CURRENT_DATE()
ORDER BY RANG;

-- ---------------------------------------------------------------------------
-- 6. LE PILOTE AUTOMATIQUE
-- ---------------------------------------------------------------------------
-- a) Rien de neuf depuis le dernier rafraîchissement : rien à calculer (NO_DATA)
SET DEBUT_PREUVE = CURRENT_TIMESTAMP();
ALTER DYNAMIC TABLE DT_PERF_PAR_HEURE REFRESH;
SELECT DEBUT, TABLE_DYNAMIQUE, MODE
FROM STREAMPUB.SUIVI.RAFRAICHISSEMENTS
WHERE DECLENCHEMENT = 'MANUAL' AND DEBUT_TS >= $DEBUT_PREUVE
ORDER BY DEBUT_TS;

-- b) Le CTO veut des chiffres à 1 minute près : une ligne
ALTER DYNAMIC TABLE DT_PERF_PAR_HEURE SET TARGET_LAG = '1 minute';

-- c) Un nouvel arrivage, et cette fois on ne demande rien…
SET DEBUT_PREUVE = CURRENT_TIMESTAMP();
CALL STREAMPUB.BRUT.ARRIVAGE(100000, 1);

-- d) … environ une minute plus tard : Snowflake l'a traité tout seul.
--    À relancer jusqu'à voir les lignes SCHEDULED avec des lignes ajoutées.
SELECT DEBUT, TABLE_DYNAMIQUE, DECLENCHEMENT, MODE, LIGNES_AJOUTEES
FROM STREAMPUB.SUIVI.RAFRAICHISSEMENTS
WHERE DECLENCHEMENT = 'SCHEDULED' AND DEBUT_TS >= $DEBUT_PREUVE AND MODE <> 'NO_DATA'
ORDER BY DEBUT_TS;

-- e) La fraîcheur de chaque table : de combien de secondes ses données sont en retard
SHOW DYNAMIC TABLES IN SCHEMA STREAMPUB.PIPELINE;
SELECT "name"                                                     AS TABLE_DYNAMIQUE,
       "target_lag"                                               AS RETARD_CIBLE,
       DATEDIFF('second', "data_timestamp", CURRENT_TIMESTAMP())  AS RETARD_ACTUEL_S
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "target_lag" <> 'DOWNSTREAM'
ORDER BY "name";

-- f) Pause et reprise : tout le pipeline s'arrête avec les tables finales
ALTER DYNAMIC TABLE DT_PERF_PAR_HEURE SUSPEND;
ALTER DYNAMIC TABLE DT_BILAN_ANNONCEURS SUSPEND;
ALTER DYNAMIC TABLE DT_TOP_CAMPAGNES SUSPEND;
ALTER DYNAMIC TABLE DT_PERF_PAR_PAYS_APPAREIL SUSPEND;
SHOW DYNAMIC TABLES IN SCHEMA STREAMPUB.PIPELINE;
SELECT "name" AS TABLE_DYNAMIQUE, "scheduling_state" AS ETAT
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY "name";

ALTER DYNAMIC TABLE DT_PERF_PAR_HEURE RESUME;
ALTER DYNAMIC TABLE DT_BILAN_ANNONCEURS RESUME;
ALTER DYNAMIC TABLE DT_TOP_CAMPAGNES RESUME;
ALTER DYNAMIC TABLE DT_PERF_PAR_PAYS_APPAREIL RESUME;
