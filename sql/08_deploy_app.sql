-- ============================================================================
-- DYNAMIC TABLES PIPELINE · 08 · L'APPLICATION DE SUIVI (Streamlit in Snowflake)
-- 1. Créer le stage de l'app
-- 2. Y copier le dossier app/ avec la Snowflake CLI, depuis la racine du dépôt :
--      snow stage copy app/streamlit_app.py      @STREAMPUB.SUIVI.APP_STAGE/ --overwrite --no-auto-compress -c <connexion> --role DH_M05_PIPELINE
--      snow stage copy app/.streamlit/config.toml @STREAMPUB.SUIVI.APP_STAGE/.streamlit/ --overwrite --no-auto-compress -c <connexion> --role DH_M05_PIPELINE
-- 3. Créer l'objet STREAMLIT
-- L'app lit uniquement les MARTS, SHOW DYNAMIC TABLES et SUIVI.RAFRAICHISSEMENTS.
-- Elle se rafraîchit chaque minute : elle garde WH_PIPELINE allumé tant qu'elle est ouverte.
-- StreamPub est une entreprise fictive ; toutes les données sont simulées.
-- ============================================================================
USE ROLE DH_M05_PIPELINE;
USE WAREHOUSE WH_PIPELINE;

CREATE STAGE IF NOT EXISTS STREAMPUB.SUIVI.APP_STAGE DIRECTORY = (ENABLE = TRUE) COMMENT = 'Code de l''app de suivi';

-- (étape 2 : copie des fichiers avec la CLI, voir ci-dessus)

CREATE STREAMLIT IF NOT EXISTS STREAMPUB.SUIVI.STREAMPUB_SUIVI
  FROM '@STREAMPUB.SUIVI.APP_STAGE'
  MAIN_FILE = 'streamlit_app.py'
  QUERY_WAREHOUSE = WH_PIPELINE
  TITLE = 'StreamPub · suivi du pipeline'
  COMMENT = 'Fraîcheur, santé du pipeline et performance des campagnes';
