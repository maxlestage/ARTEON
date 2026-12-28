#!/usr/bin/env python3
"""Les œuvres des musées qui ont une API ouverte (outils/monde/api.json), relevées une fois par semaine
par .github/workflows/listes.yml : l'application lit quelques fichiers au lieu d'envoyer, depuis
chaque téléphone, des centaines de demandes au musée.

  python3 outils/listes_api.py <dossier> [musée…]

Écrit <dossier>/api/<musée>/<décalage>.json : {"oeuvres": [fiche, …]}, chaque fiche telle que le musée
la donne, réduite aux champs que lit l'application (« champs » du musée dans outils/monde/moisson.json).
<dossier>/api/etat.json garde la date, le nombre d'œuvres et l'empreinte. Une liste de moins de RECENTE
jours n'est pas refaite, sauf si sa description a changé ou si le musée est nommé ; une liste interrompue,
ou bien plus courte que la précédente, ne la remplace pas. Bibliothèque standard de Python seulement.
"""

import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

from listes_wikidata import contenu, ecrire

MONDE = Path(__file__).resolve().parent / "monde"
RECENTE = 5
ENTETES = {"User-Agent": "museum-lists/1.0 (weekly open data list)", "Accept": "application/json"}


def demander(adresse, delai):
    """La réponse du musée ; l'attente qu'il demande (Retry-After) est respectée."""
    for attente in (5, 30, 120, None):
        try:
            with urllib.request.urlopen(urllib.request.Request(adresse, headers=ENTETES), timeout=delai) as r:
                return json.loads(r.read())
        except (OSError, ValueError) as erreur:
            if attente is None or getattr(erreur, "code", 0) in (400, 401, 403, 404, 410):
                raise OSError(f"{adresse[:90]}… : {erreur}") from erreur
            voulu = (getattr(erreur, "headers", None) or {}).get("Retry-After") or ""
            time.sleep(max(attente, min(int(voulu), 900) if voulu.isdigit() else 0))


def lire(valeur, chemin):
    """« a.0.b » dans une réponse, ou None."""
    for pas in chemin.split("."):
        if isinstance(valeur, list):
            valeur = valeur[int(pas)] if pas.isdigit() and int(pas) < len(valeur) else None
        else:
            valeur = valeur.get(pas) if isinstance(valeur, dict) else None
    return valeur


def ranger(fiche, chemin, valeur):
    """Remet `valeur` à sa place (« a.0.b ») dans la fiche réduite."""
    pas = chemin.split(".")
    for ici, suivant in zip(pas, pas[1:] + [None]):
        vide = valeur if suivant is None else [] if suivant.isdigit() else {}
        if isinstance(fiche, list):
            fiche.extend([None] * (int(ici) + 1 - len(fiche)))
            if fiche[int(ici)] is None:
                fiche[int(ici)] = vide
            fiche = fiche[int(ici)]
        else:
            fiche = fiche.setdefault(ici, vide)


def reduire(fiche, chemins):
    petite = {}
    for chemin in chemins:
        valeur = lire(fiche, chemin)
        if valeur not in (None, "", [], {}):
            ranger(petite, chemin, valeur)
    return petite


def champ(fiche, regle):
    """Un champ de moisson.json : « a|b », b si a est vide ; « a+b », les deux."""
    for choix in regle.split("|"):
        textes = [str(v) for v in (lire(fiche, c) for c in choix.split("+")) if v not in (None, "", [], {}, False)]
        if textes:
            return " ".join(textes)
    return ""


def relever(source, musee):
    """Toutes les œuvres d'un musée, une fois chacune."""
    champs, vues, oeuvres = musee["champs"], set(), []
    chemins = sorted({c for regle in champs.values() for choix in regle.split("|") for c in choix.split("+")})
    n = source["par_page"]
    for lot in source["lots"]:
        for valeur in source.get("valeurs", [""]) if "{v}" in lot else [""]:
            decalage, apres, vides, total = 0, "0", 0, 0
            while True:
                # Après une page vide, une fiche de moins : une autre adresse, donc une réponse neuve.
                adresse = (lot.replace("{v}", valeur).replace("{n}", str(n - vides)).replace("{offset}", str(decalage))
                           .replace("{page}", str(decalage // n + 1)).replace("{apres}", apres)
                           .replace("[", "%5B").replace("]", "%5D"))
                debut = time.time()
                reponse = demander(adresse, source.get("delai", 60))
                fiches = lire(reponse, source["liste"])
                if "total" in source:
                    # Le plus grand annoncé : une page vide à tort annonce aussi zéro œuvre.
                    total = max(total, lire(reponse, source["total"]) or 0)
                if not isinstance(fiches, list):
                    raise OSError(f"{adresse[:90]}… : pas de « {source['liste']} »")
                for f in fiches:
                    cle = champ(f, champs["id"])
                    if (cle and cle not in vues and all(champ(f, champs[c]) for c in musee.get("exige", []))
                            and all(champ(f, champs[c]) == v for c, v in musee.get("egal", {}).items())):
                        vues.add(cle)
                        oeuvres.append(reduire(f, chemins))
                # Une page lourde pour le musée : une pause aussi longue que sa réponse.
                time.sleep(max(source.get("pause", 1), min(time.time() - debut, 60)))
                # Cleveland rend parfois une page vide au milieu de sa collection.
                if decalage + len(fiches) < total:
                    vides = 0 if fiches else vides + 1
                    if vides > 5:
                        raise OSError(f"{adresse[:90]}… : page vide à {decalage} sur {total}")
                    time.sleep(10 * vides)
                    decalage += len(fiches)
                    continue
                dernier = champ(fiches[-1], source["curseur"]) if fiches and "curseur" in source else ""
                if "total" in source or len(fiches) < n or "curseur" in source and dernier == apres:
                    break
                decalage, apres = decalage + len(fiches), dernier
    return oeuvres


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sortie = Path(sys.argv[1]) / "api"
    sortie.mkdir(parents=True, exist_ok=True)
    sources = json.loads((MONDE / "api.json").read_text(encoding="utf-8"))["musees"]
    musees = {m["cle"]: m for m in json.loads((MONDE / "moisson.json").read_text(encoding="utf-8"))["musees"]}
    fichier = sortie / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    choisis = [s for s in sources if s["cle"] in sys.argv[2:] or not sys.argv[2:]]
    rate = 0

    def empreinte(s):
        m = musees[s["cle"]]
        return hashlib.sha256(json.dumps([s, m["champs"], m.get("exige"), m.get("egal")]).encode()).hexdigest()[:12]

    def a_faire(s):
        avant = etat.get(s["cle"], {})
        return sys.argv[2:] or avant.get("description") != empreinte(s) or time.time() - avant.get("faite", 0) > RECENTE * 86400

    def essayer(s):
        try:
            return s, relever(s, musees[s["cle"]])
        except OSError as erreur:
            return s, erreur

    # Chaque musée à son rythme, tous en même temps ; chacun est enregistré dès qu'il est fini.
    with ThreadPoolExecutor(8) as fils:
        for fini in as_completed([fils.submit(essayer, s) for s in choisis if a_faire(s)]):
            s, lignes = fini.result()
            cle, avant = s["cle"], etat.get(s["cle"], {}).get("oeuvres", 1)
            if isinstance(lignes, OSError) or not lignes or len(lignes) < avant / 2:
                print(f"::warning::{cle} : {lignes if isinstance(lignes, OSError) else f'{len(lignes)} œuvres, au lieu de {avant}'}", flush=True)
                rate = 1
                continue
            ecrire(sortie / cle, lignes)
            etat[cle] = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(lignes), "contenu": contenu(sortie / cle),
                         "description": empreinte(s), "faite": int(time.time())}
            fichier.write_text(json.dumps(etat, indent=1) + "\n", encoding="utf-8")
            print(f"{cle} : {len(lignes)} œuvres", flush=True)
    sys.exit(rate)


if __name__ == "__main__":
    main()
