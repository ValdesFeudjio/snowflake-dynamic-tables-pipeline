"""StreamPub · app de suivi du pipeline (Mission 05, Dynamic Tables).

Streamlit in Snowflake. Reproduit la maquette validée par Valdes le 23 nov. 2026
(même mise en page, mêmes couleurs) avec les vraies données des tables MARTS
et de la vue STREAMPUB.SUIVI.RAFRAICHISSEMENTS.

Créer l'app (Snowsight) :
  Projects › Streamlit › + Streamlit App
    nom : STREAMPUB_SUIVI · base : STREAMPUB · schéma : SUIVI · warehouse : WH_PIPELINE
  coller ce fichier à la place du code d'exemple, puis Run.
  Le thème : ajouter le fichier .streamlit/config.toml du même dossier (Edit › Files).

Attention : avec « Actualiser toutes les 60 s » coché, l'app interroge Snowflake
chaque minute et garde WH_PIPELINE allumé tant qu'elle est ouverte.
"""
import datetime as dt
import html
import re
import time

import streamlit as st
from snowflake.snowpark.context import get_active_session

# --- La charte (identique à la maquette et au schéma d'architecture) ----------
FOND, PANNEAU, CARTE, CHAMP = "#06122A", "#0A1B36", "#0E2548", "#102A52"
TEXTE, TEXTE2, DOUX = "#F4FAFF", "#D6EAF8", "#9CC3E6"
BLEU, AMBRE, VERT, JAUNE = "#6FD3FF", "#FFC857", "#7CF0C0", "#FFD400"
MONO = "'JetBrains Mono', ui-monospace, monospace"

st.set_page_config(page_title="StreamPub · suivi du pipeline", layout="wide")
session = get_active_session()
session.sql("ALTER SESSION SET TIMEZONE = 'Europe/Paris'").collect()

st.markdown("""
<style>
@import url('https://fonts.googleapis.com/css2?family=Outfit:wght@400;500;600;700;800&family=JetBrains+Mono:wght@400;500;600&display=swap');
html, body, .stApp, [data-testid="stAppViewContainer"] { background: #06122A; color: #F4FAFF;
  font-family: Outfit, system-ui, sans-serif; }
[data-testid="stHeader"] { background: transparent; }
/* Largeurs fixes : la page fait 1080 px, centrée ; la barre latérale 300 px */
.block-container, [data-testid="stMainBlockContainer"] { max-width: 1144px !important; min-width: 1144px;
  padding: 32px 32px 56px !important; margin: 0 auto; }
[data-testid="stAppViewContainer"] section.main, [data-testid="stMain"] { overflow-x: auto; }
section[data-testid="stSidebar"] { width: 300px !important; min-width: 300px !important; max-width: 300px !important; }
[data-testid="stSidebar"] { background: #0A1B36; border-right: 1px solid rgba(111,211,255,0.18); }
[data-testid="stSidebar"] > div { padding: 32px 24px; }
.stDateInput label p, .stMultiSelect label p { font-size: 13px; font-weight: 600; color: #9CC3E6;
  text-transform: uppercase; letter-spacing: 0.08em; }
[data-baseweb="input"], [data-baseweb="select"] > div { background: #102A52 !important;
  border: 1px solid rgba(111,211,255,0.35) !important; border-radius: 10px !important; min-height: 44px; }
[data-baseweb="input"] input { color: #F4FAFF; font-family: Outfit, sans-serif; font-size: 15px; }
[data-baseweb="tag"] { background: rgba(111,211,255,0.14) !important; border: 1px solid rgba(111,211,255,0.4);
  border-radius: 999px !important; color: #F4FAFF !important; font-size: 14px; font-weight: 500; }
.stCheckbox label p { font-size: 15px; color: #F4FAFF; }
.sp table { border-collapse: collapse; width: 100%; }
.sp th { font-weight: 600; text-align: left; }
.sp h1, .sp h2 { font-family: Outfit, system-ui, sans-serif; padding: 0; }
.sp { width: 1080px; }
.sp h1, .sp h2, .sp h3, .sp span, .sp th, .sp td { white-space: nowrap; }
.sp .nw { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
</style>
""", unsafe_allow_html=True)


# --- Outils --------------------------------------------------------------------
def q(sql, params=None):
    return session.sql(sql, params=params).collect() if params else session.sql(sql).collect()


def e(x):
    return html.escape(str(x))


def nb(x):
    return f"{(x or 0):,.0f}".replace(",", " ")


def eur(x):
    return f"{(x or 0):,.2f}".replace(",", " ").replace(".", ",") + " €"


def pct(a, b):
    return (f"{100 * a / b:.2f}".replace(".", ",") + " %") if b else "—"


def age_txt(sec):
    if sec is None:
        return "—"
    return f"{int(sec)} s" if sec < 60 else f"{int(sec // 60)} min"


def lag_sec(txt):
    m = re.match(r"\s*(\d+)\s*(second|minute|hour|day)", str(txt or ""), re.I)
    if not m:
        return None
    return int(m.group(1)) * {"second": 1, "minute": 60, "hour": 3600, "day": 86400}[m.group(2).lower()]


def lag_court(sec):
    return f"{sec} s" if sec < 60 else (f"{sec // 60} min" if sec < 3600 else f"{sec // 3600} h")


def j(*parts):
    """Assemble du HTML sur une seule ligne (sinon Markdown prend les retraits pour du code)."""
    return "".join(parts)


def tete_section(titre, source, empile=False):
    """Titre + source sur une ligne ; empilés (source dessous) dans les cartes étroites."""
    sens = "flex-direction:column;gap:4px;" if empile else "justify-content:space-between;align-items:baseline;gap:16px;"
    return j(f'<div style="display:flex;{sens}">',
             f'<h2 style="margin:0;font-size:20px;font-weight:700;color:{TEXTE};">{titre}</h2>',
             f'<span style="font-family:{MONO};font-size:13px;color:{DOUX};">{source}</span></div>')


CADRE = f"padding:24px;border-radius:16px;background:{CARTE};border:1px solid rgba(111,211,255,0.22);"

# --- Barre latérale ----------------------------------------------------------------
annonceurs = [(r["ANNONCEUR"], r["SECTEUR"]) for r in
              q("SELECT ANNONCEUR, SECTEUR FROM STREAMPUB.BRUT.ANNONCEURS ORDER BY ANNONCEUR_ID")]
aujourdhui = q("SELECT CURRENT_DATE() AS D")[0]["D"]

with st.sidebar:
    st.markdown(j('<div style="display:flex;flex-direction:column;gap:4px;margin-bottom:12px;">',
                  f'<div style="font-size:22px;font-weight:800;letter-spacing:0.02em;color:{TEXTE};">StreamPub</div>',
                  f'<div style="font-size:14px;color:{DOUX};">Tableau de bord des campagnes</div></div>'),
                unsafe_allow_html=True)
    jour = st.date_input("Jour", value=aujourdhui, format="DD/MM/YYYY")
    choix = st.multiselect("Annonceurs", [a for a, _ in annonceurs], default=[a for a, _ in annonceurs])
    TOUTES = "Toutes les campagnes"
    campagnes = [r["CAMPAGNE"] for r in q(
        "SELECT CAMPAGNE, ANNONCEUR FROM STREAMPUB.PIPELINE.DT_CAMPAGNES_ENRICHIES ORDER BY ANNONCEUR, CAMPAGNE")
        if not choix or r["ANNONCEUR"] in choix]
    campagne = st.selectbox("Campagne (pays et appareils)", [TOUTES] + campagnes)
    auto = st.checkbox("Actualiser toutes les 60 s", value=True)
    st.markdown(j('<div style="margin-top:28px;padding:16px;border-radius:12px;border:1px solid rgba(124,240,192,0.45);',
                  'background:rgba(10,48,40,0.55);display:flex;flex-direction:column;gap:6px;">',
                  f'<div style="font-size:13px;font-weight:700;color:{VERT};text-transform:uppercase;letter-spacing:0.08em;">Le contrat de fraîcheur</div>',
                  f'<div style="font-size:14px;line-height:1.45;color:{TEXTE2};">Aucune task, aucun orchestrateur. ',
                  "Chaque table MARTS a un TARGET_LAG : Snowflake s'engage à le tenir.</div></div>"),
                unsafe_allow_html=True)

choix = choix or [a for a, _ in annonceurs]
marques = ",".join(["?"] * len(choix))

# --- Les données -------------------------------------------------------------------
bilan = {r["ANNONCEUR"]: r for r in q(
    f"""SELECT ANNONCEUR, SUM(IMPRESSIONS) AS IMPRESSIONS, SUM(CLICS) AS CLICS,
               SUM(CA_EUR) AS CA_EUR, SUM(MARGE_EUR) AS MARGE_EUR
        FROM STREAMPUB.PIPELINE.DT_BILAN_ANNONCEURS
        WHERE JOUR = ? AND ANNONCEUR IN ({marques}) GROUP BY ANNONCEUR""", [jour] + choix)}
tot = {k: sum((r[k] or 0) for r in bilan.values()) for k in ("IMPRESSIONS", "CLICS", "CA_EUR", "MARGE_EUR")}

par_heure = {r["H"]: r["CA"] or 0 for r in q(
    f"""SELECT HOUR(HEURE) AS H, SUM(CA_EUR) AS CA FROM STREAMPUB.PIPELINE.DT_PERF_PAR_HEURE
        WHERE HEURE::DATE = ? AND ANNONCEUR IN ({marques}) GROUP BY 1""", [jour] + choix)}

top = q(f"""SELECT RANG, CAMPAGNE, MARGE_EUR FROM STREAMPUB.PIPELINE.DT_TOP_CAMPAGNES
            WHERE JOUR = ? AND ANNONCEUR IN ({marques}) ORDER BY RANG LIMIT 5""", [jour] + choix)

heure_courante = q("SELECT HOUR(CURRENT_TIMESTAMP()) AS H")[0]["H"]

# La veille à la même heure (heures terminées), pour les évolutions des KPI
veille = jour - dt.timedelta(days=1)
if jour == aujourdhui:
    cond_h, h_lim = "HOUR(HEURE) < ?", heure_courante
else:
    cond_h, h_lim = "HOUR(HEURE) <= ?", 23
comp = {r["J"]: r for r in q(
    f"""SELECT HEURE::DATE AS J, SUM(IMPRESSIONS) AS IMPRESSIONS, SUM(CLICS) AS CLICS,
               SUM(CA_EUR) AS CA_EUR, SUM(MARGE_EUR) AS MARGE_EUR
        FROM STREAMPUB.PIPELINE.DT_PERF_PAR_HEURE
        WHERE HEURE::DATE IN (?, ?) AND {cond_h} AND ANNONCEUR IN ({marques}) GROUP BY 1""",
    [jour, veille, h_lim] + choix)}

# L'évolution sur 7 jours
evol = q(f"""SELECT HEURE::DATE AS J, SUM(IMPRESSIONS) AS IMPRESSIONS, SUM(CLICS) AS CLICS, SUM(CA_EUR) AS CA_EUR
             FROM STREAMPUB.PIPELINE.DT_PERF_PAR_HEURE
             WHERE HEURE::DATE BETWEEN ? AND ? AND ANNONCEUR IN ({marques})
             GROUP BY 1 ORDER BY 1""", [jour - dt.timedelta(days=6), jour] + choix)

# Où les campagnes marchent : pays × appareil
filtre_cmp, p_cmp = ("AND CAMPAGNE = ?", [campagne]) if campagne != TOUTES else ("", [])
SRC_PA = "STREAMPUB.PIPELINE.DT_PERF_PAR_PAYS_APPAREIL"
WHERE_PA = f"WHERE HEURE::DATE = ? AND ANNONCEUR IN ({marques}) {filtre_cmp}"
P_PA = [jour] + choix + p_cmp
AGG = "SUM(IMPRESSIONS) AS IMPRESSIONS, SUM(CLICS) AS CLICS, SUM(CA_EUR) AS CA_EUR, SUM(MARGE_EUR) AS MARGE_EUR"
par_pays = q(f"SELECT PAYS, {AGG} FROM {SRC_PA} {WHERE_PA} GROUP BY PAYS ORDER BY CA_EUR DESC", P_PA)
par_app = q(f"SELECT APPAREIL, {AGG} FROM {SRC_PA} {WHERE_PA} GROUP BY APPAREIL ORDER BY IMPRESSIONS DESC", P_PA)
croise = q(f"SELECT PAYS, APPAREIL, {AGG} FROM {SRC_PA} {WHERE_PA} GROUP BY PAYS, APPAREIL", P_PA)

q("SHOW DYNAMIC TABLES IN SCHEMA STREAMPUB.PIPELINE")
dts = {r["NOM"]: r for r in q(
    """SELECT "name" AS NOM, "target_lag" AS LAG, "refresh_mode" AS MODE, "scheduling_state" AS ETAT,
              DATEDIFF('second', "data_timestamp", CURRENT_TIMESTAMP()) AS AGE
       FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))""")}

historique = q("""SELECT DEBUT, TABLE_DYNAMIQUE, DECLENCHEMENT, MODE, ETAT, LIGNES_AJOUTEES, DUREE_MS
                  FROM STREAMPUB.SUIVI.RAFRAICHISSEMENTS
                  WHERE DEBUT_TS IS NOT NULL
                  ORDER BY DEBUT_TS DESC LIMIT 7""")


def fraicheur(nom):
    """(texte de l'âge, délai cible en s ou None, contrat tenu ?)"""
    d = dts.get(nom)
    if not d:
        return "—", None, False
    cible = lag_sec(d["LAG"])
    return age_txt(d["AGE"]), cible, (cible is not None and d["AGE"] is not None and d["AGE"] <= cible)


# --- 0. En-tête ----------------------------------------------------------------------
age_pf, cible_pf, ok_pf = fraicheur("DT_PERF_PAR_HEURE")
c_badge = VERT if ok_pf else AMBRE
fond_badge = "rgba(10,48,40,0.6)" if ok_pf else "rgba(60,44,10,0.6)"
verdict = "respecté" if ok_pf else "dépassé"
contrat = f"contrat {lag_court(cible_pf)} {verdict}" if cible_pf else "contrat inconnu"
entete = j(
    '<header style="display:flex;align-items:flex-end;justify-content:space-between;gap:16px;">',
    '<div style="display:flex;flex-direction:column;gap:6px;">',
    f'<div style="font-size:13px;font-weight:600;color:{DOUX};text-transform:uppercase;letter-spacing:0.14em;">Streamlit in Snowflake</div>',
    f'<h1 style="margin:0;font-size:34px;font-weight:800;color:{TEXTE};">Performance des campagnes</h1></div>',
    f'<div style="display:flex;align-items:center;gap:10px;flex:0 0 auto;padding:10px 16px;border-radius:999px;border:1px solid {c_badge};background:{fond_badge};">',
    f'<span aria-hidden="true" style="width:10px;height:10px;border-radius:50%;background:{c_badge};"></span>',
    f'<span style="font-size:15px;font-weight:600;color:{TEXTE};">Données d\'il y a <span style="font-family:{MONO};">{age_pf}</span> · {contrat}</span>',
    '</div></header>')

# --- 1. KPI du jour ----------------------------------------------------------------
def variation(cle):
    """Évolution par rapport à la veille, sur les mêmes heures terminées."""
    a, b = comp.get(jour), comp.get(veille)
    if not a or not b:
        return f'<div style="font-size:13px;color:{DOUX};">pas de comparaison</div>'
    if cle == "TAUX":
        va = 100 * (a["CLICS"] or 0) / (a["IMPRESSIONS"] or 1)
        vb = 100 * (b["CLICS"] or 0) / (b["IMPRESSIONS"] or 1)
        d, unite = va - vb, " pt"
    else:
        if not b[cle]:
            return f'<div style="font-size:13px;color:{DOUX};">pas de comparaison</div>'
        d, unite = 100 * ((a[cle] or 0) - b[cle]) / b[cle], " %"
    fleche, c = ("▲", VERT) if d >= 0 else ("▼", AMBRE)
    txt = f"{abs(d):.1f}".replace(".", ",")
    return (f'<div style="display:flex;flex-direction:column;gap:2px;font-size:13px;">'
            f'<span style="color:{c};font-weight:600;">{fleche} {txt}{unite}</span>'
            f'<span style="color:{DOUX};">vs hier, même heure</span></div>')


kpis = [("Impressions", nb(tot["IMPRESSIONS"]), "IMPRESSIONS"), ("Clics", nb(tot["CLICS"]), "CLICS"),
        ("Taux de clic", pct(tot["CLICS"], tot["IMPRESSIONS"]), "TAUX"),
        ("Chiffre d'affaires", eur(tot["CA_EUR"]), "CA_EUR"), ("Marge", eur(tot["MARGE_EUR"]), "MARGE_EUR")]
lag_bilan = lag_court(lag_sec(dts["DT_BILAN_ANNONCEURS"]["LAG"]) or 0) if "DT_BILAN_ANNONCEURS" in dts else "—"
bloc_kpi = j(
    '<section style="display:flex;flex-direction:column;gap:14px;">',
    tete_section("Aujourd'hui" if jour == aujourdhui else jour.strftime("%d/%m/%Y"),
                 f"MARTS · DT_BILAN_ANNONCEURS · {lag_bilan}"),
    '<div style="display:grid;grid-template-columns:repeat(5,200px);gap:20px;">',
    *[j(f'<div style="box-sizing:border-box;width:200px;height:142px;padding:18px 18px;border-radius:14px;background:{CARTE};border:1px solid rgba(111,211,255,0.22);display:flex;flex-direction:column;gap:8px;">',
        f'<div style="font-size:14px;color:{DOUX};font-weight:500;">{lbl}</div>',
        f'<div class="nw" style="font-family:{MONO};font-size:22px;font-weight:600;color:{TEXTE};">{e(val)}</div>',
        variation(cle), '</div>')
      for lbl, val, cle in kpis],
    '</div></section>')

# --- 2. Courbe horaire + Top 5 -------------------------------------------------------
maxi = max(par_heure.values(), default=0) or 1
barres = []
for h in range(24):
    haut = max(2, round(100 * par_heure.get(h, 0) / maxi)) if par_heure.get(h) else 0
    en_cours = jour == aujourdhui and h == heure_courante
    couleur = "rgba(111,211,255,0.35)" if en_cours else BLEU
    barres.append(f'<div title="{h:02d} h · {e(eur(par_heure.get(h, 0)))}" '
                  f'style="flex:1 1 0;height:{haut}%;border-radius:4px 4px 0 0;background:{couleur};"></div>')
lag_pf = lag_court(cible_pf) if cible_pf else "—"
bloc_courbe = j(
    f'<div style="box-sizing:border-box;flex:0 0 640px;width:640px;{CADRE}display:flex;flex-direction:column;gap:16px;">',
    tete_section("Chiffre d'affaires, heure par heure", f"MARTS · DT_PERF_PAR_HEURE · {lag_pf}"),
    '<div role="img" aria-label="Histogramme du chiffre d\'affaires par heure" style="height:240px;display:flex;align-items:flex-end;gap:6px;padding:0 4px;border-bottom:1px solid rgba(111,211,255,0.3);">',
    *barres, '</div>',
    f'<div style="display:flex;justify-content:space-between;font-family:{MONO};font-size:12px;color:{DOUX};">',
    '<span>00 h</span><span>06 h</span><span>12 h</span><span>18 h</span><span>23 h</span></div>',
    f'<div style="font-size:13px;color:{DOUX};">' +
    ("La dernière heure (claire) est en cours de remplissage." if jour == aujourdhui else "Journée terminée.") +
    '</div></div>')

lignes_top = [j(
    '<div style="display:flex;align-items:center;gap:14px;padding:12px 14px;border-radius:10px;background:rgba(111,211,255,0.07);">',
    f'<span style="width:32px;height:32px;flex:0 0 32px;border-radius:8px;background:{JAUNE};color:{PANNEAU};font-weight:800;display:flex;align-items:center;justify-content:center;">{r["RANG"]}</span>',
    f'<span class="nw" style="flex:1 1 auto;min-width:0;font-size:15px;font-weight:500;color:{TEXTE};">{e(r["CAMPAGNE"])}</span>',
    f'<span style="font-family:{MONO};font-size:14px;color:{VERT};">{e(eur(r["MARGE_EUR"]))}</span></div>')
    for r in top] or [f'<div style="font-size:14px;color:{DOUX};">Pas encore de classement pour ce jour.</div>']
mode_top = dts.get("DT_TOP_CAMPAGNES", {"MODE": "FULL"})["MODE"]
bloc_top = j(
    f'<div style="box-sizing:border-box;flex:0 0 416px;width:416px;{CADRE}display:flex;flex-direction:column;gap:16px;">',
    tete_section("Top 5 des campagnes", f"MARTS · DT_TOP_CAMPAGNES · {e(mode_top)}", empile=True),
    '<div style="display:flex;flex-direction:column;gap:10px;">', *lignes_top, '</div></div>')

bloc_2 = j('<section style="display:flex;gap:24px;">', bloc_courbe, bloc_top, '</section>')

# --- 2 bis. Où les campagnes marchent (DT_PERF_PAR_PAYS_APPAREIL) ----------------------
def taux(r):
    return 100 * (r["CLICS"] or 0) / r["IMPRESSIONS"] if r["IMPRESSIONS"] else 0


def barre(largeur, couleur=BLEU):
    return j('<div style="height:8px;border-radius:4px;background:rgba(111,211,255,0.10);">',
             f'<div style="width:{largeur}%;height:8px;border-radius:4px;background:{couleur};"></div></div>')


tot_imp_pa = sum((r["IMPRESSIONS"] or 0) for r in par_app) or 1
max_ca_pays = max([(r["CA_EUR"] or 0) for r in par_pays] or [0]) or 1
lignes_pays = [j(
    '<div style="display:flex;flex-direction:column;gap:6px;">',
    '<div style="display:flex;align-items:center;gap:12px;">',
    f'<span style="width:28px;height:28px;flex:0 0 28px;border-radius:8px;background:{JAUNE};color:{PANNEAU};font-weight:800;display:flex;align-items:center;justify-content:center;font-size:14px;">{i + 1}</span>',
    f'<span style="flex:1 1 auto;min-width:0;font-size:15px;font-weight:600;color:{TEXTE};">{e(r["PAYS"])}</span>',
    f'<span style="font-family:{MONO};font-size:14px;color:{TEXTE};">{e(eur(r["CA_EUR"]))}</span></div>',
    barre(round(100 * (r["CA_EUR"] or 0) / max_ca_pays)),
    f'<div class="nw" style="font-family:{MONO};font-size:11px;color:{DOUX};">{nb(r["IMPRESSIONS"])} impressions · clic {pct(r["CLICS"], r["IMPRESSIONS"])}</div></div>')
    for i, r in enumerate(par_pays[:5])] or [f'<div style="font-size:14px;color:{DOUX};">Pas de données pour ce jour.</div>']

meilleur_app = max(par_app, key=taux)["APPAREIL"] if par_app else None
lignes_app = [j(
    '<div style="display:flex;flex-direction:column;gap:6px;">',
    '<div style="display:flex;align-items:baseline;gap:12px;">',
    f'<span style="flex:1 1 auto;min-width:0;font-size:15px;font-weight:600;color:{TEXTE};">{e(r["APPAREIL"])}</span>',
    f'<span style="font-family:{MONO};font-size:14px;color:{TEXTE};">{pct(r["IMPRESSIONS"], tot_imp_pa)}</span></div>',
    barre(round(100 * (r["IMPRESSIONS"] or 0) / tot_imp_pa), VERT if r["APPAREIL"] == meilleur_app else BLEU),
    f'<div class="nw" style="font-family:{MONO};font-size:12px;color:{VERT if r["APPAREIL"] == meilleur_app else DOUX};">',
    f'clic {pct(r["CLICS"], r["IMPRESSIONS"])} · {e(eur(r["CA_EUR"]))}',
    '</div>', (f'<div style="font-size:12px;font-weight:600;color:{VERT};">★ meilleur taux de clic</div>'
              if r["APPAREIL"] == meilleur_app else ''), '</div>')
    for r in par_app] or [f'<div style="font-size:14px;color:{DOUX};">Pas de données pour ce jour.</div>']

# La carte pays × appareil : plus la case est claire, plus le taux de clic est élevé
pays_ordre = [r["PAYS"] for r in par_pays]
app_ordre = [r["APPAREIL"] for r in par_app]
cases = {(r["PAYS"], r["APPAREIL"]): r for r in croise}
taux_cases = [taux(r) for r in croise if r["IMPRESSIONS"]]
t_min, t_max = (min(taux_cases), max(taux_cases)) if taux_cases else (0, 1)
meilleure = max(croise, key=taux) if croise else None
TDC = "padding:7px 4px;text-align:center;white-space:nowrap;"
entete_carte = j('<tr>', f'<th style="{TDC}"></th>',
                 *[f'<th style="{TDC}font-size:11px;color:{DOUX};font-weight:600;">{e(a)}</th>' for a in app_ordre], '</tr>')
lignes_carte = []
for p in pays_ordre:
    cellules = []
    for a in app_ordre:
        r = cases.get((p, a))
        if not r or not r["IMPRESSIONS"]:
            cellules.append(f'<td style="{TDC}color:{DOUX};">—</td>')
            continue
        k = (taux(r) - t_min) / ((t_max - t_min) or 1)
        fond = f"rgba(111,211,255,{0.10 + 0.75 * k:.2f})"
        c_txt = PANNEAU if k > 0.55 else TEXTE
        cadre = f"outline:2px solid {JAUNE};outline-offset:-2px;" if r is meilleure else ""
        cellules.append(f'<td style="{TDC}background:{fond};{cadre}font-family:{MONO};font-size:13px;color:{c_txt};border-radius:6px;">'
                        f'{pct(r["CLICS"], r["IMPRESSIONS"])}</td>')
    lignes_carte.append(j('<tr>', f'<td style="padding:7px 4px;font-size:13px;font-weight:600;color:{TEXTE};white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">{e(p)}</td>',
                          *cellules, '</tr>'))
phrase_meilleure = (f'Là où ça marche le mieux : <b style="color:{JAUNE};">{e(meilleure["APPAREIL"])} · {e(meilleure["PAYS"])}</b>, '
                    f'clic {pct(meilleure["CLICS"], meilleure["IMPRESSIONS"])}') if meilleure else "Pas de données pour ce jour."

portee = "toutes les campagnes" if campagne == TOUTES else e(campagne)
bloc_ou = j(
    '<section style="display:flex;flex-direction:column;gap:14px;">',
    tete_section("Où les campagnes marchent", f"MARTS · DT_PERF_PAR_PAYS_APPAREIL · {portee}"),
    '<div style="display:flex;gap:24px;">',
    f'<div style="box-sizing:border-box;flex:0 0 300px;width:300px;{CADRE}display:flex;flex-direction:column;gap:16px;">',
    f'<h3 style="margin:0;font-size:17px;font-weight:700;color:{TEXTE};">Top 5 des pays</h3>', *lignes_pays, '</div>',
    f'<div style="box-sizing:border-box;flex:0 0 300px;width:300px;{CADRE}display:flex;flex-direction:column;gap:16px;">',
    f'<h3 style="margin:0;font-size:17px;font-weight:700;color:{TEXTE};">Par appareil</h3>', *lignes_app, '</div>',
    f'<div style="box-sizing:border-box;flex:0 0 432px;width:432px;padding:24px 18px;border-radius:16px;background:{CARTE};border:1px solid rgba(111,211,255,0.22);display:flex;flex-direction:column;gap:12px;">',
    f'<h3 style="margin:0;font-size:17px;font-weight:700;color:{TEXTE};">Taux de clic, pays × appareil</h3>',
    '<table style="border-collapse:separate;border-spacing:3px;width:100%;table-layout:fixed;">',
    '<colgroup><col style="width:96px;"></colgroup>', entete_carte, *lignes_carte, '</table>',
    f'<div style="font-size:14px;color:{TEXTE2};">{phrase_meilleure}</div></div>',
    '</div></section>')

# --- 2 ter. L'évolution sur 7 jours ---------------------------------------------------
max_ca_j = max([(r["CA_EUR"] or 0) for r in evol] or [0]) or 1
JOURS = ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."]
colonnes_evol, precedent = [], None
for r in evol:
    en_cours = r["J"] == aujourdhui
    if precedent and precedent["CA_EUR"] and not en_cours:
        d = 100 * ((r["CA_EUR"] or 0) - precedent["CA_EUR"]) / precedent["CA_EUR"]
        delta = (f'<span style="color:{VERT if d >= 0 else AMBRE};">{"▲" if d >= 0 else "▼"} '
                 f'{abs(d):.1f}'.replace(".", ",") + ' %</span>')
    else:
        delta = f'<span style="color:{DOUX};">{"en cours" if en_cours else "—"}</span>'
    colonnes_evol.append(j(
        '<div style="flex:0 0 132px;width:132px;display:flex;flex-direction:column;align-items:center;gap:8px;">',
        f'<div style="font-family:{MONO};font-size:13px;color:{TEXTE};">{e(eur(r["CA_EUR"]))}</div>',
        '<div style="height:160px;width:100%;display:flex;align-items:flex-end;justify-content:center;">',
        f'<div style="width:60%;height:{max(2, round(100 * (r["CA_EUR"] or 0) / max_ca_j))}%;border-radius:6px 6px 0 0;',
        f'background:{"rgba(111,211,255,0.35)" if en_cours else BLEU};"></div></div>',
        f'<div style="font-size:13px;font-weight:600;color:{TEXTE};">{JOURS[r["J"].weekday()]} {r["J"].strftime("%d/%m")}</div>',
        f'<div style="font-family:{MONO};font-size:12px;">{delta}</div>',
        f'<div style="font-family:{MONO};font-size:12px;color:{DOUX};">clic {pct(r["CLICS"], r["IMPRESSIONS"])}</div></div>'))
    precedent = r
bloc_evol = j(
    f'<section style="{CADRE}display:flex;flex-direction:column;gap:16px;">',
    tete_section("L'évolution, jour par jour", "MARTS · DT_PERF_PAR_HEURE · 7 jours"),
    '<div style="display:flex;gap:16px;justify-content:space-between;">',
    *(colonnes_evol or [f'<div style="font-size:14px;color:{DOUX};">Pas encore d\'historique.</div>']), '</div>',
    f'<div style="font-size:13px;color:{DOUX};">Chiffre d\'affaires par jour, évolution par rapport à la veille. Le jour en cours (clair) n\'est pas comparé.</div>',
    '</section>')

# --- 3. Bilan par annonceur ---------------------------------------------------------
TD = "padding:12px;"
TDN = f"padding:12px;text-align:right;font-family:{MONO};color:{TEXTE2};"
TH = "padding:10px 12px;"
THN = "padding:10px 12px;text-align:right;"
lignes_bilan = []
for nom, secteur in annonceurs:
    if nom not in choix:
        continue
    r = bilan.get(nom)
    imp, clc = (r["IMPRESSIONS"] if r else 0), (r["CLICS"] if r else 0)
    lignes_bilan.append(j(
        '<tr style="border-top:1px solid rgba(111,211,255,0.14);">',
        f'<td style="{TD}font-weight:600;color:{TEXTE};">{e(nom)}</td>',
        f'<td style="{TD}color:{TEXTE2};">{e(secteur)}</td>',
        f'<td style="{TDN}">{nb(imp)}</td><td style="{TDN}">{nb(clc)}</td>',
        f'<td style="{TDN}">{pct(clc, imp)}</td>',
        f'<td style="{TDN}">{eur(r["CA_EUR"] if r else 0)}</td>',
        f'<td style="{TDN}color:{VERT};">{eur(r["MARGE_EUR"] if r else 0)}</td></tr>'))
mode_bilan = dts.get("DT_BILAN_ANNONCEURS", {"MODE": "INCREMENTAL"})["MODE"]
bloc_bilan = j(
    f'<section style="{CADRE}display:flex;flex-direction:column;gap:16px;">',
    tete_section("Bilan du jour par annonceur", f"MARTS · DT_BILAN_ANNONCEURS · {e(mode_bilan)}"),
    '<div style="overflow-x:auto;"><table style="width:100%;font-size:15px;">',
    f'<thead><tr style="color:{DOUX};font-size:13px;text-transform:uppercase;letter-spacing:0.06em;">',
    f'<th style="{TH}">Annonceur</th><th style="{TH}">Secteur</th><th style="{THN}">Impressions</th>',
    f'<th style="{THN}">Clics</th><th style="{THN}">Taux de clic</th><th style="{THN}">CA</th><th style="{THN}">Marge</th>',
    '</tr></thead><tbody>', *lignes_bilan, '</tbody></table></div></section>')

# --- 4. Le pipeline : 4 couches et le contrat --------------------------------------
COUCHES = [
    ("RAW", "Les données brutes", [("IMPRESSIONS", None, "arrivage continu"), ("CLICS", None, "arrivage continu"),
                                   ("CAMPAGNES · ANNONCEURS", None, "référentiel")]),
    ("STAGING", "Chaque source nettoyée", [("IMPRESSIONS PROPRES", "DT_IMPRESSIONS_PROPRES", None),
                                            ("CLICS PROPRES", "DT_CLICS_PROPRES", None)]),
    ("INTERMEDIATE", "Les pièces assemblées", [("CAMPAGNES ENRICHIES", "DT_CAMPAGNES_ENRICHIES", None),
                                               ("ÉVÉNEMENTS", "DT_EVENEMENTS", None)]),
    ("MARTS", "Ce que lit le métier", [("PERF PAR HEURE", "DT_PERF_PAR_HEURE", None),
                                       ("BILAN ANNONCEURS", "DT_BILAN_ANNONCEURS", None),
                                       ("TOP CAMPAGNES", "DT_TOP_CAMPAGNES", None),
                                       ("PAYS × APPAREIL", "DT_PERF_PAR_PAYS_APPAREIL", None)]),
]


def carte_table(libelle, dt, etat_fixe):
    if dt is None:
        bord = BLEU
        ligne_lag = "tables classiques" if "·" in libelle else "table classique"
        ligne_etat, c_etat = etat_fixe, DOUX
    else:
        d = dts.get(dt)
        age, cible, ok = fraicheur(dt)
        if d is None:
            bord, ligne_lag, ligne_etat, c_etat = AMBRE, "introuvable", "—", AMBRE
        elif str(d["LAG"]).upper() == "DOWNSTREAM":
            bord, ligne_lag = AMBRE, "DOWNSTREAM"
            ligne_etat, c_etat = f"il y a {age}", DOUX
        else:
            bord, ligne_lag = VERT, f"{lag_court(cible)} · {e(d['MODE'])}"
            ligne_etat = f"il y a {age} · " + ("✓ contrat" if ok else "⚠ hors contrat")
            c_etat = DOUX if ok else AMBRE
        if d is not None and str(d["ETAT"]).upper() != "ACTIVE":
            ligne_etat, c_etat = "suspendue", AMBRE
    return j(f'<div style="padding:10px 12px;border-radius:10px;background:{CHAMP};border:1.5px solid {bord};display:flex;flex-direction:column;gap:4px;">',
             f'<div class="nw" style="font-size:14px;font-weight:600;color:{TEXTE};">{e(libelle)}</div>',
             f'<div style="font-family:{MONO};font-size:12px;color:{bord};">{ligne_lag}</div>',
             f'<div class="nw" style="font-family:{MONO};font-size:12px;color:{c_etat};">{e(ligne_etat)}</div></div>')


bloc_pipeline = j(
    f'<section style="padding:24px;border-radius:16px;background:{PANNEAU};border:1px solid rgba(111,211,255,0.35);display:flex;flex-direction:column;gap:20px;">',
    '<div style="display:flex;flex-direction:column;gap:6px;">',
    f'<h2 style="margin:0;font-size:20px;font-weight:700;color:{TEXTE};">Le pipeline : qui suit qui</h2>',
    f'<div style="font-size:15px;color:{TEXTE2};">Les MARTS fixent la fraîcheur. STAGING et INTERMEDIATE sont en DOWNSTREAM : ',
    'elles se rafraîchissent quand une table au-dessus en a besoin.</div></div>',
    '<div style="display:grid;grid-template-columns:repeat(4,1fr);gap:16px;">',
    *[j('<div style="padding:16px;border-radius:14px;border:1px dashed rgba(111,211,255,0.4);display:flex;flex-direction:column;gap:12px;">',
        '<div style="display:flex;flex-direction:column;gap:2px;">',
        f'<div style="font-size:14px;font-weight:700;letter-spacing:0.18em;color:{DOUX};">{titre}</div>',
        f'<div style="font-size:13px;color:{DOUX};">{role}</div></div>',
        *[carte_table(*t) for t in tables], '</div>')
      for titre, role, tables in COUCHES],
    '</div></section>')

# --- 5. Historique des rafraîchissements --------------------------------------------
C_MODE = {"INCREMENTAL": BLEU, "FULL": AMBRE, "NO_DATA": DOUX}
TDM = "padding:11px 12px;"
lignes_hist = [j(
    f'<tr style="border-top:1px solid rgba(111,211,255,0.14);font-family:{MONO};">',
    f'<td style="{TDM}color:{TEXTE2};">{e(r["DEBUT"])}</td>',
    f'<td style="{TDM}font-weight:600;color:{TEXTE};">{e(r["TABLE_DYNAMIQUE"])}</td>',
    f'<td style="{TDM}color:{TEXTE2};">{e(r["DECLENCHEMENT"])}</td>',
    f'<td style="{TDM}color:{C_MODE.get(str(r["MODE"]), TEXTE2)};">{e(r["MODE"] or "—")}</td>',
    f'<td style="{TDM}color:{VERT if str(r["ETAT"]) == "SUCCEEDED" else AMBRE};">{e(r["ETAT"])}</td>',
    f'<td style="{TDM}text-align:right;color:{TEXTE2};">{nb(r["LIGNES_AJOUTEES"])}</td>',
    f'<td style="{TDM}text-align:right;color:{TEXTE2};">{nb(r["DUREE_MS"])} ms</td></tr>')
    for r in historique]
bloc_hist = j(
    f'<section style="{CADRE}display:flex;flex-direction:column;gap:16px;">',
    tete_section("Derniers rafraîchissements", "SUIVI.RAFRAICHISSEMENTS"),
    '<div style="overflow-x:auto;"><table style="width:100%;font-size:14px;">',
    f'<thead><tr style="color:{DOUX};font-size:12px;text-transform:uppercase;letter-spacing:0.06em;">',
    f'<th style="{TH}">Début</th><th style="{TH}">Table dynamique</th><th style="{TH}">Déclenchement</th>',
    f'<th style="{TH}">Mode</th><th style="{TH}">État</th><th style="{THN}">Lignes ajoutées</th><th style="{THN}">Durée</th>',
    '</tr></thead><tbody>', *lignes_hist, '</tbody></table></div></section>')

# --- La page -------------------------------------------------------------------------
st.markdown(j(f'<div class="sp" style="color:{TEXTE};font-family:Outfit,system-ui,sans-serif;display:flex;flex-direction:column;gap:32px;">',
              entete, bloc_kpi, bloc_2, bloc_ou, bloc_evol, bloc_bilan, bloc_pipeline, bloc_hist, '</div>'),
            unsafe_allow_html=True)

if auto:
    time.sleep(60)
    (getattr(st, "rerun", None) or st.experimental_rerun)()
