-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 00 · MISE EN PLACE
-- Crée : le rôle DH_M05_PIPELINE (propriétaire du projet), le warehouse WH_PIPELINE (XSMALL,
--        arrêt après 60 s), la base STREAMPUB et ses 3 schémas :
--          BRUT     (couche RAW : les données telles qu'elles arrivent)
--          PIPELINE (les Dynamic Tables : STAGING, INTERMEDIATE, MARTS)
--          SUIVI    (l'observabilité et l'application)
-- Rôle : un rôle qui hérite de USERADMIN, SECURITYADMIN et SYSADMIN (ACCOUNTADMIN sur un compte d'essai).
-- Rejouable : oui (IF NOT EXISTS). Pour tout remettre à zéro : 99_cleanup.sql puis 00 → 04.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
-- 1. Un rôle dédié, rattaché à SYSADMIN (moindre privilège : pas d'ACCOUNTADMIN au quotidien)
USE ROLE USERADMIN;
CREATE ROLE IF NOT EXISTS DH_M05_PIPELINE COMMENT = 'Pipeline Dynamic Tables StreamPub : propriétaire';
USE ROLE SECURITYADMIN;
GRANT ROLE DH_M05_PIPELINE TO ROLE SYSADMIN;
SET MOI = CURRENT_USER();
GRANT ROLE DH_M05_PIPELINE TO USER IDENTIFIER($MOI);

-- 2. Le warehouse et la base (SYSADMIN), puis on les confie au rôle du projet
USE ROLE SYSADMIN;
CREATE WAREHOUSE IF NOT EXISTS WH_PIPELINE
  WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE INITIALLY_SUSPENDED = TRUE
  COMMENT = 'Pipeline Dynamic Tables StreamPub';
CREATE DATABASE IF NOT EXISTS STREAMPUB COMMENT = 'StreamPub : régie publicitaire fictive';
GRANT OWNERSHIP ON WAREHOUSE WH_PIPELINE TO ROLE DH_M05_PIPELINE COPY CURRENT GRANTS;
GRANT OWNERSHIP ON DATABASE STREAMPUB    TO ROLE DH_M05_PIPELINE COPY CURRENT GRANTS;

-- 3. Les schémas (créés par le rôle du projet, qui en est donc propriétaire)
USE ROLE DH_M05_PIPELINE;
CREATE SCHEMA IF NOT EXISTS STREAMPUB.BRUT     COMMENT = 'RAW : les données telles qu''elles arrivent, jamais modifiées';
CREATE SCHEMA IF NOT EXISTS STREAMPUB.PIPELINE COMMENT = 'Les Dynamic Tables : STAGING, INTERMEDIATE, MARTS';
CREATE SCHEMA IF NOT EXISTS STREAMPUB.SUIVI    COMMENT = 'Observabilité et application de suivi';
