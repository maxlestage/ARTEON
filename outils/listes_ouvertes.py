#!/usr/bin/env python3
"""Les œuvres de musées qui publient toutes leurs fiches en données ouvertes, sans clé, préparées
par .github/workflows/listes.yml avec les listes Wikidata.

  python3 outils/listes_ouvertes.py <dossier> [musée…]

Dans <dossier>/ouvertes : <musée>/<décalage>.json, que lit l'application, et etat.json (date, nombre
d'œuvres, empreinte). Une liste de moins de RECENTE jours n'est pas refaite, sauf si ce script a changé.

Smithsonian Open Access (https://www.si.edu/openaccess, CC0) : 256 fichiers par musée, une fiche par
ligne. Walters Art Museum (https://github.com/WaltersArtMuseum/api-thewalters-org, CC0) : un tableau.
Galerie nationale de Finlande (https://kokoelma.kansallisgalleria.fi, CC0) : un fichier. National Gallery
of Art (https://github.com/NationalGalleryOfArt/opendata, CC0) : quatre tableaux. J. Paul Getty Museum
(https://data.getty.edu/museum/collection, CC0) : ses données liées, demandées en seize parts.
New York Public Library (https://github.com/NYPL-publicdomain/data-and-utilities, CC0) : quatre fichiers. Ne sont gardées que les œuvres dont l'image est libre, d'avant 1931, dont tous les auteurs connus
sont morts en 1955 ou avant ; une œuvre anonyme sans date est écartée. Bibliothèque standard de
Python seulement.
"""

import csv
import gzip
import hashlib
import html
import io
import json
import re
import sys
import time
import unicodedata
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from liste_rijksmuseum import choisir
from listes_wikidata import AGENT, DERNIERE_ANNEE, DERNIERE_MORT, contenu, ecrire

RECENTE = 5
SANS_MORT = 1875
SMITHSONIAN = "https://smithsonian-open-access.s3-us-west-2.amazonaws.com/metadata/edan/"
FINLANDE = "https://kokoelma.kansallisgalleria.fi/api/v1/objects"
WALTERS = "https://raw.githubusercontent.com/WaltersArtMuseum/api-thewalters-org/main/"
WASHINGTON = "https://raw.githubusercontent.com/NationalGalleryOfArt/opendata/main/data/"
NEW_YORK = "https://raw.githubusercontent.com/NYPL-publicdomain/data-and-utilities/master/items/"
GETTY = "https://data.getty.edu/museum/collection/"
# Le code du musée chez le Smithsonian (ou sa fonction, plus bas), et le nombre d'œuvres au plus (la mémoire d'un téléphone).
MUSEES = {"art-asiatique": ("fsg", 20_000), "art-africain": ("nmafa", 20_000), "cooper-hewitt": ("chndm", 20_000),
          "portraits-smithsonian": ("npg", 20_000), "hirshhorn": ("hmsg", 20_000), "art-americain": ("saam", 20_000), "walters-objets": ("walters", 20_000),
          "kansallisgalleria": ("finlande", 20_000), "washington-estampes": ("washington", 20_000),
          "getty-ouvert": ("getty", 60_000), "nypl": ("new_york", 30_000)}
AUTEURS = re.compile(r"artist|author|calligrapher|designer|engraver|etcher|maker|painter|photographer|potter|sculptor", re.I)
INCERTAIN = re.compile(r"attributed|after |possibly|probably|style of|school|workshop|follower|circle|manner|copy|unknown|unidentified|undetermined|anonymous|\bartists?\b|orthodox", re.I)

ACTIVITE = re.compile(r"\bactive\b|\bact\.|\bfl\.|flourished|founded|established|century", re.I)
ENTREPRISE = re.compile(r"&|\b(and|co|cie|company|inc|ltd|llc|corp|corporation|factory|manufactur\w+|manufacture|brothers|fr[èe]res|gebr\w*|"
                        r"sons?|shops?|studios?|works|mills?|family|firm|press|guild|pottery)\b", re.I)


def demander(adresse, delai=60):
    for attente in (5, 30, None):
        try:
            with urllib.request.urlopen(urllib.request.Request(adresse, headers={"User-Agent": AGENT}), timeout=delai) as r:
                octets = r.read()
                return (gzip.decompress(octets) if r.headers.get("Content-Encoding") == "gzip" else octets).decode("utf-8")
        except OSError:
            if attente is None:
                raise
            time.sleep(attente)


def annees(texte):
    """« 100 BCE-100 CE » → (-100, 100) ; « 12th-13th century » → (1101, 1300) ; sinon (None, None)."""
    texte = re.sub(r"[–—]", "-", texte).lower()
    # « late 19th c. », « c.1603 - c.1621 ».
    texte = re.sub(r"(\d(?:st|nd|rd|th)) c\.?(?![\w.])", r"\1 century", texte)
    texte = re.sub(r"\bc\.(?=\d)", "", texte)
    if "century" in texte or "centuries" in texte:
        siecles = [(int(n), bool(av)) for n, av in re.findall(r"(\d{1,2})(?:st|nd|rd|th)\b(?:[^\d-]*?(b\.?c))?", texte)]
        if not siecles:
            return None, None
        # « 3rd-2nd century BCE » : l'ère, dite à la fin, vaut pour les deux.
        avant = siecles[-1][1]
        bornes = [(-100 * n, -100 * n + 99) if avant or av else (100 * n - 99, 100 * n) for n, av in siecles]
    else:
        nombres = [(int(n), ere) for n, ere in re.findall(r"(?<![\d.])(\d{1,4})(?!\d|st|nd|rd|th)(?:s)?\s*(b\.?c|c\.?e|a\.?d)?", texte)]
        nombres = [(n, ere) for n, ere in nombres if n >= 100 or ere or re.search(r"b\.?c", texte)]
        if not nombres:
            return None, None
        derniere = nombres[-1][1]
        bornes = [(-n, -n) if (ere or derniere).startswith("b") else (n, n) for n, ere in nombres]
        if re.search(r"\d0s\b", texte) and bornes[-1][0] > 0:
            bornes.append((bornes[-1][0] + 9, bornes[-1][0] + 9))
    return min(b[0] for b in bornes), max(b[1] for b in bornes)


def personne(texte):
    """« Kenyon Cox, American, 1856–1919 » → (« Kenyon Cox », « 1856 », « 1919 »)."""
    # « 1834 - 12 Nov 1904 », « c. 1750 - c. 1828 » : le jour et le mois ne comptent pas.
    vie = re.search(r"(\d{4})\s*[-–—]\s*(?:(?:ca?\. ?|about |after |before |\d{1,2} |[A-Z][a-z]{2,8}\.? ))*(\d{4})", texte)
    nom = re.split(r"\s*\(|,", texte, maxsplit=1)[0].strip()
    # « Katsushika Hokusai 葛飾北斎 » : sans les caractères, pour retrouver le même artiste ailleurs.
    nom = re.sub(r"(?<=[A-Za-zÀ-ÿ.'])\s+[\u3000-\u9fff\uac00-\ud7af\uf900-\ufaff]+$", "", nom)
    ne = vie[1] if vie else (re.search(r"\b(?:born\b[^\d;()]{0,60}?|b\.\s*)(\d{4})", texte) or ["", ""])[1]
    # « died 1019 AH/AD 1610 » : l'année de notre ère.
    fin = re.search(r"\b(?:died|d\.)[^()]*?AD (\d{4})", texte) or re.search(r"\b(?:died|d\.)\D*(\d{4})", texte)
    mort = vie[2] if vie else fin[1] if fin else ""
    # Des dates d'activité, ou celles d'une entreprise, ne sont pas une naissance et une mort.
    if ACTIVITE.search(texte) or ENTREPRISE.search(nom) or ne and mort and not 20 <= int(mort) - int(ne) <= 110:
        ne = mort = ""
    return nom, ne, mort


def oeuvre(fiche):
    c = fiche.get("content", {})
    base, libre = c.get("descriptiveNonRepeating", {}), c.get("freetext", {})
    images = [m["idsId"] for m in base.get("online_media", {}).get("media", [])
              if m.get("type") == "Images" and m.get("usage", {}).get("access") == "CC0" and m.get("idsId")]
    titre = re.sub(r"<[^>]+>|\s+", " ", base.get("title", {}).get("content", "")).strip()
    # Sans page à lui, l'identifiant permanent (ark) de l'objet y mène.
    page = re.search(r"/(?:object|id)/([\w.,-]+)/?$", base.get("record_link") or "") or re.search(r"/ark:/65665/(\w[\w-]+)$", base.get("guid", ""))
    if not images or not titre or not page or not re.fullmatch(r"[\w.-]+", images[0]):
        return None

    def dire(champ, etiquettes=""):
        return [x["content"].strip() for x in libre.get(champ, []) if x.get("content") and re.search(etiquettes, x.get("label", ""), re.I)]

    noms = [x["content"] for x in libre.get("name", []) if x.get("content") and AUTEURS.search(x.get("label", ""))]
    gens = [personne(n) for n in noms if not INCERTAIN.search(n)]
    # Une copie est aussi l'œuvre de l'auteur du modèle.
    modeles = [x["content"] for x in libre.get("name", []) if x.get("content") and re.search("copy after", x.get("label", ""), re.I)]
    if any(mort and int(mort) > DERNIERE_MORT or not mort and ne and int(ne) > DERNIERE_MORT - 90 for _, ne, mort in map(personne, noms + modeles)):
        return None
    artiste, ne, mort = gens[0] if gens else ("", "", "")
    dates = [d for d in dire("date", r"^date") if d != "n.d.a."]
    debut, fin = annees(dates[0]) if dates else (None, None)
    if fin is not None and fin > DERNIERE_ANNEE or fin is None and not mort:
        return None
    # Une personne dont la mort n'est pas connue : seulement une œuvre assez ancienne pour qu'elle
    # soit morte avant 1956.
    if fin is not None and fin > SANS_MORT and any(nom and not mort and not ENTREPRISE.search(nom) for nom, _, mort in gens):
        return None
    technique = re.sub(r"^Medium:\s*|(?<=\w)\s+(?=Technique:)", lambda m: "" if m[0].startswith("M") else " ; ", (dire("physicalDescription", "medium") or [""])[0])
    types = list(dict.fromkeys(dire("objectType")))
    # « United States\\New York\\Kings » : du plus vaste au plus précis, à dire dans l'autre sens.
    lieu = ", ".join(reversed((dire("place") or [""])[0].split("\\")))
    return [page[1], titre[:200], artiste, ne, mort, "" if debut is None else str(debut), "" if fin is None else str(fin),
            ", ".join(types[:3]), technique[:120], images[0], lieu[:80],
            re.sub(r"^\(([^()]*)\)$", r"\1", (dates or [""])[0])[:60]]


def walters(dossier, plafond):
    """Le Walters Art Museum (Baltimore), dont tout le catalogue est un tableau CC0. Ses tableaux
    déjà venus de Wikidata (<dossier>/walters) n'y sont pas une seconde fois : le nom de leur image
    finit par leur numéro d'inventaire, sans le point (« … - Walters 371146.jpg »)."""
    csv.field_size_limit(10_000_000)

    def tableau(nom):
        # Une ligne trop courte laisse ses dernières cases vides (`None`).
        return ({k: v or "" for k, v in ligne.items() if k} for ligne in csv.DictReader(io.StringIO(demander(WALTERS + nom))))

    connues = {m for f in (dossier / "walters").glob("*.json") for m in re.findall(r"Walters%20(\w+)", f.read_text(encoding="utf-8"))}
    auteurs = {a["id"]: a for a in tableau("creators.csv")}
    oeuvres = {}
    for o in tableau("art.csv"):
        numero, titre = o["AccessionNumber"], re.sub(r"<[^>]+>|\s+", " ", o["Title"]).replace('""', '"').strip()
        # Ni radiographie, ni noir et blanc quand il y a mieux.
        images = [i for i in o["Images"].split("|") if i and "_XR" not in i]
        images.sort(key=lambda i: "_BW" in i)
        if not images or not titre or not re.fullmatch(r"[\w.-]+", numero) or numero.replace(".", "") in connues:
            continue
        # Sans précision entre parenthèses, le « créateur » est souvent un peuple (« Dutch »).
        gens = [personne(a["name"].replace(",", " ") + a["date"]) for i in o["Creators"].split("|")
                if (a := auteurs.get(i)) and a["date"].strip() and not INCERTAIN.search(a["name"])]
        if any(mort and int(mort) > DERNIERE_MORT or not mort and ne and int(ne) > DERNIERE_MORT - 90 for _, ne, mort in gens):
            continue
        artiste, ne, mort = gens[0] if gens else ("", "", "")
        debut, fin = (int(o[c]) if re.fullmatch(r"-?\d+", o[c]) else 0 for c in ("DateBeginYear", "DateEndYear"))
        date = debut or fin
        if fin > DERNIERE_ANNEE or debut > DERNIERE_ANNEE or not date and not mort:
            continue
        # L'auteur du texte (Nizami, mort en 1209), et non le peintre de la page (1516).
        if mort and date and debut > int(mort) + 40:
            artiste = ne = mort = ""
        oeuvres[numero] = [numero, titre[:200], artiste, ne, mort, str(debut) if date else "", str(fin) if date else "",
                           ", ".join(t for t in (o["Classification"], o["ObjectName"].split(";")[0]) if t), o["Medium"][:120],
                           urllib.parse.quote(images[0]), o["Culture"][:80], o["DateText"][:60]]
    return reduire(oeuvres, plafond)


def finlande(dossier, plafond):
    """La Galerie nationale de Finlande (Ateneum, Kiasma, Sinebrychoff) : ses œuvres, sans les pages de
    carnets ni les lettres, ni celles déjà venues de Wikidata (<dossier>/helsinki) : le nom de leur
    image finit par leur numéro d'inventaire (« … - A II 1721-1 - Finnish National Gallery.jpg »)."""
    def plat(texte):
        return re.sub(r"[\W_]+", "", texte.lower())

    def dire(valeur, *langues):
        return next((t.strip() for l in langues if (t := (valeur or {}).get(l)) and t.strip()), "")

    connues = {plat(urllib.parse.unquote(m)) for f in (dossier / "helsinki").glob("*.json")
               for m in re.findall(r"%20-%20((?:(?!%20-%20)[^\"])+)%20-%20Finnish%20National", f.read_text(encoding="utf-8"))}
    oeuvres = {}
    for o in json.loads(demander(FINLANDE, 300)):
        titre = re.sub(r"\s+", " ", dire(o.get("title"), "en", "fi", "sv"))
        images = [m for m in o.get("multimedia") or [] if m.get("license") == "CC0" and (m.get("jpg") or {}).get("250") and m["jpg"].get("1000")]
        numero = o.get("inventoryNumber") or ""
        if dire(o.get("category"), "en") != "artwork" or not titre or not images or plat(numero) in connues:
            continue
        gens = [p for p in o.get("people") or [] if re.search(r"artist|photographer|engraver|etcher|sculptor", dire(p.get("role"), "en"), re.I)]
        if any((p.get("deathYear") or 0) > DERNIERE_MORT or not p.get("deathYear") and (p.get("birthYear") or 0) > DERNIERE_MORT - 90 for p in gens):
            continue
        # « attributed to », « follower »… : l'œuvre reste, sans l'attribuer.
        signe = [(nom, p.get("birthYear") or "", p.get("deathYear") or "") for p in gens if not p.get("attribution")
                 and not re.search(r"tuntematon|unknown|okänd", nom := f"{p.get('firstName') or ''} {p.get('familyName') or ''}".strip(), re.I) and nom]
        artiste, ne, mort = signe[0] if signe else ("", "", "")
        debut, fin = o.get("yearFrom") or o.get("yearTo"), o.get("yearTo") or o.get("yearFrom")
        if fin and max(debut, fin) > DERNIERE_ANNEE or not fin and not mort or fin and fin > SANS_MORT and signe and not mort:
            continue
        image = min(images, key=lambda m: (not m.get("isRiaDisplayImage"), m.get("ordinal") or 0))
        chemin = re.fullmatch(r"/media-assets/(\d+)/jpg/250/([\w.-]+)", image["jpg"]["250"])
        if not chemin:
            continue
        date = "" if not fin else str(fin) if debut == fin else f"{debut}–{fin}"
        oeuvres[str(o["objectId"])] = [
            str(o["objectId"]), titre[:200], artiste, str(ne), str(mort), str(debut or ""), str(fin or ""),
            ", ".join(t for c in o.get("classifications") or [] if (t := dire(c, "en"))),
            ", ".join(t for m in o.get("materials") or [] if (t := dire(m, "en")))[:120], f"{chemin[1]}/jpg/250/{chemin[2]}", "", date]
    return reduire(oeuvres, plafond)


def washington(dossier, plafond):
    """La National Gallery of Art (Washington) : les œuvres que Wikidata ne connaît pas (<dossier>/washington,
    au même numéro), surtout des estampes, des photographies et des dessins."""
    csv.field_size_limit(10_000_000)

    def tableau(nom):
        return csv.DictReader(io.StringIO(demander(f"{WASHINGTON}{nom}.csv", 120)))

    with ThreadPoolExecutor(4) as fils:
        fiches, images, personnes, liens = fils.map(tableau, ("objects", "published_images", "constituents", "objects_constituents"))
    connues = {o[0] for f in (dossier / "washington").glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]}
    vues = {}
    for i in images:
        if i["openaccess"] == "1" and i["viewtype"] == "primary" and i["depictstmsobjectid"] not in connues:
            vues.setdefault(i["depictstmsobjectid"], i["uuid"])
    gens = {p["constituentid"]: p for p in personnes}
    auteurs = {}
    for l in liens:
        # L'imprimeur, l'éditeur et l'auteur du livre n'ont pas fait l'image.
        if l["objectid"] in vues and l["roletype"] == "artist" and not re.search(
                r"printer|publisher|author|editor|edition|translat|workshop|process|proof|technic|supervis|dedicat|compiler|bookbind|related", l["role"], re.I):
            auteurs.setdefault(l["objectid"], []).append((int(l["displayorder"] or 0), l, gens[l["constituentid"]]))
    oeuvres = {}
    for o in fiches:
        numero, titre = o["objectid"], re.sub(r"<[^>]+>|\s+", " ", o["title"]).strip()
        if numero not in vues or not titre or o["isvirtual"] == "1" or o["classification"] == "Technical Material":
            continue
        signe, peuple, recent = [], "", False
        for _, lien, p in sorted(auteurs.get(numero, []), key=lambda a: a[0]):
            if p["constituenttype"] == "anonymous":
                peuple = peuple or ("" if INCERTAIN.search(p["forwarddisplayname"]) else p["forwarddisplayname"])
                continue
            _, ne, mort = personne(f"{'&' if p['constituenttype'] == 'corporate' else 'X'}, {p['displaydate']}")
            recent |= bool(mort and int(mort) > DERNIERE_MORT or p["endyear"].isdigit() and int(p["endyear"]) > DERNIERE_MORT
                           or not mort and ne and int(ne) > DERNIERE_MORT - 90)
            # « after », « Follower of »… : l'œuvre reste, sans l'attribuer.
            if lien["prefix"] in ("", "and", ",", "with") and "after" not in lien["role"]:
                signe.append((p["forwarddisplayname"], ne, mort, p["constituenttype"]))
        artiste, ne, mort, genre = signe[0] if signe else ("", "", "", "")
        debut, fin = (int(o[c]) if re.fullmatch(r"-?\d+", o[c]) else None for c in ("beginyear", "endyear"))
        if (recent or fin is not None and fin > DERNIERE_ANNEE or fin is None and not mort
                or fin is not None and fin > SANS_MORT and any(not m and g != "corporate" for _, _, m, g in signe)):
            continue
        # Sans date, le musée donne les années de vie de l'artiste.
        date = "" if o["displaydate"].strip() in ("", "n.d.", "unknown date") else o["displaydate"].strip()[:60]
        oeuvres[numero] = [numero, titre[:200], artiste, ne, mort, "" if debut is None or not date else str(debut),
                           "" if fin is None else str(fin), ", ".join(t for t in (o["classification"], o["subclassification"]) if t),
                           o["medium"][:120], vues[numero], "" if signe else peuple[:80], date]
    return reduire(oeuvres, plafond)


def getty(dossier, plafond):
    """Le J. Paul Getty Museum (Los Angeles) : ses objets dont l'image est libre, sans ceux déjà venus de
    Wikidata (<dossier>/getty) : le même titre et le même artiste, ou, pour
    un tableau, presque (« Portrait of Omai », « Portrait of Mai (“Omai”) »)."""
    def poser(debut, choix, motif):
        """Les lignes d'une question, pour les objets libres dont l'identifiant commence par `debut`."""
        requete = f"""PREFIX crm: <http://www.cidoc-crm.org/cidoc-crm/> PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
            PREFIX aat: <http://vocab.getty.edu/aat/> SELECT DISTINCT ?o {choix} WHERE {{
            ?o crm:P104_is_subject_to/crm:P2_has_type <http://creativecommons.org/publicdomain/zero/1.0/> .
            FILTER(STRSTARTS(STR(?o), "{GETTY}object/{debut}")) {motif} }}"""
        reponse = json.loads(demander(f"{GETTY}sparql?format=json&query=" + urllib.parse.quote(" ".join(requete.split())), 120))
        return [{k: v["value"] for k, v in l.items()} for l in reponse["results"]["bindings"]]

    texte = "crm:P67i_is_referred_to_by ?d . ?d crm:P2_has_type {} ; crm:P190_has_symbolic_content ?v"
    questions = {
        "image": ("?v", "?o crm:P138i_has_representation ?v"),
        "titre": ("?v", "?o rdfs:label ?v"),
        "page": ("?v", '?o crm:P129i_is_subject_of ?v . FILTER(CONTAINS(STR(?v), "getty.edu/art/collection/object/"))'),
        "auteur": ("?v", "?o crm:P108i_was_produced_by ?p . ?p " + texte.format("<https://data.getty.edu/local/thesaurus/producer-description>")),
        "type": ("?v", "?o crm:P2_has_type ?t . ?t crm:P2_has_type aat:300435444 ; rdfs:label ?v"),
        "technique": ("?v", "?o " + texte.format("aat:300435429")),
        "lieu": ("?v", "?o " + texte.format("aat:300435448")),
        "culture": ("?v", "?o " + texte.format("aat:300055768")),
        "date": ("?v ?a ?b", """?o crm:P108i_was_produced_by/crm:P4_has_time-span ?t . ?t crm:P82a_begin_of_the_begin ?a ; crm:P82b_end_of_the_end ?b .
            OPTIONAL { ?t crm:P1_is_identified_by/crm:P190_has_symbolic_content ?v }"""),
    }

    def plat(texte):
        return re.sub(r"[\W_]+", "", texte.lower())

    def mots(texte):
        return set(re.findall(r"[a-z]{4,}", unicodedata.normalize("NFD", texte).encode("ascii", "ignore").decode().lower()))

    def presque(titre, artiste, annee, autre):
        a, b = mots(titre), mots(autre[1])
        return (plat(artiste.split()[-1]) == plat((autre[2].split() or ["-"])[-1]) and a and b and len(a & b) >= 0.6 * min(len(a), len(b))
                and (annee is None or not autre[5] or abs(annee - int(autre[5])) <= 10))

    avant = [o for f in (dossier / "getty").glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]]
    connues = {(plat(o[1]), plat(o[2])) for o in avant}

    def part(debut):
        fiches = {}
        for nom, question in questions.items():
            for l in poser(debut, *question):
                fiches.setdefault(l["o"], {}).setdefault(nom, []).append(l)
        return [f for f in fiches.values() if {"image", "titre", "page"} <= f.keys()]

    oeuvres = {}
    # Deux questions à la fois, pas plus : le service est partagé.
    with ThreadPoolExecutor(2) as fils:
        for f in (f for fiches in fils.map(part, "0123456789abcdef") for f in fiches):
            def dire(nom):
                return re.sub(r"<[^>]+>|\s+", " ", f[nom][0]["v"]).strip() if nom in f and "v" in f[nom][0] else ""

            image = re.fullmatch(r"https://media\.getty\.edu/iiif/image/([\w-]+)/full/full/0/default\.jpg", f["image"][0]["v"])
            numero = f["page"][0]["v"].rsplit("/", 1)[-1]
            # « Irises (90.PA.20) », « Canon Table Page (Ms. 119 (2017.41), fol. 3) » : le titre, puis la cote.
            # « [Tepee] » : un titre donné par le musée.
            titre = re.sub(r"\s*\((?:Mss?\. |[\w.]*\d[\w.]*)(?:[^()]|\([^()]*\))*\)$", "", dire("titre"))
            titre = re.sub(r"^\[([^\[\]]*)\]$", r"\1", titre).strip()
            types = sorted({l["v"].split(" (")[0] for l in f.get("type", [])})
            if not image or not titre or not re.fullmatch(r"\w+", numero) or types == ["Miscellaneous"]:
                continue
            noms = [l["v"] for l in f.get("auteur", [])]
            gens = [personne(n) for n in noms if not INCERTAIN.search(n) and not re.match(r"(shop|manufactory|studio|assistant)s? of", n, re.I)]
            if any(mort and int(mort) > DERNIERE_MORT or not mort and ne and int(ne) > DERNIERE_MORT - 90 for _, ne, mort in map(personne, noms)):
                continue
            artiste, ne, mort = gens[0] if gens else ("", "", "")
            if (plat(titre), plat(artiste)) in connues:
                continue
            debut, fin = (int(m[0]) if (m := re.match(r"-?\d+", f["date"][0][c])) else None for c in "ab") if "date" in f else (None, None)
            if (fin is not None and fin > DERNIERE_ANNEE or fin is None and not mort
                    or fin is not None and fin > SANS_MORT and any(nom and not mort and not ENTREPRISE.search(nom) for nom, _, mort in gens)):
                continue
            if "Paintings" in types and artiste and any(presque(titre, artiste, debut, o) for o in avant):
                continue
            # « Nadar [Gaspard Félix Tournachon] ».
            artiste = re.sub(r"\s*\[.*\]$", "", artiste) or artiste
            oeuvres[numero] = [numero, titre[:200], artiste, ne, mort, "" if debut is None else str(debut), "" if fin is None else str(fin),
                               ", ".join(types[:3]), dire("technique")[:120], image[1], (dire("lieu") or dire("culture"))[:80], dire("date")[:60]]
    return reduire(oeuvres, plafond)


# À la bibliothèque de New York : ceux qui ont fait l'image (ni le collectionneur, ni l'auteur du livre)…
IMAGIERS = ("Artist", "Illuminator", "Calligrapher", "Illustrator", "Photographer", "Etcher", "Printmaker", "Wood engraver", "Engraver",
            "Lithographer", "Costume designer", "Architect", "Sculptor", "Cartographer")
# … et ce qui n'est pas une œuvre à regarder seule : planches d'atlas, menus, vues stéréoscopiques, papiers, partitions, plans de travaux.
DOCUMENTS = re.compile(r"stereo|menus?\b|post ?cards?|^atlas|sheet music|songs|papers|records|directory|Spezialkarte|gazetteer|baseball|"
                       r"museum of modern art|scrapbook|construction|water supply|subway|cable road|theatre collection|magazine|forum", re.I)


def new_york(dossier, plafond):
    """La New York Public Library : estampes, photographies, planches d'histoire naturelle, manuscrits peints et
    cartes anciennes, signées, que la bibliothèque dit sans droits connus."""
    del dossier

    def lire(n):
        oeuvres = {}
        for ligne in demander(f"{NEW_YORK}pd_items_{n}.ndjson", 180).split("\n"):
            if not ligne.strip():
                continue
            o = json.loads(ligne)
            vue = re.search(r"[?&]id=(\w+)", (o["captures"] or [""])[0])
            titre = re.sub(r"<[^>]+>|\s+", " ", re.sub(r"\[cont[^\]]*\]", "", html.unescape(o["title"] or ""))).strip(" .")
            titre = titre.replace("]]", "]")
            # « Chichi] = [About to breastfeed] » : un crochet sans son pareil.
            titre = re.sub(r"^([^\[]*)\]|\[([^\]]*)$", lambda m: (m[1] or "") + (m[2] or ""), titre)
            titre = titre[1:-1].strip(" .") if re.fullmatch(r"\[[^\[\]]*\]", titre) else titre
            fonds = re.sub(r"\s+", " ", html.unescape(o["parentHierarchy"] or "").split(" / ")[0])
            types = " ".join(o["resourceType"])
            genres = [g["text"] for g in o["genre"] if g["text"]]
            if (not vue or not titre or not re.search("image|cartographic|dimensional", types)
                    or any(DOCUMENTS.search(t) for t in (fonds, *genres))):
                continue
            gens = []
            for c in o["contributor"]:
                rang = min((IMAGIERS.index(r) for r in c["contributorRole"] if r in IMAGIERS), default=None)
                if rang is not None and c["contributorType"] == "personal" and isinstance(c["contributorName"], str) \
                        and not INCERTAIN.search(c["contributorName"]):
                    gens.append((rang, *auteur_new_york(c["contributorName"])))
            gens.sort(key=lambda g: g[0])
            dates = [int(a) for a in (o["dateStart"], o["dateEnd"]) if a and 1000 <= int(a) <= 2100]
            # « Tarjumah-i Shâhnâmah », 1026 : l'an 1026 de l'hégire, soit 1617.
            if re.search("Tarjumah|Shâhnâmah", fonds):
                dates = [round(a * 0.970224 + 621.57) if a < 1300 else a for a in dates]
            debut, fin = (min(dates), max(dates)) if dates else (None, None)
            # Un livre réimprimé, une photographie d'une œuvre : la date doit aller avec la vie de l'auteur.
            if (not gens or fin is not None and fin > DERNIERE_ANNEE or fin is None and not gens[0][3]
                    or any(m and int(m) > DERNIERE_MORT or not m and n and int(n) > DERNIERE_MORT - 90 for _, _, n, m in gens)
                    or (fin is None or fin > SANS_MORT) and any(not m for _, _, _, m in gens)):
                continue
            # Une gravure faite longtemps après la mort du peintre est au graveur.
            rang, artiste, ne, mort = next((g for g in gens if g[2] and g[3] and debut and int(g[2]) + 12 <= debut <= int(g[3]) + 10), gens[0])
            genre = "Map" if IMAGIERS[rang] == "Cartographer" or re.search(r"cartographic|\bmaps\b", f"{types} {fonds} {genres}", re.I) else ""
            formes = [f for f in o["physicalDescriptionForm"] if f and not re.search("digital|born", f, re.I)]
            technique = "; ".join(dict.fromkeys([*genres, *formes]))
            # « Indian photographs » : l'Amérique, et non l'Inde.
            fonds = "" if re.search(r"\bIndians?\b", fonds) else fonds.strip(" .[]")[:120]
            numero = o["UUID"]
            oeuvres[numero] = [numero, titre[:200], artiste, ne, mort, "" if debut is None else str(debut), "" if fin is None else str(fin),
                               genre or ("Manuscript" if "manuscripts collection" in fonds else TYPES_NEW_YORK.get(IMAGIERS[rang], "")), technique[:120], vue[1], fonds]
        return oeuvres

    oeuvres = {}
    with ThreadPoolExecutor(2) as fils:
        for lot in fils.map(lire, range(1, 5)):
            oeuvres.update(lot)
    return reduire(oeuvres, plafond)


TYPES_NEW_YORK = {"Photographer": "Photograph", "Etcher": "Print", "Printmaker": "Print", "Wood engraver": "Print", "Engraver": "Print",
                  "Lithographer": "Print", "Artist": "Print", "Illustrator": "Print", "Illuminator": "Manuscript",
                  "Calligrapher": "Manuscript", "Costume designer": "Drawing", "Architect": "Drawing", "Sculptor": "Sculpture"}


def auteur_new_york(texte):
    """« Sander, F. (Frederick) (1847-1920) » → (« Frederick Sander », « 1847 », « 1920 »)."""
    vie = re.search(r"\(([^()]*\d{4}[^()]*)\)\s*$", texte)
    nom = texte[:vie.start()] if vie else re.sub(r",\s*(?:b\.|ca\.|fl\.)?\s*\d{4}.*$", "", texte)
    entier = re.search(r"\((?!active|fl\.)([^()\d?]+)\)", nom)
    nom = re.sub(r"\s*\([^()]*\)", "", nom).strip(" ,")
    morceaux = [m for m in re.split(r"\s*,\s*", nom) if m and not re.search(r"\d|\?|\bca\.|\bactive\b", m)]
    if len(morceaux) > 1 and morceaux[1][0].islower():
        nom = f"{morceaux[0]} {morceaux[1]}"  # « Leonardo, da Vinci »
    elif morceaux:
        prenom = [entier[1] if entier else morceaux[1]] if len(morceaux) > 1 else []
        nom = " ".join([*prenom, morceaux[0], *(m for m in morceaux[2:] if re.fullmatch(r"(Jr|Sr|I+)\.?", m))])
    nom = " ".join(nom.split())
    _, ne, mort = personne(f"X, {vie[1] if vie else texte}")
    return nom, ne, mort


def deja_la(oeuvres, dossier, cle):
    """Les portraits déjà venus de Wikidata (<dossier>/<cle>) : le même numéro d'inventaire dans le
    nom de leur image (« … - NPG.76.6 - … », « … - 1985.66.326,784 - Smithsonian … »), ou un tableau, une
    sculpture ou un objet du même titre et du même artiste."""
    def plat(texte):
        return re.sub(r"[\W_]+", "", texte.lower())

    connues = [o for f in (dossier / cle).glob("*.json") for o in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]]
    numeros = {plat(n) for o in connues for n in re.findall(r"(?:S[/_ .])?NPG[ ._]\d+[ ._]\w+|(?<= - )[\w.,]+(?= - Smithsonian American)", urllib.parse.unquote(o[9]))}
    titres = {(plat(o[1]), plat(o[2])) for o in connues}
    return {k: o for k, o in oeuvres.items() if plat(k.removeprefix("npg_")) not in numeros
            and plat(re.sub(r"^SAAM-|_\d+$", "", o[9])) not in numeros
            and not (re.match("Painting|Sculpture|Decorative", o[7]) and (plat(o[1]), plat(o[2])) in titres)}


def reduire(oeuvres, plafond):
    lignes = [oeuvres[k] for k in sorted(oeuvres)]
    if len(lignes) > plafond:
        # `choisir` range par numéro : le rang sert de numéro.
        rangs = {str(i): o for i, o in enumerate(lignes)}
        lignes = [rangs[o[0]] for o in choisir([[k, *o[1:]] for k, o in rangs.items()], plafond)]
    return lignes, len(oeuvres)


def smithsonian(code, plafond, dossier):
    adresses = demander(f"{SMITHSONIAN}{code}/index.txt").split()
    oeuvres = {}

    def lire(adresse):
        return [o for l in demander(adresse).splitlines() if l.strip() and (o := oeuvre(json.loads(l)))]

    with ThreadPoolExecutor(8) as fils:
        for lignes in fils.map(lire, adresses):
            oeuvres.update((o[0], o) for o in lignes)
    connu = {"npg": "portraits-washington", "saam": "smithsonian"}.get(code)
    if connu:
        oeuvres = deja_la(oeuvres, dossier, connu)
    return reduire(oeuvres, plafond)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sortie = Path(sys.argv[1]) / "ouvertes"
    sortie.mkdir(parents=True, exist_ok=True)
    fichier = sortie / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    script = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:12]
    rate = 0
    for cle in sys.argv[2:] or MUSEES:
        avant = etat.get(cle, {})
        if avant.get("script") == script and time.time() - avant.get("faite", 0) < RECENTE * 86400:
            continue
        try:
            code, plafond = MUSEES[cle]
            autres = {"walters": walters, "finlande": finlande, "washington": washington, "getty": getty, "new_york": new_york}
            lignes, trouvees = autres[code](sortie.parent, plafond) if code in autres else smithsonian(code, plafond, sortie.parent)
        except OSError as erreur:
            print(f"::warning::{cle} : {erreur}", flush=True)
            rate = 1
            continue
        # Une réponse amputée ne remplace pas une bonne liste.
        if len(lignes) < avant.get("oeuvres", 1) / 2:
            print(f"::warning::{cle} : {len(lignes)} œuvres, au lieu de {avant.get('oeuvres')}", flush=True)
            rate = 1
            continue
        ecrire(sortie / cle, lignes)
        etat[cle] = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(lignes),
                     "contenu": contenu(sortie / cle), "script": script, "faite": int(time.time())}
        fichier.write_text(json.dumps(etat, indent=1) + "\n", encoding="utf-8")
        print(f"{cle} : {len(lignes)} œuvres, sur {trouvees} libres", flush=True)
    sys.exit(rate)


if __name__ == "__main__":
    main()
