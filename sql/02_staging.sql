-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 02 · COUCHE STAGING : nettoyer chaque source, une par une
-- Entrée : BRUT.IMPRESSIONS, BRUT.CLICS · Sortie : DT_IMPRESSIONS_PROPRES, DT_CLICS_PROPRES
-- DISTINCT retire les doublons ; WHERE CAMPAGNE_ID IS NOT NULL retire les lignes sans campagne.
-- TARGET_LAG = DOWNSTREAM : pas d'horaire propre, ces tables suivent le rythme des tables qui les lisent.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';
USE SCHEMA STREAMPUB.PIPELINE;

-- Les impressions sans doublons ni erreurs
CREATE OR REPLACE DYNAMIC TABLE DT_IMPRESSIONS_PROPRES
  TARGET_LAG = DOWNSTREAM  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT DISTINCT IMPRESSION_ID, HORODATAGE, CAMPAGNE_ID, PAYS, APPAREIL, PRIX_PAYE_EUR, COUT_SITE_EUR
FROM STREAMPUB.BRUT.IMPRESSIONS
WHERE CAMPAGNE_ID IS NOT NULL;
-- Aperçu (5 lignes) : ce que contient la table : une ligne par impression, sans doublon
SELECT * FROM DT_IMPRESSIONS_PROPRES LIMIT 5;

-- Les clics sans doublons
CREATE OR REPLACE DYNAMIC TABLE DT_CLICS_PROPRES
  TARGET_LAG = DOWNSTREAM  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT DISTINCT CLIC_ID, IMPRESSION_ID, HORODATAGE, CAMPAGNE_ID
FROM STREAMPUB.BRUT.CLICS
WHERE CAMPAGNE_ID IS NOT NULL;
-- Aperçu (5 lignes) : une ligne par clic, reliée à son impression et à sa campagne
SELECT * FROM DT_CLICS_PROPRES LIMIT 5;
