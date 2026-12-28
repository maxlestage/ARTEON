#!/usr/bin/env python3
"""Les œuvres libres de la Yale University Art Gallery, d'après les fiches qu'elle publie en données
liées (https://media.art.yale.edu, CC0, sans clé), récoltées par .github/workflows/yale.yml.

  python3 outils/liste_yale.py <dossier> [--minutes N] [--essai N]

Une fiche par objet, plus de 220 000 : la première récolte prend plusieurs heures, en plusieurs fois ;
ensuite, une fois par semaine, seulement ce qui a changé. Dans <dossier> :

  _yale/brut.jsonl.gz          toutes les œuvres libres, et _yale/etat.json l'endroit atteint
  yale-ouvert/<décalage>.json  le choix que lit l'application, au plus PLAFOND œuvres
  yale-ouvert/etat.json        sa date et son empreinte

Domaine public seulement : le musée le dit de l'œuvre et de son image, tous les auteurs connus sont
morts en 1955 ou avant, l'œuvre date d'avant 1931. Sans les monnaies et les billets (90 000), les
clichés de fouilles et les tessons, ni ce que la liste de Wikidata (<dossier>/yale) a déjà.
Rend 3 quand il reste à récolter ; --essai N ne lit que N fiches, prises au hasard. Bibliothèque standard de Python seulement.
"""

import gzip
import hashlib
import json
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from liste_rijksmuseum import choisir, plat
from listes_ouvertes import INCERTAIN, SANS_MORT, personne
from listes_wikidata import AGENT, DERNIERE_ANNEE, DERNIERE_MORT, contenu, ecrire

FLUX = "https://media.art.yale.edu/discovery/lux-full/"
MANIFESTE = "https://manifests.collections.yale.edu/yuag/obj/"
PLAFOND = 60_000
SEMAINE = 6 * 86400
# Quatre demandes à la fois, par lots : une douzaine par seconde.
ENSEMBLE, LOT = 4, 400
SCRIPT = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:12]
# Ces familles se disent par leur nom ; les autres (« Containers ») par celui de l'objet (« bowls (vessels) »).
FAMILLES = {"Paintings", "Drawings", "Prints", "Photographs", "Sculpture", "Watercolors", "Textiles", "Furniture", "Jewelry", "Posters",
            "Miniatures", "Masks", "Apparel/Costume", "Calligraphy", "Mosaic", "Musical Instruments"}


# Le site de Doura-Europos a donné des milliers de tessons, d'écailles d'armure et de clous.
DEBRIS = re.compile(r"\b(sherds?|potsherds?|armou?r scales?|nails|slag|wasters?|unidentified|styluses|tweezers)\b", re.I)


def demander(adresse):
    for attente in (5, 60, 300, None):
        try:
            with urllib.request.urlopen(urllib.request.Request(adresse, headers={"User-Agent": AGENT}), timeout=60) as r:
                return r.read().decode("utf-8", "replace")
        except OSError as erreur:
            # Une fiche annoncée mais absente : on passe.
            if isinstance(erreur, urllib.error.HTTPError) and erreur.code in (403, 404, 410):
                return ""
            if attente is None:
                raise
            time.sleep(attente)


def fiches():
    """Chaque objet du flux, et la date de son dernier changement."""
    pages = int(re.search(r'changes-(\d+)\.json"[^}]*}\s*}\s*$', demander(FLUX + "collection.json"))[1])
    with ThreadPoolExecutor(ENSEMBLE) as fils:
        textes = list(fils.map(lambda i: demander(f"{FLUX}changes-{i:03}.json"), range(1, pages + 1)))
    trouvees = {int(n): date for t in textes for n, date in
                re.findall(r'content/lux/obj/(\d+)\.json"[^}]*}\s*,\s*"endTime":\s*"([^"]+)"', t)}
    if not all(textes) or len(trouvees) < 100_000:
        raise OSError(f"flux incomplet : {len(trouvees)} objets")
    return trouvees


def annee(date):
    """« -0250-01-01T00:00:00Z » → -250."""
    m = re.match(r"(-?\d+)-\d\d-\d\d", date or "")
    return int(m[1]) if m else None


def oeuvre(numero):
    """[id, titre, artiste, naissance, mort, année, fin, type, technique, image, origine, date, inventaire],
    ou None si l'œuvre n'est pas sûrement libre, ou n'est pas à montrer."""
    texte = demander(f"https://media.art.yale.edu/content/lux/obj/{numero}.json")
    try:
        o = json.loads(texte)
    except ValueError:
        return None
    genres = [c["_label"] for c in o.get("classified_as", []) if c["_label"] not in ("Objects", "Visual Works")]
    notes = {n["classified_as"][0]["_label"]: re.sub(r"<[^>]+>|\s+", " ", n.get("content", "")).strip()
             for n in o.get("referred_to_by", []) if n.get("classified_as")}
    titre = re.sub(r"\s+", " ", o.get("_label", "")).strip()
    if not genres or not titre or not o.get("representation") or "Copyright Statement" in notes:
        return None
    famille = genres[0]
    if famille == "Numismatics" and not any("medal" in g for g in genres):
        return None
    if DEBRIS.search(" ".join([titre, *genres[1:]])):
        return None
    faite = o.get("produced_by", {})
    parts = [faite, *faite.get("part", [])]
    auteurs = []
    for a in dict.fromkeys(a.get("_label", "") for p in parts for a in p.get("carried_out_by", [])):
        role, _, qui = a.partition(": ")
        nom, ne, mort = personne(qui)
        n, m = ne and int(ne), mort and int(mort)
        if m and m > DERNIERE_MORT or n and not m and n > DERNIERE_MORT - 90 or re.search(r"\bborn (19\d\d|18[7-9]\d)", qui):
            return None
        if nom and not INCERTAIN.search(qui) and not re.search(r"attributed|after|school|style|circle|copy|follower|workshop|manner", role, re.I):
            auteurs.append((nom, ne, mort))
    bornes = [annee(p["timespan"].get(c)) for p in parts if p.get("timespan") for c in ("begin_of_the_begin", "end_of_the_end")]
    bornes = [b for b in bornes if b is not None]
    debut, fin = (min(bornes), max(bornes)) if bornes else (None, None)
    artiste, ne, mort = auteurs[0] if auteurs else ("", "", "")
    if fin is not None and fin > DERNIERE_ANNEE or fin is None and not mort:
        return None
    if (fin is None or fin > SANS_MORT) and any(not m for _, _, m in auteurs):
        return None
    # Des clichés de fouilles, sans auteur ; une médaille sans auteur est une monnaie.
    if famille in ("Photographs", "Numismatics") and not artiste:
        return None
    # Le manifeste dit les droits de l'image, et son adresse.
    m = demander(MANIFESTE + str(numero))
    image = re.search(r'images\.collections\.yale\.edu/iiif/2/yuag:([\w-]+)', m)
    if not image or "Public domain" not in m or "/publicdomain/" not in m:
        return None
    type_ = famille if famille in FAMILLES else "medal" if famille == "Numismatics" else genres[1] if len(genres) > 1 else famille
    date = next((n["content"] for p in parts for n in (p.get("timespan") or {}).get("identified_by", [])), "")
    inventaire = next((i["content"] for i in o.get("identified_by", []) if any(c["_label"] == "Accession Number" for c in i.get("classified_as", []))), "")
    return [str(numero), titre[:200], artiste, ne, mort, "" if debut is None else str(debut), "" if fin is None else str(fin), type_,
            notes.get("Medium", "")[:120], image[1], notes.get("Culture", "")[:120], "" if date == "n.d." else date[:60], inventaire]


def nouvelles(lignes, dossier):
    """Sans ce qui vient déjà de Wikidata (<dossier>/yale) : même numéro d'inventaire dans le nom de
    l'image, ou même titre et même artiste."""
    connues = [o for f in (dossier / "yale").glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]]
    numeros = {plat(n) for o in connues for n in re.findall(r"\d{4}\.\d[\w.]*", urllib.parse.unquote(o[9]).rsplit(".", 1)[0])}
    titres = {(plat(o[1]), plat(o[2])) for o in connues if o[2]}
    return [o for o in lignes if plat(o[12]) not in numeros and (plat(o[1]), plat(o[2])) not in titres]


def lire(dossier):
    fichier = dossier / "brut.jsonl.gz"
    if not fichier.exists():
        return {}
    with gzip.open(fichier, "rt", encoding="utf-8") as f:
        return {o[0]: o for o in map(json.loads, f)}


def garder(sortie, oeuvres, etat):
    dossier = sortie / "_yale"
    dossier.mkdir(parents=True, exist_ok=True)
    etat["script"] = SCRIPT
    brut = "".join(json.dumps(oeuvres[k], ensure_ascii=False, separators=(",", ":")) + "\n" for k in sorted(oeuvres, key=int))
    (dossier / "brut.jsonl.gz").write_bytes(gzip.compress(brut.encode(), 9, mtime=0))
    (dossier / "etat.json").write_text(json.dumps(etat, indent=1) + "\n", encoding="utf-8")
    choix = [o[:12] for o in choisir(nouvelles(oeuvres.values(), sortie), PLAFOND)]
    if choix:
        liste = sortie / "yale-ouvert"
        (liste / "etat.json").unlink(missing_ok=True)
        ecrire(liste, choix)
        resume = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(choix), "contenu": contenu(liste)}
        (liste / "etat.json").write_text(json.dumps({"yale-ouvert": resume}, indent=1) + "\n", encoding="utf-8")
    print(f"{etat.get('vues', 0)} fiches lues, reste {etat.get('reste', 0)}, {len(oeuvres)} œuvres libres, {len(choix)} choisies", flush=True)


def main():
    args = sys.argv[1:]
    options = {}
    for nom in ("--minutes", "--essai"):
        if nom in args:
            i = args.index(nom)
            options[nom] = int(args[i + 1])
            del args[i:i + 2]
    if not args:
        sys.exit(__doc__)
    sortie, debut, minutes = Path(args[0]), time.time(), options.get("--minutes", 0)
    fichier = sortie / "_yale" / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    oeuvres = lire(sortie / "_yale")
    if etat.get("fini") and debut - etat["fini"] < SEMAINE:
        # Le choix a changé de forme : refait sur ce qui est gardé, sans rien redemander.
        if etat.get("script") != SCRIPT and oeuvres:
            garder(sortie, oeuvres, etat)
        print("à jour")
        return
    code = 3
    try:
        flux = fiches()
        if etat.get("fini"):
            # Ensuite, ce qui a changé depuis le début de la récolte d'avant.
            etat = {"depuis": etat["commencee"]}
        etat.setdefault("commencee", time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
        # Une œuvre retirée du flux ne reste pas.
        oeuvres = {k: o for k, o in oeuvres.items() if int(k) in flux}
        restent = sorted(n for n, date in flux.items() if n > etat.get("atteint", 0) and date >= etat.get("depuis", ""))
        if "--essai" in options:
            restent = sorted(random.Random(1).sample(restent, options["--essai"]))
        with ThreadPoolExecutor(ENSEMBLE) as fils:
            while restent and not (minutes and time.time() - debut > minutes * 60):
                lot, suite = restent[:LOT], restent[LOT:]
                for numero, ligne in zip(lot, list(fils.map(oeuvre, lot))):
                    if ligne:
                        oeuvres[ligne[0]] = ligne
                    else:
                        oeuvres.pop(str(numero), None)
                restent = suite
                etat.update(atteint=lot[-1], vues=etat.get("vues", 0) + len(lot), reste=len(restent))
        if not restent:
            etat.pop("atteint", None)
            etat["fini"] = time.time()
            code = 0
    except OSError as erreur:
        # Ce qui est reçu est gardé ; la suite reprendra au même endroit.
        print(f"::warning::Yale : {erreur}", flush=True)
        code = 4
    garder(sortie, oeuvres, etat)
    sys.exit(code)


if __name__ == "__main__":
    main()
