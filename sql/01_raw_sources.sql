-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 01 · COUCHE RAW : les sources et leurs défauts
-- Crée : 4 tables brutes (ANNONCEURS, CAMPAGNES, IMPRESSIONS, CLICS) et la procédure ARRIVAGE,
--        qui simule l'arrivée d'impressions et de clics.
-- Charge : 10 millions d'impressions sur 3 jours, leurs clics, puis 1 % de doublons (environ 1 min en XSMALL).
-- Défauts volontaires : doublons (même événement envoyé deux fois), 0,5 % d'impressions sans campagne.
-- Attention : CREATE OR REPLACE vide les tables : à lancer avant 02, jamais pendant que le pipeline tourne.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;
ALTER SESSION SET TIMEZONE = 'Europe/Paris';
USE SCHEMA STREAMPUB.BRUT;

-- Les 5 annonceurs (noms inventés)
CREATE OR REPLACE TABLE ANNONCEURS (ANNONCEUR_ID VARCHAR, ANNONCEUR VARCHAR, SECTEUR VARCHAR) AS
SELECT * FROM VALUES
  ('ANN-01', 'Lumora',  'Mode'),
  ('ANN-02', 'Velbo',   'Sport'),
  ('ANN-03', 'Kaïros',  'Voyage'),
  ('ANN-04', 'Nexa',    'Banque'),
  ('ANN-05', 'Domia',   'Maison');

-- Les 20 campagnes (4 par annonceur)
CREATE OR REPLACE TABLE CAMPAGNES AS
SELECT 'CMP-' || LPAD(N, 3, '0')                                                   AS CAMPAGNE_ID,
       DECODE(MOD(N, 4), 0, 'Black Friday', 1, 'Rentrée', 2, 'Noël', 'Soldes d''hiver') AS CAMPAGNE,
       'ANN-' || LPAD(MOD(N - 1, 5) + 1, 2, '0')                                    AS ANNONCEUR_ID,
       5000 + N * 1500                                                              AS BUDGET_EUR
FROM (SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) AS N FROM TABLE(GENERATOR(ROWCOUNT => 20)));

-- Les impressions : chaque affichage d'une publicité sur un site
CREATE OR REPLACE TABLE IMPRESSIONS (
    IMPRESSION_ID     VARCHAR,
    HORODATAGE        TIMESTAMP_NTZ,
    CAMPAGNE_ID       VARCHAR,
    PAYS              VARCHAR,
    APPAREIL          VARCHAR,
    PRIX_PAYE_EUR     NUMBER(10,6),     -- ce que l'annonceur paie pour cet affichage
    COUT_SITE_EUR     NUMBER(10,6),     -- ce que StreamPub reverse au site qui affiche
    CHARGE_LE         TIMESTAMP_NTZ     -- l'heure d'arrivée dans Snowflake
);

-- Les clics : quand quelqu'un clique sur la publicité
CREATE OR REPLACE TABLE CLICS (
    CLIC_ID        VARCHAR,
    IMPRESSION_ID  VARCHAR,
    HORODATAGE     TIMESTAMP_NTZ,
    CAMPAGNE_ID    VARCHAR,
    CHARGE_LE      TIMESTAMP_NTZ
);

-- L'arrivage : NB nouvelles impressions (étalées sur SUR_MINUTES minutes) et leurs clics.
-- 0,5 % des impressions arrivent sans campagne (erreur de collecte), comme en vrai.
CREATE OR REPLACE PROCEDURE ARRIVAGE(NB INT, SUR_MINUTES INT)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    DEBUT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;
    NB_CLICS INT;
BEGIN
    INSERT INTO STREAMPUB.BRUT.IMPRESSIONS
    SELECT 'IMP-' || UUID_STRING(),
           DATEADD(second, -UNIFORM(0, GREATEST(:SUR_MINUTES * 60, 60), RANDOM()), :DEBUT),
           IFF(UNIFORM(1, 200, RANDOM()) = 1, NULL, 'CMP-' || LPAD(N_CAMP, 3, '0')),
           -- des marchés de tailles différentes, et surtout du mobile, comme en vrai
           CASE WHEN R_PAYS <= 34 THEN 'France' WHEN R_PAYS <= 52 THEN 'Canada' WHEN R_PAYS <= 67 THEN 'Belgique'
                WHEN R_PAYS <= 79 THEN 'Suisse' WHEN R_PAYS <= 90 THEN 'Côte d''Ivoire' ELSE 'Sénégal' END,
           CASE WHEN R_APP <= 55 THEN 'Mobile' WHEN R_APP <= 80 THEN 'Ordinateur'
                WHEN R_APP <= 92 THEN 'Tablette' ELSE 'TV connectée' END,
           PRIX,
           ROUND(PRIX * UNIFORM(55, 80, RANDOM()) / 100, 6),
           :DEBUT
    FROM (
        -- certaines campagnes ont plus de trafic que d'autres, et chaque secteur a son prix
        SELECT S, N_CAMP, UNIFORM(1, 100, RANDOM()) AS R_PAYS, UNIFORM(1, 100, RANDOM()) AS R_APP,
               ROUND(UNIFORM(1::FLOAT, 4::FLOAT, RANDOM()) * (0.6 + MOD(N_CAMP - 1, 5) * 0.45) / 1000, 6) AS PRIX
        FROM (SELECT SEQ4() AS S, CEIL(SQRT(UNIFORM(1, 400, RANDOM()))) AS N_CAMP
              FROM TABLE(GENERATOR(ROWCOUNT => 10000000)))
    )
    WHERE S < :NB;

    -- les clics : de 1 % à 4 % des impressions selon la campagne
    INSERT INTO STREAMPUB.BRUT.CLICS
    SELECT 'CLC-' || UUID_STRING(), IMPRESSION_ID, DATEADD(second, UNIFORM(1, 30, RANDOM()), HORODATAGE),
           CAMPAGNE_ID, :DEBUT
    FROM STREAMPUB.BRUT.IMPRESSIONS
    WHERE CHARGE_LE = :DEBUT AND CAMPAGNE_ID IS NOT NULL
      -- le taux de clic dépend de la campagne, mais aussi de l'appareil et du pays
      AND UNIFORM(1, 1000, RANDOM()) <= 10 + MOD(RIGHT(CAMPAGNE_ID, 3)::INT * 7, 31)
                                      + DECODE(APPAREIL, 'Mobile', 8, 'Ordinateur', 4, 'Tablette', 2, 0)
                                      + DECODE(PAYS, 'Côte d''Ivoire', 10, 'Sénégal', 8, 'Canada', 3, 0);
    NB_CLICS := SQLROWCOUNT;

    RETURN NB || ' impressions et ' || NB_CLICS || ' clics arrivés';
END;
$$;

-- L'historique : 10 millions d'impressions sur les 3 derniers jours (4 320 minutes)…
CALL STREAMPUB.BRUT.ARRIVAGE(10000000, 4320);
-- … et 1 % de doublons (le même événement envoyé deux fois), dans les deux tables
INSERT INTO STREAMPUB.BRUT.IMPRESSIONS SELECT * FROM STREAMPUB.BRUT.IMPRESSIONS SAMPLE ROW (1);
INSERT INTO STREAMPUB.BRUT.CLICS       SELECT * FROM STREAMPUB.BRUT.CLICS       SAMPLE ROW (1);
