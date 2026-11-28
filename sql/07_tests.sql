-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 07 · LES TESTS
-- But      : prouver que chaque couche fait exactement ce qu'elle promet.
-- Prérequis: 00 → 05 exécutés. Lance d'abord un rafraîchissement complet du pipeline,
--            pour comparer des couches au même instant.
-- Résultat : une ligne par contrôle (attendu, observé, statut OK / ECHEC).
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
USE SCHEMA STREAMPUB.PIPELINE;

-- Tout le pipeline au même instant (les tables du dessous sont rafraîchies d'abord)
ALTER DYNAMIC TABLE DT_BILAN_ANNONCEURS REFRESH;
ALTER DYNAMIC TABLE DT_TOP_CAMPAGNES REFRESH;
ALTER DYNAMIC TABLE DT_PERF_PAR_PAYS_APPAREIL REFRESH;

SHOW DYNAMIC TABLES IN SCHEMA STREAMPUB.PIPELINE;
CREATE OR REPLACE TEMPORARY TABLE TMP_DT AS
SELECT "name" AS NAME, "refresh_mode" AS REFRESH_MODE, "target_lag" AS TARGET_LAG
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

WITH
brut AS (
  SELECT (SELECT COUNT(DISTINCT IMPRESSION_ID) FROM STREAMPUB.BRUT.IMPRESSIONS WHERE CAMPAGNE_ID IS NOT NULL) AS IMP_UNIQUES,
         (SELECT COUNT(DISTINCT CLIC_ID)       FROM STREAMPUB.BRUT.CLICS       WHERE CAMPAGNE_ID IS NOT NULL) AS CLICS_UNIQUES
),
staging AS (
  SELECT (SELECT COUNT(*) - COUNT(DISTINCT IMPRESSION_ID) FROM DT_IMPRESSIONS_PROPRES) AS DOUBLONS_IMP,
         (SELECT COUNT(*) - COUNT(DISTINCT CLIC_ID)       FROM DT_CLICS_PROPRES)       AS DOUBLONS_CLICS,
         (SELECT COUNT_IF(CAMPAGNE_ID IS NULL)            FROM DT_IMPRESSIONS_PROPRES) AS SANS_CAMPAGNE,
         (SELECT COUNT(*) FROM DT_IMPRESSIONS_PROPRES)                                 AS IMP,
         (SELECT COUNT(*) FROM DT_CLICS_PROPRES)                                       AS CLICS
),
marts AS (
  SELECT (SELECT SUM(IMPRESSIONS) FROM DT_PERF_PAR_HEURE)         AS IMP_HEURE,
         (SELECT SUM(CLICS)       FROM DT_PERF_PAR_HEURE)         AS CLICS_HEURE,
         (SELECT SUM(IMPRESSIONS) FROM DT_BILAN_ANNONCEURS)       AS IMP_BILAN,
         (SELECT ROUND(SUM(CA_EUR), 2) FROM DT_PERF_PAR_HEURE)    AS CA_HEURE,
         (SELECT ROUND(SUM(CA_EUR), 2) FROM DT_BILAN_ANNONCEURS)  AS CA_BILAN,
         (SELECT SUM(IMPRESSIONS) FROM DT_PERF_PAR_PAYS_APPAREIL) AS IMP_PAYS,
         (SELECT MAX(N) FROM (SELECT JOUR, COUNT(DISTINCT RANG) N FROM DT_TOP_CAMPAGNES GROUP BY JOUR)) AS RANGS_MAX
),
checks (TEST_ID, COUCHE, TEST_NAME, EXPECTED, OBSERVED) AS (
            SELECT 'T01', 'STAGING', 'Aucun doublon d''impression ni de clic', '0 / 0', DOUBLONS_IMP || ' / ' || DOUBLONS_CLICS FROM staging
  UNION ALL SELECT 'T02', 'STAGING', 'Aucune impression sans campagne', '0', SANS_CAMPAGNE::STRING FROM staging
  UNION ALL SELECT 'T03', 'STAGING', 'Impressions propres = impressions uniques du brut avec campagne',
                   (SELECT IMP_UNIQUES::STRING FROM brut), IMP::STRING FROM staging
  UNION ALL SELECT 'T04', 'STAGING', 'Clics propres = clics uniques du brut avec campagne',
                   (SELECT CLICS_UNIQUES::STRING FROM brut), CLICS::STRING FROM staging
  UNION ALL SELECT 'T05', 'MARTS', 'Aucune impression perdue : STAGING = PERF_PAR_HEURE',
                   (SELECT IMP::STRING FROM staging), IMP_HEURE::STRING FROM marts
  UNION ALL SELECT 'T06', 'MARTS', 'Aucun clic perdu : STAGING = PERF_PAR_HEURE',
                   (SELECT CLICS::STRING FROM staging), CLICS_HEURE::STRING FROM marts
  UNION ALL SELECT 'T07', 'MARTS', 'Le bilan annonceurs retombe sur la performance horaire (impressions et CA)',
                   IMP_HEURE || ' / ' || CA_HEURE, IMP_BILAN || ' / ' || CA_BILAN FROM marts
  UNION ALL SELECT 'T08', 'MARTS', 'La vue pays × appareil compte les mêmes impressions', IMP_HEURE::STRING, IMP_PAYS::STRING FROM marts
  UNION ALL SELECT 'T09', 'MARTS', 'Le top du jour a au plus 5 rangs', '≤ 5', IFF(RANGS_MAX <= 5, '≤ 5', RANGS_MAX::STRING) FROM marts
  UNION ALL SELECT 'T10', 'PIPELINE', 'Modes : tout en INCREMENTAL sauf le classement en FULL', '7 INCREMENTAL / 1 FULL',
                   COUNT_IF(REFRESH_MODE = 'INCREMENTAL') || ' INCREMENTAL / ' || COUNT_IF(REFRESH_MODE = 'FULL') || ' FULL' FROM TMP_DT
  UNION ALL SELECT 'T11', 'PIPELINE', 'Fraîcheur : STAGING et INTERMEDIATE suivent les MARTS (DOWNSTREAM)', '4',
                   COUNT_IF(TARGET_LAG = 'DOWNSTREAM')::STRING FROM TMP_DT
)
SELECT TEST_ID, COUCHE, TEST_NAME, EXPECTED, OBSERVED, IFF(EXPECTED = OBSERVED, 'OK', 'ECHEC') AS STATUS
FROM checks
ORDER BY TEST_ID;
