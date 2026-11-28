-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 90 · PAUSE : arrêter les rafraîchissements automatiques
-- Sans cette pause, les tables MARTS rallument le warehouse toutes les 5 à 10 minutes.
-- Reprise : ALTER DYNAMIC TABLE ... RESUME (voir 06_demo_live.sql §6 f).
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;

ALTER DYNAMIC TABLE STREAMPUB.PIPELINE.DT_PERF_PAR_HEURE SUSPEND;
ALTER DYNAMIC TABLE STREAMPUB.PIPELINE.DT_BILAN_ANNONCEURS SUSPEND;
ALTER DYNAMIC TABLE STREAMPUB.PIPELINE.DT_TOP_CAMPAGNES SUSPEND;
ALTER DYNAMIC TABLE STREAMPUB.PIPELINE.DT_PERF_PAR_PAYS_APPAREIL SUSPEND;
ALTER WAREHOUSE WH_PIPELINE SUSPEND;
