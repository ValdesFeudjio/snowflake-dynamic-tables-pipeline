<p align="center">
  <img src="docs/images/banner.png" alt="Dynamic Tables Pipeline · DataHouz" width="100%">
</p>

<p align="center">
  <img alt="Snowflake" src="https://img.shields.io/badge/Snowflake-Dynamic%20Tables-29B5E8?logo=snowflake&logoColor=white">
  <img alt="Streamlit" src="https://img.shields.io/badge/Streamlit-in%20Snowflake-FF4B4B?logo=streamlit&logoColor=white">
  <img alt="Tests" src="https://img.shields.io/badge/tests-11%2F11%20OK-3DDC97">
  <img alt="Orchestration" src="https://img.shields.io/badge/orchestration-aucune%20task-0A1B36">
  <img alt="Licence" src="https://img.shields.io/badge/licence-MIT-lightgrey">
  <img alt="Langue" src="https://img.shields.io/badge/docs-fran%C3%A7ais-06121E">
</p>

<p align="center">
  <a href="#-le-cas-dentreprise">Le cas</a> ·
  <a href="#-larchitecture">Architecture</a> ·
  <a href="#-démarrage-rapide">Démarrage</a> ·
  <a href="#-les-6-preuves">Preuves</a> ·
  <a href="#-résultats-mesurés">Résultats</a> ·
  <a href="#-coûts-et-pause">Coûts</a> ·
  <a href="#-limites-et-alternatives">Limites</a>
</p>

<p align="center">
  🎬 <a href="https://www.youtube.com/watch?v=z14S8-0OSc0"><b>La vidéo complète de ce projet (28 min)</b></a>
</p>

---

## 🎯 Le cas d'entreprise

**StreamPub** *(régie publicitaire fictive)* affiche les publicités de 5 annonceurs sur des milliers de sites. Lundi, 9 h : le directeur commercial ouvre le tableau de bord des campagnes… et les chiffres s'arrêtent à 3 h du matin. Une étape du pipeline de nuit a pris du retard, et toutes les suivantes ont attendu.

> « Je veux des chiffres à jour toutes les 5 minutes, sans dépendre d'un enchaînement de jobs que personne ne comprend. »

<p align="center"><img src="docs/images/enonce.png" alt="L'énoncé" width="85%"></p>

**La réponse** : décrire **le résultat voulu** (un `SELECT`) et **la fraîcheur voulue** (`TARGET_LAG`), puis laisser Snowflake déduire l'ordre, rafraîchir les couches dans le bon ordre, et ne traiter que les nouvelles lignes.

---

## 🏗️ L'architecture

<p align="center"><img src="docs/images/architecture.png" alt="Architecture en 4 couches" width="100%"></p>

```mermaid
flowchart LR
    subgraph RAW["RAW · schéma BRUT"]
      I[("IMPRESSIONS<br/>10 M · doublons, sans campagne")]
      C[("CLICS")]
      K[("CAMPAGNES")]
      A[("ANNONCEURS")]
    end
    subgraph STG["STAGING · DOWNSTREAM"]
      IP["DT_IMPRESSIONS_PROPRES"]
      CP["DT_CLICS_PROPRES"]
    end
    subgraph INT["INTERMEDIATE · DOWNSTREAM"]
      CE["DT_CAMPAGNES_ENRICHIES"]
      EV["DT_EVENEMENTS"]
    end
    subgraph MRT["MARTS · la fraîcheur métier"]
      PH["DT_PERF_PAR_HEURE<br/>5 min · INCREMENTAL"]
      BA["DT_BILAN_ANNONCEURS<br/>10 min · INCREMENTAL"]
      TC["DT_TOP_CAMPAGNES<br/>10 min · FULL"]
      PA["DT_PERF_PAR_PAYS_APPAREIL<br/>10 min · INCREMENTAL"]
    end
    I --> IP --> EV
    C --> CP --> EV
    K --> CE
    A --> CE
    EV --> PH
    CE --> PH
    PH --> BA
    PH --> TC
    IP --> PA
    CP --> PA
    CE --> PA
    MRT --> APP["App Streamlit<br/>suivi du pipeline"]
```

| Couche | Ce qu'elle fait | Fraîcheur |
|---|---|---|
| **RAW** (`BRUT`) | Les données telles qu'elles arrivent, jamais modifiées : 1 % de doublons, 0,5 % d'impressions sans campagne | — |
| **STAGING** | Une source → une table propre : `DISTINCT` et filtre des lignes sans campagne | `DOWNSTREAM` |
| **INTERMEDIATE** | Le référentiel (campagne + annonceur) et un flux unique d'événements | `DOWNSTREAM` |
| **MARTS** | Ce que lit le métier : performance horaire, bilan du jour, top 5, pays × appareil | **5 ou 10 minutes** |

### Les choix d'architecte

- **Le métier fixe le rythme en haut, Snowflake fait suivre le reste.** Seules les tables MARTS portent une fraîcheur chiffrée. Les couches du dessous sont en `DOWNSTREAM` : elles se rafraîchissent seulement quand une table au-dessus en a besoin.
- **Aucun ordre écrit nulle part.** Snowflake lit les `FROM` de chaque `SELECT` et en déduit le graphe des dépendances (le DAG).
- **INCREMENTAL partout où c'est possible.** Une somme se met à jour avec les seules nouvelles lignes. Un classement (`RANK`) doit être recalculé en entier : `DT_TOP_CAMPAGNES` est en `FULL`, **volontairement**, et c'est la 5ᵉ preuve.
- **TARGET_LAG est une cible, pas une garantie.** Snowflake s'efforce de la tenir ; on **mesure** la fraîcheur réelle (preuve 6 et application).
- **Moindre privilège.** Un rôle dédié, `DH_M05_PIPELINE`, possède la base et le warehouse ; pas d'`ACCOUNTADMIN` au quotidien.

---

## 📁 Le dépôt

```
snowflake-dynamic-tables-pipeline/
├── sql/
│   ├── 00_setup.sql          rôle, warehouse XSMALL, base STREAMPUB, schémas BRUT / PIPELINE / SUIVI
│   ├── 01_raw_sources.sql    4 tables brutes, procédure ARRIVAGE, 10 M d'impressions + doublons
│   ├── 02_staging.sql        2 Dynamic Tables : nettoyer chaque source
│   ├── 03_intermediate.sql   2 Dynamic Tables : assembler
│   ├── 04_marts.sql          4 Dynamic Tables : servir le métier
│   ├── 05_monitoring.sql     la vue SUIVI.RAFRAICHISSEMENTS (historique en clair)
│   ├── 06_demo_live.sql      les 6 preuves, requête par requête
│   ├── 07_tests.sql          11 contrôles de non-régression
│   ├── 08_deploy_app.sql     l'application de suivi
│   ├── 90_pause.sql          arrêter les rafraîchissements automatiques
│   └── 99_cleanup.sql        tout supprimer (commenté)
├── app/                      application Streamlit in Snowflake
└── docs/images/              bannière, énoncé, architecture, captures de l'app (16:9)
```

---

## 🚀 Démarrage rapide

**Prérequis** : un compte Snowflake (l'essai gratuit suffit) et un utilisateur qui hérite de `USERADMIN`, `SECURITYADMIN` et `SYSADMIN`. Pour l'app : la [Snowflake CLI](https://docs.snowflake.com/en/developer-guide/snowflake-cli/index).

```bash
# Les couches, dans l'ordre (01 dure environ 30 s en XSMALL)
for f in 00_setup 01_raw_sources 02_staging 03_intermediate 04_marts 05_monitoring 07_tests; do
  snow sql -c <votre_connexion> -f sql/$f.sql
done

# L'application de suivi
snow sql -c <votre_connexion> --role DH_M05_PIPELINE -q "CREATE STAGE IF NOT EXISTS STREAMPUB.SUIVI.APP_STAGE DIRECTORY=(ENABLE=TRUE);"
snow stage copy app/streamlit_app.py       @STREAMPUB.SUIVI.APP_STAGE/            --overwrite --no-auto-compress -c <votre_connexion> --role DH_M05_PIPELINE
snow stage copy app/.streamlit/config.toml @STREAMPUB.SUIVI.APP_STAGE/.streamlit/ --overwrite --no-auto-compress -c <votre_connexion> --role DH_M05_PIPELINE
snow sql -c <votre_connexion> -f sql/08_deploy_app.sql

# ⚠️ Après usage : sinon les MARTS rallument le warehouse toutes les 5 à 10 minutes
snow sql -c <votre_connexion> -f sql/90_pause.sql
```

Puis Snowsight › **Projects › Streamlit › STREAMPUB_SUIVI**, et **Monitoring › Dynamic Tables › DT_BILAN_ANNONCEURS › Graph** pour voir le DAG.

<table>
  <tr>
    <td><img src="docs/images/app_kpis.png" alt="Performance du jour"><p align="center"><b>Aujourd'hui</b> · fraîcheur mesurée, KPI, CA horaire, top 5</p></td>
    <td><img src="docs/images/app_ou.png" alt="Pays et appareils"><p align="center"><b>Où les campagnes marchent</b> · pays × appareil</p></td>
  </tr>
</table>

---

## 🧪 Les 6 preuves

À jouer dans l'ordre avec [`06_demo_live.sql`](sql/06_demo_live.sql) :

| # | Preuve | Ce qu'on voit |
|---|---|---|
| 1 | Les défauts du brut | 10 099 474 impressions, dont **99 474 doublons** et **50 295 sans campagne** |
| 2 | 8 tables, 8 `SELECT` | Aucune task, aucun stream, aucun `MERGE` |
| 3 | Le DAG | Snowflake a compris l'ordre tout seul (Snowsight › Graph) |
| 4 | La cascade incrémentale | 200 000 nouvelles impressions : les couches se rafraîchissent **dans l'ordre**, en ne traitant que les nouvelles lignes |
| 5 | INCREMENTAL contre FULL | Le bilan garde 15 lignes et en remplace 5 ; le classement recalcule ses 20 lignes |
| 6 | Le pilote automatique | `NO_DATA` quand rien n'a changé ; `TARGET_LAG` passé à 1 minute en une ligne ; rafraîchissement `SCHEDULED` ; fraîcheur mesurée ; pause et reprise |

---

## 📊 Résultats mesurés

Exécution du **28 novembre 2026** · compte d'essai Enterprise · AWS · warehouse **XSMALL**.

| Mesure | Valeur |
|---|---|
| Données brutes chargées (01) | 10 099 474 impressions · 327 254 clics, en **≈ 30 s** |
| Après nettoyage (STAGING) | 9 950 220 impressions · 323 995 clics : 0 doublon, 0 ligne sans campagne |
| Cascade après 200 000 nouvelles impressions | STAGING 2,1 s → INTERMEDIATE 1,0 s → MARTS 1,9 s : **≈ 5 s de bout en bout** |
| Lignes traitées par la cascade | 199 015 impressions, 6 556 clics, 20 lignes horaires mises à jour (sur 1 460) |
| Référentiel inchangé | `NO_DATA` : rien recalculé |
| Bilan (INCREMENTAL) contre top (FULL) | 15 lignes gardées, 5 remplacées · contre 20 supprimées, 20 recréées |
| Fraîcheur mesurée, cible 1 minute | **5 s** de retard |
| Tests | **11 / 11 OK** : aucune impression ni aucun clic perdu entre les couches, agrégats cohérents, modes et fraîcheurs conformes |

---

## ✅ Les tests

[`07_tests.sql`](sql/07_tests.sql) rafraîchit tout le pipeline au même instant, puis vérifie :

| Test | Contrôle |
|---|---|
| T01, T02 | STAGING : aucun doublon, aucune impression sans campagne |
| T03, T04 | STAGING = les événements uniques du brut, ni plus ni moins |
| T05, T06 | Aucune impression ni aucun clic perdu jusqu'aux MARTS |
| T07, T08 | Le bilan et la vue pays × appareil retombent sur la performance horaire (volumes et CA) |
| T09 | Le top du jour a au plus 5 rangs |
| T10, T11 | 7 tables en INCREMENTAL, 1 en FULL ; 4 tables en DOWNSTREAM |

---

## 💰 Coûts et pause

- Tout tourne sur un warehouse **XSMALL** qui s'arrête après 60 s sans travail.
- **Une Dynamic Table active rafraîchit toute seule** : tant que les MARTS sont actives, le warehouse se rallume toutes les 5 à 10 minutes (ou toutes les minutes après la preuve 6). **Lancez [`90_pause.sql`](sql/90_pause.sql) après usage.**
- L'application se rafraîchit chaque minute : fermez-la après usage.
- Tout supprimer : [`99_cleanup.sql`](sql/99_cleanup.sql), commenté exprès.

---

## 🧭 Limites et alternatives

- **Streams et tasks** restent le bon choix quand il faut un contrôle fin : logique procédurale, appels externes, ordre imposé, actions déclenchées. Les Dynamic Tables brillent quand le résultat se décrit par un `SELECT`.
- **dbt** peut générer ces mêmes Dynamic Tables (matérialisation `dynamic_table`) et y ajouter tests, documentation et lignage versionnés.
- **Toutes les requêtes ne sont pas incrémentales** : fonctions de fenêtre, certains `DISTINCT` ou jointures complexes forcent le mode FULL. Vérifier le `refresh_mode` réellement retenu.
- **Les données sont simulées** : les volumes et les durées valent pour ce jeu, ce warehouse et ce jour.

📚 [Dynamic Tables](https://docs.snowflake.com/en/user-guide/dynamic-tables-about) · [Target lag](https://docs.snowflake.com/en/user-guide/dynamic-tables-target-lag) · [Refresh modes](https://docs.snowflake.com/en/user-guide/dynamic-tables-refresh) · [Streamlit in Snowflake](https://docs.snowflake.com/en/developer-guide/streamlit/about-streamlit)

---

<p align="center">
  <sub>Un projet <b>DataHouz</b> · par <a href="https://www.linkedin.com/in/valdes-feudjio/">Valdes Feudjio</a>, Senior Data Engineer, à titre personnel · <a href="https://www.youtube.com/@datahouz">youtube.com/@datahouz</a><br>
  StreamPub est une entreprise fictive ; toutes les données sont simulées.<br>
  DataHouz est un projet personnel de partage de connaissances, indépendant de tout employeur. Snowflake et Streamlit sont des marques de leurs propriétaires respectifs.</sub>
</p>
