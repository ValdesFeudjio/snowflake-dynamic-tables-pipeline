-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 04 · COUCHE MARTS : servir le métier, avec une fraîcheur cible
-- Entrée : INTERMEDIATE (et STAGING pour le pays et l'appareil)
-- Sortie : DT_PERF_PAR_HEURE (5 min), DT_BILAN_ANNONCEURS (10 min), DT_TOP_CAMPAGNES (10 min, FULL),
--          DT_PERF_PAR_PAYS_APPAREIL (10 min, lue par l'application de suivi)
-- C'est ici qu'est le contrat : TARGET_LAG est la fraîcheur CIBLE que Snowflake s'efforce de tenir.
-- Pour la tenir, il rafraîchit d'abord STAGING puis INTERMEDIATE, dans l'ordre déduit des FROM.
-- Coût : dès leur création, ces tables se rafraîchissent toutes seules et rallument le warehouse :
--        pensez à 90_pause.sql après usage.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';
USE SCHEMA STREAMPUB.PIPELINE;

-- La performance de chaque campagne, heure par heure (ce que lit le tableau de bord)
CREATE OR REPLACE DYNAMIC TABLE DT_PERF_PAR_HEURE
  TARGET_LAG = '5 minutes'  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT DATE_TRUNC('hour', E.HORODATAGE) AS HEURE,
       C.CAMPAGNE, C.ANNONCEUR, C.SECTEUR,
       SUM(E.IMPRESSION)          AS IMPRESSIONS,
       SUM(E.CLIC)                AS CLICS,
       SUM(E.CA_EUR)              AS CA_EUR,
       SUM(E.CA_EUR - E.COUT_EUR) AS MARGE_EUR
FROM DT_EVENEMENTS E
JOIN DT_CAMPAGNES_ENRICHIES C ON C.CAMPAGNE_ID = E.CAMPAGNE_ID
GROUP BY DATE_TRUNC('hour', E.HORODATAGE), C.CAMPAGNE, C.ANNONCEUR, C.SECTEUR;
-- Aperçu (5 lignes) : la dernière heure : impressions, clics, CA et marge par campagne
SELECT * FROM DT_PERF_PAR_HEURE ORDER BY HEURE DESC, CA_EUR DESC LIMIT 5;

-- Le bilan du jour par annonceur (une somme : INCREMENTAL)
CREATE OR REPLACE DYNAMIC TABLE DT_BILAN_ANNONCEURS
  TARGET_LAG = '10 minutes'  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
SELECT HEURE::DATE AS JOUR, ANNONCEUR, SECTEUR,
       SUM(IMPRESSIONS) AS IMPRESSIONS,
       SUM(CLICS)       AS CLICS,
       SUM(CA_EUR)      AS CA_EUR,
       SUM(MARGE_EUR)   AS MARGE_EUR
FROM DT_PERF_PAR_HEURE
GROUP BY HEURE::DATE, ANNONCEUR, SECTEUR;
-- Aperçu (5 lignes) : le bilan du jour : une ligne par annonceur
SELECT * FROM DT_BILAN_ANNONCEURS WHERE JOUR = CURRENT_DATE() ORDER BY CA_EUR DESC LIMIT 5;

-- Le top 5 des campagnes du jour (un classement : RANK impose le mode FULL, voir 06_demo_live.sql §5)
CREATE OR REPLACE DYNAMIC TABLE DT_TOP_CAMPAGNES
  TARGET_LAG = '10 minutes'  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = FULL
AS
SELECT JOUR, RANG, CAMPAGNE, ANNONCEUR, MARGE_EUR
FROM (
    SELECT HEURE::DATE AS JOUR, CAMPAGNE, ANNONCEUR, SUM(MARGE_EUR) AS MARGE_EUR,
           RANK() OVER (PARTITION BY HEURE::DATE ORDER BY SUM(MARGE_EUR) DESC) AS RANG
    FROM DT_PERF_PAR_HEURE
    GROUP BY HEURE::DATE, CAMPAGNE, ANNONCEUR
)
WHERE RANG <= 5;
-- Aperçu (5 lignes) : le classement du jour, du 1er au 5e
SELECT * FROM DT_TOP_CAMPAGNES WHERE JOUR = CURRENT_DATE() ORDER BY RANG LIMIT 5;

-- Où les campagnes marchent : pays × appareil, heure par heure (ce que lit l'app de suivi)
CREATE OR REPLACE DYNAMIC TABLE DT_PERF_PAR_PAYS_APPAREIL
  TARGET_LAG = '10 minutes'  WAREHOUSE = WH_PIPELINE  REFRESH_MODE = INCREMENTAL
AS
WITH EV AS (
    SELECT HORODATAGE, CAMPAGNE_ID, PAYS, APPAREIL,
           1 AS IMPRESSION, 0 AS CLIC, PRIX_PAYE_EUR AS CA_EUR, COUT_SITE_EUR AS COUT_EUR
    FROM DT_IMPRESSIONS_PROPRES
    UNION ALL
    -- un clic hérite du pays et de l'appareil de son impression
    SELECT C.HORODATAGE, C.CAMPAGNE_ID, I.PAYS, I.APPAREIL, 0, 1, 0, 0
    FROM DT_CLICS_PROPRES C
    JOIN DT_IMPRESSIONS_PROPRES I ON I.IMPRESSION_ID = C.IMPRESSION_ID
)
SELECT DATE_TRUNC('hour', EV.HORODATAGE) AS HEURE, EV.PAYS, EV.APPAREIL,
       K.CAMPAGNE, K.ANNONCEUR, K.SECTEUR,
       SUM(EV.IMPRESSION)           AS IMPRESSIONS,
       SUM(EV.CLIC)                 AS CLICS,
       SUM(EV.CA_EUR)               AS CA_EUR,
       SUM(EV.CA_EUR - EV.COUT_EUR) AS MARGE_EUR
FROM EV
JOIN DT_CAMPAGNES_ENRICHIES K ON K.CAMPAGNE_ID = EV.CAMPAGNE_ID
GROUP BY DATE_TRUNC('hour', EV.HORODATAGE), EV.PAYS, EV.APPAREIL, K.CAMPAGNE, K.ANNONCEUR, K.SECTEUR;
-- Aperçu (5 lignes) : la dernière heure : où chaque campagne s'affiche et clique (pays × appareil)
SELECT * FROM DT_PERF_PAR_PAYS_APPAREIL ORDER BY HEURE DESC, IMPRESSIONS DESC LIMIT 5;

-- Le tableau de bord est déjà rempli
SELECT JOUR, ANNONCEUR, SECTEUR, IMPRESSIONS, CLICS,
       ROUND(100 * CLICS / IMPRESSIONS, 2) AS TAUX_CLIC_PCT,
       ROUND(CA_EUR, 2) AS CA_EUR, ROUND(MARGE_EUR, 2) AS MARGE_EUR
FROM DT_BILAN_ANNONCEURS
WHERE JOUR = CURRENT_DATE()
ORDER BY CA_EUR DESC;

SELECT JOUR, RANG, CAMPAGNE, ROUND(MARGE_EUR, 2) AS MARGE_EUR
FROM DT_TOP_CAMPAGNES
WHERE JOUR = CURRENT_DATE()
ORDER BY RANG;
