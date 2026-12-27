#!/usr/bin/env python3
"""Les œuvres libres du Rijksmuseum, d'après ses données ouvertes (OAI-PMH, sans clé :
https://data.rijksmuseum.nl), récoltées par .github/workflows/rijksmuseum.yml.

  python3 outils/liste_rijksmuseum.py <dossier> [--minutes N]

Le musée décrit plus de 850 000 objets, par pages de 50 : la première récolte prend plusieurs
heures, en plusieurs fois ; ensuite, une fois par semaine, seulement ce qui a changé. Dans <dossier> :

  _rijks/brut.jsonl.gz   toutes les œuvres libres avec image, et _rijks/etat.json l'endroit atteint
  rijks/<décalage>.json  le choix que lit l'application, au plus PLAFOND œuvres
  rijks/etat.json        sa date et son empreinte

Le choix : chaque artiste y est, d'autant plus qu'il a d'œuvres, réparties sur toute sa vie ; les
anonymes, par type et par siècle ; sans ce que la liste de Wikidata (<dossier>/rijksmuseum) a déjà.
Domaine public seulement : l'image est dans le domaine public pour le musée, l'artiste est mort en
1955 ou avant, l'œuvre date d'avant 1931.
Rend 3 quand il reste à récolter. Bibliothèque standard de Python seulement.
"""

import gzip
import hashlib
import json
import math
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path

from listes_wikidata import AGENT, DERNIERE_ANNEE, DERNIERE_MORT, contenu, ecrire

SERVICE = "https://data.rijksmuseum.nl/oai?verb=ListRecords&"
PLAFOND = 120_000
SEMAINE = 6 * 86400
PAUSE = 0.5
SCRIPT = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:12]
N = {
    "oai": "http://www.openarchives.org/OAI/2.0/", "rdf": "http://www.w3.org/1999/02/22-rdf-syntax-ns#",
    "edm": "http://www.europeana.eu/schemas/edm/", "ore": "http://www.openarchives.org/ore/terms/",
    "dc": "http://purl.org/dc/elements/1.1/", "dcterms": "http://purl.org/dc/terms/",
    "skos": "http://www.w3.org/2004/02/skos/core#", "rda": "http://rdvocab.info/ElementsGr2/",
    "fp": "http://www.europeanafashion.eu/edmfp/",
}
RESSOURCE, SUJET, LANGUE = f"{{{N['rdf']}}}resource", f"{{{N['rdf']}}}about", "{http://www.w3.org/XML/1998/namespace}lang"


def demander(adresse):
    demande = urllib.request.Request(adresse, headers={"User-Agent": AGENT})
    for attente in (10, 60, 300, None):
        try:
            with urllib.request.urlopen(demande, timeout=90) as reponse:
                return ET.fromstring(reponse.read())
        except (OSError, ET.ParseError) as erreur:
            if attente is None:
                raise
            voulu = getattr(erreur, "headers", None) and erreur.headers.get("Retry-After") or ""
            attente = max(attente, int(voulu) if voulu.isdigit() else 0)
            print(f"  {erreur} ; nouvel essai dans {attente} s", flush=True)
            time.sleep(attente)


def texte(noeud, chemin):
    """Le texte d'un champ : en anglais, sinon le premier (en néerlandais)."""
    if noeud is None:
        return ""
    trouves = [(e.get(LANGUE) != "en", i, e.text.strip()) for i, e in enumerate(noeud.findall(chemin, N)) if e.text and e.text.strip()]
    return min(trouves)[2] if trouves else ""


def annees(date):
    """« c. 1640 - 1650 » → (1640, 1650)."""
    trouvees = [int(a) for a in re.findall(r"(?<!\d)\d{3,4}(?!\d)", date)]
    if re.search(r"\bBC|v\.? ?Chr", date) or not trouvees:
        return None, None
    return min(trouvees), max(trouvees)


def oeuvre(fiche):
    """Une ligne [id, titre, artiste, naissance, mort, année, fin, type, technique, image, origine],
    ou None si l'œuvre n'est pas sûrement libre, ou n'a pas d'image."""
    objet, liens = fiche.find(".//edm:ProvidedCHO", N), fiche.find(".//ore:Aggregation", N)
    if objet is None or liens is None:
        return None
    droits, image = liens.find("edm:rights", N), liens.find("edm:isShownBy", N)
    if droits is None or image is None or "/publicdomain/" not in droits.get(RESSOURCE, ""):
        return None
    image = re.match(r"https://iiif\.micr\.io/(\w+)/", image.get(RESSOURCE, ""))
    if not image:
        return None
    noms = {e.get(SUJET): e for balise in ("edm:Agent", "skos:Concept", "edm:Place") for e in fiche.findall(f".//{balise}", N)}

    def nommes(chemin):
        return [t for e in objet.findall(chemin, N) if (t := texte(noms.get(e.get(RESSOURCE)), "skos:prefLabel"))]

    auteurs = [noms[e.get(RESSOURCE)] for e in objet.findall("dc:creator", N) if e.get(RESSOURCE) in noms]
    artiste, ne, mort = "", "", ""
    if auteurs:
        artiste = texte(auteurs[0], "skos:prefLabel")
        ne, mort = ((re.match(r"\d{4}", texte(auteurs[0], c)) or [""])[0] for c in ("rda:dateOfBirth", "rda:dateOfDeath"))
    # Tous les auteurs comptent pour les droits : le dernier mort l'emporte.
    for auteur in auteurs:
        d = re.match(r"\d{4}", texte(auteur, "rda:dateOfDeath"))
        n = re.match(r"\d{4}", texte(auteur, "rda:dateOfBirth"))
        if d and int(d[0]) > DERNIERE_MORT or not d and n and int(n[0]) > DERNIERE_MORT - 90:
            return None
    if re.match(r"anon[iy]|unknown|onbekend", artiste, re.I):
        artiste = ne = mort = ""
    debut, fin = annees(texte(objet, "dcterms:created"))
    if fin and fin > DERNIERE_ANNEE or not fin and not mort:
        return None
    titre = re.sub(r"\s+", " ", texte(objet, "dc:title"))[:200]
    if not titre:
        return None
    types = nommes("dc:type")
    return [objet.get(SUJET).rsplit("/", 1)[1], titre, artiste, ne, mort, str(debut or ""), str(fin or ""),
            types[0] if types else "", ", ".join((nommes("dcterms:medium") + nommes("fp:technique"))[:3]), image[1],
            (nommes("dcterms:spatial") or [""])[0]]


def plat(texte):
    return re.sub(r"[\W_]+", "", texte.lower())


def nouvelles(lignes, dossier):
    """Sans ce qui vient déjà de Wikidata (<dossier>/rijksmuseum) : ses tableaux, presque tous là-bas
    sous d'autres titres, et les œuvres du même titre et du même artiste."""
    connues = [o for f in (dossier / "rijksmuseum").glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]]
    titres = {(plat(o[1]), plat(o[2])) for o in connues}
    return [o for o in lignes if not (connues and o[7] == "painting") and (plat(o[1]), plat(o[2])) not in titres]


def choisir(lignes, plafond=PLAFOND):
    """Au plus `plafond` œuvres : chaque artiste dans chaque genre, d'autant plus présent qu'il a
    d'œuvres (selon leur racine carrée), réparties dans le temps. Un titre déjà pris (une autre épreuve
    de la même estampe) passe après les autres."""
    groupes = defaultdict(list)
    for o in lignes:
        annee = int(o[5]) if o[5] else 9999
        groupes[(o[7], o[2] or f"anonyme {annee // 100}")].append((annee, int(o[0]), o))

    def part(taille, k):
        return min(taille, math.ceil(k * math.sqrt(taille)))

    bas, haut = 0.0, math.sqrt(max(map(len, groupes.values()), default=0)) + 1
    for _ in range(40):
        milieu = (bas + haut) / 2
        if sum(part(len(g), milieu) for g in groupes.values()) <= plafond:
            bas = milieu
        else:
            haut = milieu
    choix = []
    for groupe in groupes.values():
        groupe.sort(key=lambda g: g[:2])
        n, vus, premieres, epreuves = part(len(groupe), bas), set(), [], []
        for _, _, o in groupe:
            (epreuves if plat(o[1]) in vus else premieres).append(o)
            vus.add(plat(o[1]))
        if n < len(premieres):
            premieres = [premieres[i * len(premieres) // n] for i in range(n)]
        choix += (premieres + epreuves)[:n]
    if not choix:
        # Plus de groupes que de places : un par groupe, tant qu'il y en a.
        choix = [g[0][2] for g in list(groupes.values())[:plafond]]
    return sorted(choix, key=lambda o: int(o[0]))


def lire(dossier):
    fichier = dossier / "brut.jsonl.gz"
    if not fichier.exists():
        return {}
    with gzip.open(fichier, "rt", encoding="utf-8") as f:
        return {o[0]: o for o in map(json.loads, f)}


def garder(sortie, oeuvres, etat):
    dossier = sortie / "_rijks"
    dossier.mkdir(parents=True, exist_ok=True)
    etat["script"] = SCRIPT
    brut = "".join(json.dumps(oeuvres[k], ensure_ascii=False, separators=(",", ":")) + "\n" for k in sorted(oeuvres, key=int))
    (dossier / "brut.jsonl.gz").write_bytes(gzip.compress(brut.encode(), 9, mtime=0))
    (dossier / "etat.json").write_text(json.dumps(etat, indent=1) + "\n", encoding="utf-8")
    # La date telle qu'on l'affiche : « 1851–1902 », et non « 1851 ».
    choix = [[*o, "–".join(dict.fromkeys(a for a in o[5:7] if a))] for o in choisir(nouvelles(oeuvres.values(), sortie))]
    if choix:
        (sortie / "rijks" / "etat.json").unlink(missing_ok=True)
        ecrire(sortie / "rijks", choix)
        resume = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(choix), "contenu": contenu(sortie / "rijks")}
        (sortie / "rijks" / "etat.json").write_text(json.dumps({"rijks": resume}, indent=1) + "\n", encoding="utf-8")
    print(f"{etat['vues']} fiches lues, {len(oeuvres)} œuvres libres, {len(choix)} choisies", flush=True)


def main():
    args = sys.argv[1:]
    minutes = int(args.pop(args.index("--minutes") + 1)) if "--minutes" in args else 0
    args = [a for a in args if a != "--minutes"]
    if not args:
        sys.exit(__doc__)
    sortie, debut = Path(args[0]), time.time()
    fichier = sortie / "_rijks" / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    if etat.get("fini") and debut - etat["fini"] < SEMAINE:
        # Le choix a changé de forme : refait sur ce qui est gardé, sans rien redemander.
        if etat.get("script") != SCRIPT and (oeuvres := lire(sortie / "_rijks")):
            garder(sortie, oeuvres, etat)
        print("à jour")
        return
    oeuvres = lire(sortie / "_rijks")
    if oeuvres and etat.get("script") != SCRIPT:
        # Pareil au milieu d'une récolte : le nouveau choix d'abord, la suite au passage suivant.
        garder(sortie, oeuvres, etat)
        sys.exit(3)
    if etat.get("suite"):
        adresse = "resumptionToken=" + urllib.parse.quote(etat["suite"])
    else:
        # La première fois, tout ; ensuite, ce qui a changé depuis le début de la récolte d'avant.
        depuis = etat.get("commencee")
        adresse = "metadataPrefix=edm" + (f"&from={depuis}" if depuis else "")
        etat = {"commencee": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "vues": 0}
    code = 3
    try:
        while not minutes or time.time() - debut < minutes * 60:
            page = demander(SERVICE + adresse)
            erreur = page.find("oai:error", N)
            if erreur is not None and erreur.get("code") != "noRecordsMatch":
                raise OSError(f"{erreur.get('code')} : {erreur.text}")
            for fiche in page.findall(".//oai:record", N):
                numero = fiche.find("oai:header/oai:identifier", N).text.rsplit("/", 1)[1]
                ligne = oeuvre(fiche)
                etat["vues"] += 1
                if ligne:
                    oeuvres[numero] = ligne
                else:
                    oeuvres.pop(numero, None)
            suite = page.find(".//oai:resumptionToken", N)
            if suite is None or not (suite.text or "").strip():
                etat.pop("suite", None)
                etat["fini"] = time.time()
                code = 0
                break
            etat["suite"] = suite.text.strip()
            adresse = "resumptionToken=" + urllib.parse.quote(etat["suite"])
            time.sleep(PAUSE)
    except OSError as erreur:
        # Ce qui est reçu est gardé ; la suite reprendra au même endroit.
        print(f"::warning::Rijksmuseum : {erreur}", flush=True)
        code = 4
    garder(sortie, oeuvres, etat)
    sys.exit(code)


if __name__ == "__main__":
    main()
