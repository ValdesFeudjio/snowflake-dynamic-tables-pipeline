-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 03 · COUCHE INTERMEDIATE : assembler les pièces propres
-- Entrée : BRUT.CAMPAGNES, BRUT.ANNONCEURS, STAGING · Sortie : DT_CAMPAGNES_ENRICHIES, DT_EVENEMENTS
-- Le référentiel (campagne + annonceur) et un flux unique d'événements (impressions et clics).
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';
USE SCHEMA STREAMPUB.PIPELINE;

-- Le référentiel : chaque campagne avec son annonceur et son secteur
CREATE OR REPLACE DYNAMIC TABLE DT_CAMPAGNES_ENRICHIES
  TARGET_LAG = DOWNSTREAM  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT C.CAMPAGNE_ID, C.CAMPAGNE || ' · ' || A.ANNONCEUR AS CAMPAGNE, A.ANNONCEUR, A.SECTEUR, C.BUDGET_EUR
FROM STREAMPUB.BRUT.CAMPAGNES C
JOIN STREAMPUB.BRUT.ANNONCEURS A ON A.ANNONCEUR_ID = C.ANNONCEUR_ID;
-- Aperçu (5 lignes) : chaque campagne avec le nom de son annonceur et son secteur
SELECT * FROM DT_CAMPAGNES_ENRICHIES ORDER BY CAMPAGNE_ID LIMIT 5;

-- Impressions et clics dans un seul flux d'événements
CREATE OR REPLACE DYNAMIC TABLE DT_EVENEMENTS
  TARGET_LAG = DOWNSTREAM  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT HORODATAGE, CAMPAGNE_ID, 1 AS IMPRESSION, 0 AS CLIC, PRIX_PAYE_EUR AS CA_EUR, COUT_SITE_EUR AS COUT_EUR
FROM DT_IMPRESSIONS_PROPRES
UNION ALL
SELECT HORODATAGE, CAMPAGNE_ID, 0, 1, 0, 0
FROM DT_CLICS_PROPRES;
-- Aperçu (5 lignes) : impressions (IMPRESSION = 1) et clics (CLIC = 1) dans un seul flux
SELECT * FROM DT_EVENEMENTS LIMIT 5;
