#!/usr/bin/env python3
"""Les arts d'Asie, de l'islam, d'Afrique, d'Océanie et des Amériques du Metropolitan Museum, que
Wikidata connaît peu, préparés par .github/workflows/met.yml pour l'application.

  python3 outils/liste_met.py <dossier> [--minutes 280] [--essai 200]

Le catalogue est un tableau CC0 (https://github.com/metmuseum/openaccess) ; l'image de chaque œuvre
est demandée une fois à l'API du musée (sans clé ; il demande moins de 80 requêtes par seconde, on
en fait une quinzaine), et gardée dans <dossier>/_met/images.json. Les listes : <dossier>/met-ouvert/
<clé>/<décalage>.json et etat.json. Une œuvre déjà venue de Wikidata (<dossier>/met) n'y est pas une
seconde fois. Seulement des œuvres du domaine public pour le musée, d'avant 1931, dont l'auteur connu
est mort en 1955 ou avant. Bibliothèque standard de Python seulement. `--essai` : quelques œuvres de
chaque liste. Sort avec 3 s'il reste des images à demander.
"""

import argparse
import csv
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from liste_rijksmuseum import choisir
from listes_ouvertes import ACTIVITE, ENTREPRISE, SANS_MORT
from listes_wikidata import AGENT, DERNIERE_ANNEE, DERNIERE_MORT, contenu, ecrire

CATALOGUE = "https://media.githubusercontent.com/media/metmuseum/openaccess/master/MetObjects.csv"
API = "https://collectionapi.metmuseum.org/public/collection/v1/objects/"
IMAGES = "https://images.metmuseum.org/CRDImages/"
PLAFOND = 20_000
LISTES = {"Islamic Art": "met-islam", "Asian Art": "met-asie", "Arts of Africa, Oceania, and the Americas": "met-afrique-ameriques"}
# Le Japon et la Chine ont déjà des dizaines de milliers d'œuvres dans l'application : le reste de
# l'Asie passe d'abord.
NOMBREUX = re.compile(r"japan|china|chinese", re.I)
FILS, PAUSE = 4, 0.2


def texte(valeur):
    return re.sub(r"<[^>]+>|\s+", " ", valeur or "").strip()


def premier(valeur):
    return texte((valeur or "").split("|")[0])


def oeuvre(o):
    """Une ligne du catalogue → les douze champs des listes, sans l'image ; None si elle n'est pas
    libre ou pas datée."""
    if o["Is Public Domain"] != "True":
        return None
    debut, fin = (int(o[c]) if re.fullmatch(r"-?\d+", o[c] or "") else 0 for c in ("Object Begin Date", "Object End Date"))
    noms = (o["Artist Display Name"] or "").split("|")

    def colonne(nom, i):
        valeurs = (o[nom] or "").split("|")
        return valeurs[i].strip() if i < len(valeurs) else ""

    gens = []
    for i, nom in enumerate(noms):
        ne, mort = (colonne(c, i) for c in ("Artist Begin Date", "Artist End Date"))
        ne, mort = (m if re.fullmatch(r"\d{3,4}", m) and m != "9999" else "" for m in (ne, mort))
        if ne and mort and not 20 <= int(mort) - int(ne) <= 110 or ACTIVITE.search(colonne("Artist Display Bio", i)):
            ne = mort = ""
        # « Katsukawa Shunshō 勝川春章 » : sans les caractères, pour retrouver le même artiste ailleurs.
        nom = texte(re.sub(r"(?<=[A-Za-zÀ-ſ.'])\s+[\u3000-\u9fff\uac00-\ud7af\uf900-\ufaff].*$", "", nom))
        # L'auteur du texte (Firdausi) n'est pas le peintre de la page ; ni un artiste mort quarante
        # ans avant l'œuvre.
        autre = re.search(r"author|poet|patron|publisher|dealer|recipient|subject|sitter|written", colonne("Artist Role", i), re.I)
        if nom and not autre and not (mort and debut > int(mort) + 40):
            gens.append((nom, ne, mort, bool(colonne("Artist Prefix", i))))
    if any(mort and int(mort) > DERNIERE_MORT or not mort and ne and int(ne) > DERNIERE_MORT - 90 for _, ne, mort, _ in gens):
        return None
    # « Attributed to », « Style of »… : l'œuvre reste, sans l'attribuer. « Moche artist(s) » : un
    # peuple, que dit déjà l'origine.
    signe = [g for g in gens if not g[3] and not re.search(r"unidentified|unknown|\bartists?\b|\bpeoples?\b|\bmaker\b", g[0], re.I)]
    artiste, ne, mort = signe[0][:3] if signe else ("", "", "")
    date = debut or fin
    if max(debut, fin) > DERNIERE_ANNEE or not date and not mort:
        return None
    if fin > SANS_MORT and any(not mort and not ENTREPRISE.search(nom) for nom, _, mort, _ in signe):
        return None
    # « 清乾隆 … |Box with dragons in clouds » : le titre anglais est le dernier.
    titre = texte((o["Title"] or "").split("|")[-1]) or premier(o["Object Name"])
    if not titre:
        return None
    lieu = premier(o["Culture"]) or ", ".join(dict.fromkeys(x for x in (premier(o["Region"]), premier(o["Country"])) if x))
    types = dict.fromkeys(x for x in (premier(o["Classification"]).replace("-", ", "), premier(o["Object Name"])) if x)
    return [o["Object ID"], titre[:200], artiste, ne, mort, str(debut) if date else "", str(fin) if date else "",
            ", ".join(types), texte(o["Medium"])[:120], "", lieu[:80], texte(o["Object Date"])[:60]]


def lire_catalogue(connues):
    csv.field_size_limit(10_000_000)
    listes = {cle: [] for cle in LISTES.values()}
    with urllib.request.urlopen(urllib.request.Request(CATALOGUE, headers={"User-Agent": AGENT}), timeout=120) as r:
        for o in csv.DictReader(l.decode("utf-8-sig" if i == 0 else "utf-8") for i, l in enumerate(r)):
            cle = LISTES.get(o["Department"])
            if cle and o["Object ID"] not in connues and (ligne := oeuvre(o)):
                listes[cle].append(ligne)
    if not all(listes.values()):
        sys.exit("Le catalogue du Met n'a plus la même forme")
    return listes


def reduire(lignes, plafond=PLAFOND):
    if len(lignes) <= plafond:
        return lignes
    rares = [o for o in lignes if not NOMBREUX.search(o[10])]
    autres = {str(i): o for i, o in enumerate(o for o in lignes if NOMBREUX.search(o[10]))}
    # `choisir` range par numéro : le rang sert de numéro.
    return rares + [autres[o[0]] for o in choisir([[k, *o[1:]] for k, o in autres.items()], plafond - len(rares))]


def image(numero):
    """Le chemin de l'image (« is/DP240367.jpg »), "" s'il n'y en a pas, None si l'API ne répond pas."""
    time.sleep(PAUSE)
    try:
        with urllib.request.urlopen(urllib.request.Request(API + numero, headers={"User-Agent": AGENT}), timeout=30) as r:
            fiche = json.load(r)
    except urllib.error.HTTPError as erreur:
        return "" if erreur.code == 404 else None
    except (OSError, ValueError):
        return None
    adresse = fiche.get("primaryImage") or ""
    if not fiche.get("isPublicDomain") or not adresse.startswith(IMAGES) or "/original/" not in adresse:
        return ""
    return urllib.parse.quote(urllib.parse.unquote(adresse[len(IMAGES):].replace("/original/", "/", 1)))


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("dossier", type=Path)
    a.add_argument("--minutes", type=float, default=280)
    a.add_argument("--essai", type=int)
    a = a.parse_args()
    fin = time.time() + a.minutes * 60
    connues = {o[0] for f in (a.dossier / "met").glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]}
    listes = {cle: reduire(lignes) for cle, lignes in lire_catalogue(connues).items()}
    if a.essai:
        listes = {cle: l[::max(1, len(l) // a.essai)] for cle, l in listes.items()}
    memoire = a.dossier / "_met" / "images.json"
    memoire.parent.mkdir(parents=True, exist_ok=True)
    images = json.loads(memoire.read_text(encoding="utf-8")) if memoire.exists() else {}
    # Une liste après l'autre dans chaque paquet : les trois grandissent ensemble.
    manquent = [o[0] for groupe in zip(*(l + [None] * (max(map(len, listes.values())) - len(l)) for l in listes.values()))
                for o in groupe if o and o[0] not in images]
    print(f"{sum(map(len, listes.values()))} œuvres choisies, {len(manquent)} images à demander", flush=True)
    refus = 0
    with ThreadPoolExecutor(FILS) as fils:
        for i in range(0, len(manquent), 200):
            if time.time() > fin or refus >= 3:
                break
            paquet = manquent[i:i + 200]
            reponses = list(fils.map(image, paquet))
            images.update((n, r) for n, r in zip(paquet, reponses) if r is not None)
            # Le musée refuse : on attend, puis on s'arrête s'il insiste.
            if reponses.count(None) > len(paquet) / 4:
                refus += 1
                time.sleep(60 * refus)
            else:
                refus = 0
    memoire.write_text(json.dumps(images, separators=(",", ":"), sort_keys=True), encoding="utf-8")
    sortie = a.dossier / "met-ouvert"
    fichier = sortie / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    for cle, lignes in listes.items():
        lignes = [[*o[:9], images[o[0]], *o[10:]] for o in lignes if images.get(o[0])]
        if not lignes:
            continue
        ecrire(sortie / cle, lignes)
        etat[cle] = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(lignes), "contenu": contenu(sortie / cle)}
        print(f"{cle} : {len(lignes)} œuvres", flush=True)
    if etat:
        fichier.write_text(json.dumps(etat, indent=1) + "\n", encoding="utf-8")
    reste = sum(n not in images for n in manquent)
    if reste:
        print(f"{reste} images encore à demander")
    sys.exit(3 if reste else 0)


if __name__ == "__main__":
    main()
