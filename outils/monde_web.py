#!/usr/bin/env python3
"""Les collections du monde sur le site exporté : la page /monde/ et ses données.

  python3 outils/monde_web.py <collections> <vignettes> <site>

  <collections>  le dossier écrit par outils/collections_monde.py (collections.json)
  <vignettes>    le dossier des vignettes du cache de la moisson (<œuvre>.jpg)
  <site>         l'export du site (dist/)

Écrit dans <site>/monde/ :
  index.html            la page, faite de l'accueil exporté (même en-tête, même pied, même
                        style), avec app.js et app.css (outils/monde/)
  donnees/index.json    les musées, les catégories, les siècles, les identifiants
  donnees/liste.json    une ligne par œuvre, pour parcourir et chercher (titre, artiste,
                        date, année, catégorie, musée)
  donnees/liste-c.json  index.json et liste.json ensemble, par colonnes : ce que lisent les
                        pages du site (un quart de moins à télécharger)
  donnees/par-artiste/NNN.json  les œuvres de chaque artiste (pour sa page de l'Explorer)
  donnees/debuts/<vue>.json     le début de chaque catégorie, musée et siècle (ouverts directement)
  donnees/par-oeuvre/NNN.json   chaque œuvre, avec son rang (pour sa fiche ouverte directement)
  donnees/fiches-NNN.json  le détail, par 1 000 œuvres (technique, texte, liens…)
  v/<œuvre>.webp        les vignettes (320 px, WebP) ; l'image en grand vient du musée

Il ajoute aussi « Collections » au menu de toutes les pages et une entrée sur l'accueil.
Python et Pillow (pour les vignettes en WebP).
"""

import concurrent.futures
import html
import json
import re
import os
import shutil
import sys
import time
import unicodedata
from pathlib import Path

from categories import affiner

from PIL import Image

ICI = Path(__file__).resolve().parent
PAR_FICHIER = 1000
# Les vignettes hébergées sur le site (WebP, ~7 Ko) : au plus tant, pour que le site reste
# sous la limite de GitHub Pages (1 Go) en laissant ~180 Mo aux catalogues des artistes
# (dist/api). Au-delà, l'œuvre est montrée quand même : sa vignette vient du musée.
MAX_HEBERGEES = int(os.environ.get("ARTEON_VIGNETTES", 65_000))


def fine(n):
    """166904 → « 166 904 » (espace fine insécable)."""
    return f"{n:,}".replace(",", "\u202f")


def textes_accueil(code, n_gardees, n_musees):
    """Les entrées Collections, Musées et Explorer de l'accueil, dans une langue."""
    gardees, musees = range(n_gardees), range(n_musees)
    return {
        "fr": (f"Les collections du monde", f"{fine(len(gardees))} œuvres du domaine public de {len(musees)} grands musées : "
               "Chicago, Cleveland, New York, Washington (la National Gallery et le Smithsonian), Minneapolis et Copenhague. Chercher, parcourir, regarder en grand.",
               "Les musées", "Les vrais musées reproduits dans ARTEON, leurs plans salle par salle, et le Grand Musée ARTEON.",
               "Explorer", "Les artistes de A à Z, la chronologie, les thèmes, et le jeu « Qui l'a fait ? »."),
        "en": ("World collections", f"{fine(len(gardees))} public-domain works from {len(musees)} great museums: "
               "Chicago, Cleveland, New York, Washington (the National Gallery and the Smithsonian), Minneapolis and Copenhagen. Search, browse, view them large.",
               "Museums", "The real museums reproduced in ARTEON, their plans room by room, and the Grand ARTEON Museum.",
               "Explore", "Artists from A to Z, the timeline, themes, and the “Who made it?” game."),
        "es": ("Colecciones del mundo", f"{fine(len(gardees))} obras de dominio público de {len(musees)} grandes museos: "
               "Chicago, Cleveland, Nueva York, Washington (la National Gallery y el Smithsonian), Mineápolis y Copenhague. Buscar, recorrer, ver en grande.",
               "Museos", "Los museos reales reproducidos en ARTEON, sus planos sala por sala y el Gran Museo ARTEON.",
               "Explorar", "Los artistas de la A a la Z, la cronología, los temas y el juego «¿Quién lo hizo?»."),
        "de": ("Sammlungen der Welt", f"{fine(len(gardees))} gemeinfreie Werke aus {len(musees)} großen Museen: "
               "Chicago, Cleveland, New York, Washington (die National Gallery und das Smithsonian), Minneapolis und Kopenhagen. Suchen, stöbern, groß ansehen.",
               "Museen", "Die echten Museen, die ARTEON nachbildet, ihre Pläne Saal für Saal, und das Große ARTEON-Museum.",
               "Erkunden", "Die Künstler von A bis Z, die Zeitleiste, die Themen und das Spiel „Wer war’s?“."),
        "it": ("Collezioni del mondo", f"{fine(len(gardees))} opere di pubblico dominio da {len(musees)} grandi musei: "
               "Chicago, Cleveland, New York, Washington (la National Gallery e lo Smithsonian), Minneapolis e Copenaghen. Cerca, sfoglia, guarda in grande.",
               "Musei", "I musei veri ricostruiti in ARTEON, le loro piante sala per sala e il Grande Museo ARTEON.",
               "Esplora", "Gli artisti dalla A alla Z, la cronologia, i temi e il gioco «Chi l'ha fatto?»."),
        "pt": ("Coleções do mundo", f"{fine(len(gardees))} obras de domínio público de {len(musees)} grandes museus: "
               "Chicago, Cleveland, Nova Iorque, Washington (a National Gallery e o Smithsonian), Mineápolis e Copenhaga. Pesquisar, percorrer, ver em grande.",
               "Museus", "Os museus reais reproduzidos no ARTEON, as suas plantas sala a sala e o Grande Museu ARTEON.",
               "Explorar", "Os artistas de A a Z, a cronologia, os temas e o jogo «Quem o fez?»."),
    }[code]


def textes_exposition(code, propres, n):
    """L'annonce et la section des œuvres liées d'une exposition, dans une langue."""
    return {
        "fr": ("Toutes les œuvres de l'exposition et de ses artistes",
               f"Les {propres} œuvres de la visite, {fine(n)} œuvres liées dans les collections du monde, et toutes les œuvres de chaque artiste dans les musées, sur la même page →",
               f"{fine(n)} œuvres de plus dans les collections du monde",
               "Les œuvres des mêmes artistes et du même sujet dans les grands musées, de la plus ancienne à la plus récente.",
               f"Toutes les œuvres : {fine(propres + n)}…",
               f"Cette page les montre toutes : les {propres} de la visite 3D d'abord, puis celles des collections du monde, puis toutes les œuvres de chaque artiste dans les musées du monde. Tout s'affiche de soi-même : touchez une œuvre pour la voir en grand."),
        "en": ("All the works of the exhibition and its artists",
               f"The {propres} works on the tour, {fine(n)} related works in the world collections, and every work by each artist in the museums, all on one page →",
               f"{fine(n)} more works in the world collections",
               "Works by the same artists and on the same subject in the great museums, from oldest to most recent.",
               f"All the works: {fine(propres + n)}…",
               f"This page shows them all: the {propres} on the 3D tour first, then those in the world collections, then every work by each artist in the world's museums. Everything loads by itself: tap a work to see it full screen."),
        "es": ("Todas las obras de la exposición y de sus artistas",
               f"Las {propres} obras de la visita, {fine(n)} obras relacionadas en las colecciones del mundo y todas las obras de cada artista en los museos, en la misma página →",
               f"{fine(n)} obras más en las colecciones del mundo",
               "Obras de los mismos artistas y del mismo tema en los grandes museos, de la más antigua a la más reciente.",
               f"Todas las obras: {fine(propres + n)}…",
               f"Esta página las muestra todas: primero las {propres} de la visita 3D, luego las de las colecciones del mundo y después todas las obras de cada artista en los museos del mundo. Todo se muestra solo: toque una obra para verla en grande."),
        "de": ("Alle Werke der Ausstellung und ihrer Künstler",
               f"Die {propres} Werke des Rundgangs, {fine(n)} verwandte Werke in den Sammlungen der Welt und alle Werke jedes Künstlers in den Museen, auf einer Seite →",
               f"{fine(n)} weitere Werke in den Sammlungen der Welt",
               "Werke derselben Künstler und zum selben Thema in den großen Museen, vom ältesten bis zum jüngsten.",
               f"Alle Werke: {fine(propres + n)} …",
               f"Diese Seite zeigt sie alle: zuerst die {propres} des 3D-Rundgangs, dann die aus den Sammlungen der Welt, dann alle Werke jedes Künstlers in den Museen der Welt. Alles lädt von selbst: Tippen Sie auf ein Werk, um es groß zu sehen."),
        "it": ("Tutte le opere della mostra e dei suoi artisti",
               f"Le {propres} opere della visita, {fine(n)} opere collegate nelle collezioni del mondo e tutte le opere di ogni artista nei musei, nella stessa pagina →",
               f"{fine(n)} opere in più nelle collezioni del mondo",
               "Opere degli stessi artisti e sullo stesso tema nei grandi musei, dalla più antica alla più recente.",
               f"Tutte le opere: {fine(propres + n)}…",
               f"Questa pagina le mostra tutte: prima le {propres} della visita 3D, poi quelle delle collezioni del mondo, poi tutte le opere di ogni artista nei musei del mondo. Tutto si carica da sé: tocca un'opera per vederla in grande."),
        "pt": ("Todas as obras da exposição e dos seus artistas",
               f"As {propres} obras da visita, {fine(n)} obras relacionadas nas coleções do mundo e todas as obras de cada artista nos museus, na mesma página →",
               f"{fine(n)} obras a mais nas coleções do mundo",
               "Obras dos mesmos artistas e do mesmo tema nos grandes museus, da mais antiga à mais recente.",
               f"Todas as obras: {fine(propres + n)}…",
               f"Esta página mostra-as todas: primeiro as {propres} da visita 3D, depois as das coleções do mundo e, por fim, todas as obras de cada artista nos museus do mundo. Tudo aparece sozinho: toque numa obra para a ver em grande."),
    }[code]


LANGUES_CODES = ["fr", "en", "es", "de", "it", "pt"]
MOTS_OEUVRES = {"fr": ("œuvres", "en 3D"), "en": ("works", "in 3D"), "es": ("obras", "en 3D"),
                "de": ("Werke", "in 3D"), "it": ("opere", "in 3D"), "pt": ("obras", "em 3D")}


def html_entree(p, textes):
    """Les trois entrées de l'accueil (Collections, Musées, Explorer)."""
    return (f'<div class="monde-entrees">'
            f'<a class="monde-accueil" href="{p}/monde/"><div><strong>{textes[0]}</strong><span>{textes[1]}</span></div></a>'
            f'<a class="monde-accueil musees" href="{p}/musees/"><div><strong>{textes[2]}</strong><span>{textes[3]}</span></div></a>'
            f'<a class="monde-accueil explorer" href="{p}/explorer/"><div><strong>{textes[4]}</strong><span>{textes[5]}</span></div></a>'
            "</div>")


def html_exposition(code, p, slug, propres, n, artistes_json):
    """L'annonce (présentation), la section et l'en-tête (page des œuvres) d'une exposition."""
    titre, phrase, titre_page, phrase_page, total, suite = textes_exposition(code, propres, n)
    presentation = (f'<section class="monde-liees"><a class="monde-accueil" href="{p}/{slug}/oeuvres/#oeuvres-liees"><div>'
                    f'<strong>{titre}</strong><span>{phrase}</span></div></a></section>')
    section = (f'<section class="monde monde-suite" id="oeuvres-liees" data-exposition="{slug}" '
               f'data-visite="{propres}" data-artistes="{artistes_json}">'
               f'<section class="monde-liees-collections"><h2 class="section-title">{titre_page}</h2>'
               f'<p class="lead">{phrase_page}</p><p class="monde-compte"></p><div class="monde-grille"></div></section>'
               '</section>')
    annonce = (f'<p class="monde-total"><strong id="total-oeuvres">{total}</strong> {suite} '
               f'<a href="#oeuvres-liees">↓</a></p>')
    return {"liees": n, "total": fine(propres + n), "presentation": presentation, "section": section, "annonce": annonce}


def artistes_de(exposition):
    """Les artistes d'une exposition (noms du catalogue français), pour liees.js."""
    artistes = []
    for w in exposition["works"]:
        a = w.get("artist") or exposition.get("artist")
        if a and a != "Artiste inconnu" and a not in artistes:
            artistes.append(a)
    return html.escape(json.dumps(artistes, ensure_ascii=False), quote=True)


def pages_depuis(site_url, sortie):
    """donnees/pages.json d'après un site en ligne (le serveur Heroku et ses collections sur
    Nuage), sans refaire la moisson : `python3 outils/monde_web.py --pages <site> <fichier>`."""
    import urllib.request
    lire = lambda chemin: json.loads(urllib.request.urlopen(f"{site_url.rstrip('/')}/{chemin}", timeout=300).read())
    catalogue = lire("catalogue.json")
    index = lire("monde/donnees/index.json")
    liees = lire("monde/donnees/expositions.json")
    liste = lire("monde/donnees/liste.json")
    annuaire = lire("monde/annuaire.json")
    noms = {w.get("artist") or ex.get("artist") for ex in catalogue["exhibitions"] for w in ex["works"]}
    noms |= {r[1] for r in liste if isinstance(r, list) and len(r) > 1}
    noms |= {a[0] for a in annuaire}
    noms -= {None, "", "Artiste inconnu"}
    chiffres = {"oeuvres": sum(len(ex["works"]) for ex in catalogue["exhibitions"]) + len(liste),
                "artistes": len({cle_nom(n) for n in noms})}
    blocs = {}
    for code in LANGUES_CODES:
        p = "" if code == "fr" else f"/{code}"
        mot, en3d = MOTS_OEUVRES[code]
        b = {"accueil": html_entree(p, textes_accueil(code, index["total"], len(index["musees"]))),
             "mot": mot, "en3d": en3d, "expositions": {}}
        for ex in catalogue["exhibitions"]:
            if ex["slug"] in liees:
                b["expositions"][ex["slug"]] = html_exposition(code, p, ex["slug"], len(ex["works"]),
                                                               len(liees[ex["slug"]]["indices"]), artistes_de(ex))
        blocs[code] = b
    Path(sortie).parent.mkdir(parents=True, exist_ok=True)
    Path(sortie).write_text(json.dumps({"chiffres": chiffres, "langues": blocs}, ensure_ascii=False, separators=(",", ":")),
                            encoding="utf-8")
    print(f"✓ {sortie} : {chiffres['oeuvres']} œuvres, {chiffres['artistes']} artistes, "
          f"{len(blocs['fr']['expositions'])} expositions liées")


def rang(y):
    if y <= -100000:
        return -999999
    return -((-y - 1) // 100 + 1) if y < 0 else (y - 1) // 100 + 1


def romain(n):
    table = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"),
             (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
    out = ""
    for v, l in table:
        while n >= v:
            out += l
            n -= v
    return out


def titre_siecle(r):
    if r == -999999:
        return "Avant l'histoire"
    n = abs(r)
    return f"{romain(n)}{'ᵉʳ' if n == 1 else 'ᵉ'} siècle" + (" av. J.-C." if r < 0 else "")


ALIAS = json.loads((ICI / "monde" / "alias.json").read_text(encoding="utf-8"))


def plier(texte):
    texte = str(texte or "").replace("œ", "oe").replace("Œ", "oe").replace("æ", "ae").replace("Æ", "ae")
    return "".join(c for c in unicodedata.normalize("NFD", texte) if not unicodedata.combining(c)).lower()


def cle_nom(nom):
    """La clé d'un artiste, la même que dans Explorer (explorer.js, cleNom) et dans l'app :
    « Rembrandt (Rembrandt van Rijn) », « Rembrandt van Rijn » et « Rembrandt » ne font qu'un."""
    n = str(nom or "").strip()
    m = re.match(r"^(.+?)\s*\((.+)\)$", n)
    if m:
        premier = (plier(m.group(1)).split() or [""])[0]
        n = m.group(2) if premier in plier(m.group(2)) else m.group(1)
    k = " ".join(re.sub(r"[-‐–'’.,]", " ", plier(n)).split())
    return ALIAS.get(k, k)


LIENS = json.loads((ICI / "monde" / "liens_expositions.json").read_text(encoding="utf-8"))


def oeuvres_liees(catalogue, gardees):
    """Pour chaque exposition, toutes les œuvres des collections du monde qui s'y rattachent
    (outils/monde/liens_expositions.json) : celles de ses artistes, et celles qui
    répondent à ses conditions (catégories, mots, origine, années). De la plus ancienne à la
    plus récente."""
    inconnu = cle_nom("Artiste inconnu")
    cles = [cle_nom(o.get("a")) for o in gardees]
    resultat = {}
    for ex in catalogue["exhibitions"]:
        if ex.get("ephemeral"):
            continue
        r = LIENS.get(ex["slug"], {})
        noms = {cle_nom(w.get("artist") or ex.get("artist")) for w in ex["works"]}
        noms |= {cle_nom(a) for a in r.get("artistes", [])}
        noms -= {inconnu, ""}
        categories = set(r.get("categories", []))
        mots = re.compile(r["mots"], re.I) if r.get("mots") else None
        origine = re.compile(r["origine"], re.I) if r.get("origine") else None
        conditions = bool(categories or mots or origine)
        de, a = r.get("de", -10**9), r.get("a", 10**9)
        indices = []
        for i, o in enumerate(gardees):
            y = o.get("y")
            if y is not None and not de <= y <= a:
                continue
            if cles[i] in noms and not r.get("seulement_conditions"):
                indices.append(i)
                continue
            if not conditions:
                continue
            if categories and o.get("c", "Autres objets") not in categories:
                continue
            texte = o.get("t", "") if r.get("dans_titre") else f"{o.get('t', '')} {o.get('m', '')} {o.get('o', '')}"
            if mots and not mots.search(texte):
                continue
            if origine and not origine.search(f"{o.get('o', '')} {o.get('v', '')} {o.get('a', '')}"):
                continue
            indices.append(i)
        indices.sort(key=lambda i: (gardees[i].get("y") is None, gardees[i].get("y") or 0, gardees[i].get("t", "")))
        resultat[ex["slug"]] = {"nom": ex.get("short_name") or ex["title"], "titre": ex["title"], "indices": indices}
    return resultat


def puces_de_visite(texte, n):
    """Les puces « Œuvres dans la visite » de la page de la galerie 3D, ramenées aux œuvres
    liées qui existent : avec 4 œuvres liées, « 10 + 24 des collections » devient
    « 10 + 4 des collections » et les puces au-delà disparaissent."""
    def puce(m):
        valeur = int(m.group(2))
        puce.vues.append(valeur)
        if valeur == 0 or valeur <= n:
            return m.group(0)
        # La première puce au-dessus du nombre d'œuvres liées les montre toutes ; les suivantes s'en vont.
        precedentes = [v for v in puce.vues[:-1] if v > 0]
        if n == 0 or any(v >= n for v in precedentes):
            return ""
        return m.group(1) + m.group(3).replace(f"+ {valeur} ", f"+ {n} ", 1) + "</a>"
    puce.vues = []
    return re.sub(r'(<a class="chip[^"]*" href="[^"]*" data-oeuvres="(\d+)">)([^<]*)</a>', puce, texte)


def en_webp(chemins):
    """Une vignette JPEG du cache, réécrite en WebP (qualité 50 : ~6 Ko au lieu de ~10).
    Le WebP est gardé à côté, dans le cache (`vignettes-webp/`) : la construction suivante
    le reprend tel quel au lieu de le refaire (65 000 conversions, 4 minutes)."""
    source, garde, cible = chemins
    if not (garde.exists() and garde.stat().st_size > 0 and garde.stat().st_mtime >= source.stat().st_mtime):
        with Image.open(source) as image:
            image.convert("RGB").save(garde, "WEBP", quality=50, method=6)
    try:
        os.link(garde, cible)
    except OSError:
        shutil.copyfile(garde, cible)


# Les lignes de liste-debut.json : trois paquets de toutAfficher (commun.js), plus d'un écran.
DEBUT = 1200


# Les vignettes des musées (« vu ») : presque toutes suivent le gabarit de leur musée, et
# seule la partie qui change est écrite dans liste-c.json (« {} » dans le gabarit).
GABARITS = {
    "washington": "https://api.nga.gov/iiif/{}/full/!320,320/0/default.jpg",
    "smithsonian": "https://ids.si.edu/ids/deliveryService?id={}&max=320",
    "met": "https://commons.wikimedia.org/wiki/Special:FilePath/{}?width=330",
    "cleveland": "https://openaccess-cdn.clevelandart.org/{}/{}_web.jpg",
    "mia": "https://1.api.artsmia.org/400/{}.jpg",
}


def raccourcir(vu, identifiant, cle, gabarit):
    """La vignette du musée sans son gabarit et l'identifiant sans le nom du musée (ou tels
    quels, l'identifiant précédé de « = », quand ils ne suivent pas la règle)."""
    court = vu or 0
    avant, _, apres = gabarit.partition("{}")
    if vu and avant and vu.startswith(avant):
        milieu = vu[len(avant):].split("/")[0] if "{}" in apres else vu[len(avant):len(vu) - len(apres)]
        if milieu and not milieu.startswith("http") and gabarit.replace("{}", milieu) == vu:
            court = milieu
    prefixe = cle + "-"
    suite = identifiant[len(prefixe):]
    return court, (suite if identifiant.startswith(prefixe) and not suite.startswith("=") else "=" + identifiant)


# Les œuvres de chaque artiste, réparties en tant de fichiers (donnees/par-artiste/NNN.json) :
# le même nombre et le même calcul que dans outils/monde/explorer.js (paquetDe).
PAQUETS = 512


def paquet_de(cle):
    h = 0
    code = cle.encode("utf-16-le")
    for n in range(0, len(code), 2):
        h = (h * 31 + code[n] + 256 * code[n + 1]) % 65521
    return h % PAQUETS


def par_artiste(liste, index):
    """Les œuvres des collections rangées par artiste (sa clé, cle_nom), en PAQUETS fichiers de
    quelques Ko : la page d'un artiste de l'Explorer lit le sien au lieu de toute la liste
    (5 Mo compressés). Une œuvre : [musée, identifiant, titre, date, année, vignette]."""
    cles = [m["cle"] for m in index["musees"]]
    gabarits = [GABARITS.get(c, "") for c in cles]
    paquets = [{} for _ in range(PAQUETS)]
    for l, i in zip(liste, index["ids"]):
        if not l[1] or l[1] == "Artiste inconnu":
            continue
        cle = cle_nom(l[1])
        court, suite = raccourcir(l[7] if len(l) > 7 else "", i, cles[l[5]], gabarits[l[5]])
        paquets[paquet_de(cle)].setdefault(cle, []).append([l[5], suite, l[0], l[2], l[3]] + ([court] if court else []))
    return [{"musees": cles, "gabarits": gabarits, "artistes": p} for p in paquets]


# Les lignes du début d'une catégorie, d'un musée ou d'un siècle (donnees/debuts/) : un paquet
# de toutAfficher (commun.js).
DEBUT_VUE = 400


def debuts_des_vues(liste, index):
    """Le début de chaque catégorie, de chaque musée et de chaque siècle (les mêmes filtres que
    outils/monde/app.js, filtrer) : la vue, ouverte directement, s'affiche avec lui au lieu
    d'attendre toute la liste (5 Mo compressés). { nom du fichier : { n: le nombre d'œuvres de
    la vue, ids, l: les premières lignes } } ; le nom porte la valeur en UTF-8, en hexadécimal."""
    vues = {}
    for n, l in enumerate(liste):
        cles = [("categorie", l[4]), ("musee", index["musees"][l[5]]["cle"])]
        if l[3] is not None:
            cles.append(("siecle", str(rang(l[3]))))
        for genre, valeur in cles:
            vues.setdefault(f"{genre}-{valeur.encode('utf-8').hex()}", []).append(n)
    return {nom: {"n": len(rangs), "ids": [index["ids"][n] for n in rangs[:DEBUT_VUE]],
                  "l": [liste[n] for n in rangs[:DEBUT_VUE]]}
            for nom, rangs in vues.items()}


def par_oeuvre(liste, index):
    """Chaque œuvre des collections dans un des PAQUETS fichiers de quelques Ko, d'après son
    identifiant : sa fiche, ouverte directement, lit le sien au lieu de toute la liste (5 Mo
    compressés). Une œuvre : son rang dans la liste, puis sa ligne (la vignette du musée
    sans son gabarit)."""
    cles = [m["cle"] for m in index["musees"]]
    gabarits = [GABARITS.get(c, "") for c in cles]
    paquets = [{} for _ in range(PAQUETS)]
    for n, (l, i) in enumerate(zip(liste, index["ids"])):
        court, _ = raccourcir(l[7] if len(l) > 7 else "", i, cles[l[5]], gabarits[l[5]])
        paquets[paquet_de(i)][i] = [n] + l[:7] + ([court] if court else [])
    return [{"gabarits": gabarits, "oeuvres": p} for p in paquets]


def ligne_seule(paquets, identifiant):
    """Le rang et la ligne d'une œuvre relus dans son paquet (le même calcul que
    outils/monde/app.js, oeuvreSeule)."""
    p = paquets[paquet_de(identifiant)]
    n, *l = p["oeuvres"][identifiant]
    if len(l) > 7 and not l[7].startswith("http"):
        l[7] = p["gabarits"][l[5]].replace("{}", l[7])
    return n, l


def en_colonnes(liste, index):
    """liste.json et index.json en un seul fichier, par colonnes (liste-c.json) : un quart de
    moins à télécharger (les valeurs qui se ressemblent se suivent, les artistes et les
    catégories ne sont écrits qu'une fois, les identifiants sans le nom du musée, les
    vignettes des musées sans leur gabarit). Les pages du site le déplient en lignes
    (outils/monde/liste.js) ; liste.json et index.json restent pour l'application iOS."""
    cles = [m["cle"] for m in index["musees"]]
    gabarits = [GABARITS.get(c, "") for c in cles]
    artistes, categories = {}, {}  # nom -> rang, dans l'ordre de première apparition
    vignettes, identifiants = [], []
    for l, i in zip(liste, index["ids"]):
        k = l[5]
        artistes.setdefault(l[1], len(artistes))
        categories.setdefault(l[4], len(categories))
        court, suite = raccourcir(l[7] if len(l) > 7 else "", i, cles[k], gabarits[k])
        vignettes.append(court)
        identifiants.append(suite)
    return {k: v for k, v in index.items() if k != "ids"} | {
        "gabarits": gabarits,
        "artistes": list(artistes),
        "noms": list(categories),
        "t": [l[0] for l in liste],
        "a": [artistes[l[1]] for l in liste],
        "d": [l[2] for l in liste],
        "y": [l[3] for l in liste],
        "c": [categories[l[4]] for l in liste],
        "k": [l[5] for l in liste],
        "r": [l[6] for l in liste],
        "v": vignettes,
        "i": identifiants,
    }


def en_lignes(c):
    """L'inverse d'en_colonnes (le même calcul que outils/monde/liste.js) : (liste, ids)."""
    cles = [m["cle"] for m in c["musees"]]
    liste, ids = [], []
    for n in range(len(c["t"])):
        k, v, i = c["k"][n], c["v"][n], c["i"][n]
        ligne = [c["t"][n], c["artistes"][c["a"][n]], c["d"][n], c["y"][n], c["noms"][c["c"][n]], k, c["r"][n]]
        if v:
            ligne.append(v if v.startswith("http") else c["gabarits"][k].replace("{}", v))
        liste.append(ligne)
        ids.append(i[1:] if i.startswith("=") else f"{cles[k]}-{i}")
    return liste, ids


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    collections, vignettes, site = (Path(a) for a in sys.argv[1:])
    donnees = json.loads((collections / "collections.json").read_text(encoding="utf-8"))
    oeuvres = donnees["oeuvres"]
    musees = donnees["musees"]
    position = {m["cle"]: i for i, m in enumerate(musees)}

    sortie = site / "monde"
    shutil.rmtree(sortie, ignore_errors=True)
    (sortie / "donnees").mkdir(parents=True)
    (sortie / "v").mkdir()

    # Les vignettes : seules les œuvres qui en ont une sont gardées, en WebP (deux fois plus
    # léger que le JPEG : toutes les œuvres tiennent sur le site).
    gardees = [o for o in oeuvres if (vignettes / f"{o['i']}.jpg").exists()]

    # La réserve : toutes les autres œuvres libres trouvées par la moisson. Leur vignette est
    # hébergée quand la moisson l'a téléchargée ; sinon elle vient du musée (« vu »).
    fichier_reserve = collections / "reserve.json"
    if fichier_reserve.exists():
        vus = {o["i"] for o in gardees}
        sur_le_site = len(gardees)
        for o in json.loads(fichier_reserve.read_text(encoding="utf-8")):
            if o.get("k") not in position or o["i"] in vus:
                continue
            local = (vignettes / f"{o['i']}.jpg").exists()
            if local and sur_le_site < MAX_HEBERGEES:
                o.pop("vu", None)
                sur_le_site += 1
            elif not o.get("vu"):
                continue  # ni vignette hébergée, ni vignette du musée
            vus.add(o["i"])
            gardees.append(o)
    a_convertir = [o["i"] for o in gardees if not o.get("vu")]
    hebergees = len(a_convertir)
    with concurrent.futures.ProcessPoolExecutor() as pool:
        gardes = vignettes.parent / "vignettes-webp"
        gardes.mkdir(exist_ok=True)
        list(pool.map(en_webp, [(vignettes / f"{i}.jpg", gardes / f"{i}.webp", sortie / "v" / f"{i}.webp")
                                for i in a_convertir], chunksize=500))

    # La catégorie affichée : plus fine que celle de la moisson (outils/categories.py). Celle
    # de la moisson reste dans les fiches, pour les liens avec les expositions.
    fines = [affiner(o.get("c", "Autres objets"), o.get("t"), o.get("m"), o.get("o")) for o in gardees]
    liste = [[o["t"], o.get("a", ""), o.get("d", ""), o.get("y"), fine,
              position[o["k"]], o.get("r")] + ([o["vu"]] if o.get("vu") else []) for o, fine in zip(gardees, fines)]
    categories, siecles = {}, {}
    for o, fine in zip(gardees, fines):
        categories[fine] = categories.get(fine, 0) + 1
        if o.get("y") is not None:
            r = rang(o["y"])
            siecles[r] = siecles.get(r, 0) + 1
    index = {
        "date": donnees.get("date"),
        "total": len(gardees),
        "hebergees": hebergees,
        "parFichier": PAR_FICHIER,
        "musees": [{"cle": m["cle"], "nom": m["nom"], "ville": m["ville"], "couleur": m.get("couleur", "#1d3f8f"),
                    "licence": m.get("licence", ""), "oeuvres": sum(1 for o in gardees if o["k"] == m["cle"])}
                   for m in musees],
        "categories": sorted(categories.items(), key=lambda kv: -kv[1]),
        "siecles": [[r, titre_siecle(r), n] for r, n in sorted(siecles.items())],
        "ids": [o["i"] for o in gardees],
    }
    compact = {"ensure_ascii": False, "separators": (",", ":")}
    # La version de cette mise en ligne : les pages la demandent toujours au réseau et s'en
    # servent pour ne jamais mélanger les fichiers de deux mises en ligne (memoire.js).
    (sortie / "donnees" / "version.json").write_text(json.dumps({"v": f"{int(time.time()):x}"}), encoding="utf-8")
    (sortie / "donnees" / "index.json").write_text(json.dumps(index, **compact), encoding="utf-8")
    (sortie / "donnees" / "liste.json").write_text(json.dumps(liste, **compact), encoding="utf-8")
    # La même chose pour les pages du site, en un fichier et un quart plus léger.
    colonnes = en_colonnes(liste, index)
    if en_lignes(colonnes) != (liste, index["ids"]):
        sys.exit("liste-c.json ne redonne pas liste.json")
    (sortie / "donnees" / "liste-c.json").write_text(json.dumps(colonnes, **compact), encoding="utf-8")
    # Les œuvres de chaque artiste, pour sa page de l'Explorer.
    (sortie / "donnees" / "par-artiste").mkdir()
    for n, paquet in enumerate(par_artiste(liste, index)):
        (sortie / "donnees" / "par-artiste" / f"{n:03d}.json").write_text(json.dumps(paquet, **compact), encoding="utf-8")
    # Chaque œuvre, pour sa fiche ouverte directement.
    seules = par_oeuvre(liste, index)
    if any(ligne_seule(seules, i) != (n, l) for n, (l, i) in enumerate(zip(liste, index["ids"]))):
        sys.exit("par-oeuvre ne redonne pas liste.json")
    (sortie / "donnees" / "par-oeuvre").mkdir()
    for n, paquet in enumerate(seules):
        (sortie / "donnees" / "par-oeuvre" / f"{n:03d}.json").write_text(json.dumps(paquet, **compact), encoding="utf-8")
    # Le début de chaque catégorie, de chaque musée et de chaque siècle.
    (sortie / "donnees" / "debuts").mkdir()
    for nom, debut in debuts_des_vues(liste, index).items():
        (sortie / "donnees" / "debuts" / f"{nom}.json").write_text(json.dumps(debut, **compact), encoding="utf-8")
    # Le début de la liste (les premières œuvres de la page « Toutes les œuvres ») : la page
    # s'affiche avec lui, et liste.json (3,6 Mo compressés) arrive pendant qu'on regarde.
    (sortie / "donnees" / "liste-debut.json").write_text(json.dumps(liste[:DEBUT], **compact), encoding="utf-8")
    # L'en-tête de l'index, sans les 166 000 identifiants (656 Ko compressés) : seulement ceux du
    # début de la liste. La page « Toutes les œuvres » s'affiche avec lui et liste-debut.json ;
    # index.json complet (l'application iOS le lit aussi) arrive avec liste.json.
    entete = {k: v for k, v in index.items() if k != "ids"} | {"idsDebut": index["ids"][:DEBUT]}
    (sortie / "donnees" / "entete.json").write_text(json.dumps(entete, **compact), encoding="utf-8")
    # Les artistes des collections, en petit (quelques centaines de Ko au lieu des 3,6 Mo
    # compressés de liste.json) : la liste de l'Explorer s'affiche avec, et liste.json n'arrive
    # qu'ensuite, pour la page d'un artiste. [nom, nombre d'œuvres, identifiant et vignette
    # chez le musée de la première].
    artistes = {}
    for o in gardees:
        nom = o.get("a", "")
        if nom and nom != "Artiste inconnu":
            if nom in artistes:
                artistes[nom][1] += 1
            else:
                artistes[nom] = [nom, 1, o["i"], o.get("vu", "")]
    (sortie / "donnees" / "artistes.json").write_text(json.dumps(list(artistes.values()), **compact), encoding="utf-8")
    for n in range(0, len(gardees), PAR_FICHIER):
        fiches = [{k: o[k] for k in ("v", "m", "s", "o", "x", "u", "w", "g") if o.get(k)}
                  for o in gardees[n:n + PAR_FICHIER]]
        (sortie / "donnees" / f"fiches-{n // PAR_FICHIER:03d}.json").write_text(
            json.dumps(fiches, **compact), encoding="utf-8")
    for fichier in sorted((ICI / "monde").iterdir()):
        if fichier.suffix in (".js", ".css", ".json"):
            shutil.copyfile(fichier, sortie / fichier.name)

    # Les pages, dans chaque langue (/, /en/, /es/) : l'accueil exporté de cette langue,
    # dont on garde l'en-tête (le menu), le style et le pied.
    LANGUES = {
        "fr": {"prefixe": "", "js": "demande JavaScript.", "monde": "Les collections du monde", "musees": "Les musées", "explorer": "Explorer"},
        "en": {"prefixe": "/en", "js": "needs JavaScript.", "monde": "World collections", "musees": "Museums", "explorer": "Explore"},
        "es": {"prefixe": "/es", "js": "necesita JavaScript.", "monde": "Colecciones del mundo", "musees": "Museos", "explorer": "Explorar"},
        "de": {"prefixe": "/de", "js": "benötigt JavaScript.", "monde": "Sammlungen der Welt", "musees": "Museen", "explorer": "Erkunden"},
        "it": {"prefixe": "/it", "js": "richiede JavaScript.", "monde": "Collezioni del mondo", "musees": "Musei", "explorer": "Esplora"},
        "pt": {"prefixe": "/pt", "js": "precisa de JavaScript.", "monde": "Coleções do mundo", "musees": "Museus", "explorer": "Explorar"},
    }
    fine = lambda n: f"{n:,}".replace(",", " ")
    # Ce que ce script ajoute aux pages exportées, aussi en données (donnees/pages.json) : le
    # serveur Heroku, qui fait ses pages lui-même, l'y ajoute à son tour (src/embellir.rs).
    blocs = {code: {"accueil": "", "expositions": {}} for code in LANGUES}
    accueil_fr = (site / "index.html").read_text(encoding="utf-8")
    base = re.search(r'<a class="logo" href="([^"]*)/"', accueil_fr).group(1)
    for code, L in LANGUES.items():
        dossier_langue = site / L["prefixe"].lstrip("/") if L["prefixe"] else site
        if not (dossier_langue / "index.html").exists():
            continue
        accueil = (dossier_langue / "index.html").read_text(encoding="utf-8")
        debut, fin = accueil.index('<main class="page">'), accueil.index("</main>") + len("</main>")

        def ecrire(dossier, titre, script):
            page = (accueil[:debut]
                    + f'<main class="page"><div class="monde" id="monde"><noscript>{titre} {L["js"]}'
                      "</noscript></div></main>"
                    + accueil[fin:])
            page = re.sub(r"<title>[^<]*</title>", f"<title>{titre} · ARTEON</title>", page, count=1)
            page = page.replace(' class="current"', "").replace(' aria-current="page"', "")
            # Les liens vers les autres langues : cette page-ci, pas l'accueil.
            for autre in LANGUES.values():
                racine = f'{base}{autre["prefixe"]}/'
                page = page.replace(f'hreflang="{[k for k, v in LANGUES.items() if v is autre][0]}" href="{racine}"',
                                    f'hreflang="{[k for k, v in LANGUES.items() if v is autre][0]}" href="{racine}{dossier}/"')
                page = page.replace(f'href="{racine}" hreflang=', f'href="{racine}{dossier}/" hreflang=')
            page = page.replace("</head>", f'<link rel="stylesheet" href="{base}/monde/app.css"/></head>', 1)
            page = page.replace("</body>", f'<script type="module" src="{base}/monde/{script}"></script></body>', 1)
            (dossier_langue / dossier).mkdir(parents=True, exist_ok=True)
            (dossier_langue / dossier / "index.html").write_text(page, encoding="utf-8")

        ecrire("monde", L["monde"], "app.js")
        ecrire("musees", L["musees"], "musees.js")
        ecrire("explorer", L["explorer"], "explorer.js")

        # L'accueil : l'entrée des musées, des collections et d'Explorer.
        p = f'{base}{L["prefixe"]}'
        textes = textes_accueil(code, len(gardees), len(musees))
        entree = html_entree(p, textes)
        blocs[code]["accueil"] = entree
        if "monde-entrees" not in accueil and '<section class="exhibitions ephemeral"' in accueil:
            accueil = accueil.replace('<section class="exhibitions ephemeral"', entree + '<section class="exhibitions ephemeral"', 1)
            accueil = accueil.replace("</head>", f'<link rel="stylesheet" href="{base}/monde/app.css"/></head>', 1)
        (dossier_langue / "index.html").write_text(accueil, encoding="utf-8")

    # Les mêmes nombres partout, dans les trois langues : le pied de page de chaque page et
    # l'accueil comptent les œuvres des expositions ET des collections du monde, et tous
    # leurs artistes.
    catalogue = json.loads((site / "catalogue.json").read_text(encoding="utf-8"))
    noms = {w.get("artist") or ex.get("artist") for ex in catalogue["exhibitions"] for w in ex["works"]}
    noms |= {o.get("a") for o in gardees}
    # … et l'annuaire : tous les artistes du domaine public dont les musées montrent une œuvre.
    annuaire = ICI / "monde" / "annuaire.json"
    if annuaire.exists():
        noms |= {a[0] for a in json.loads(annuaire.read_text(encoding="utf-8"))}
    noms -= {None, "", "Artiste inconnu"}
    artistes = len({cle_nom(n) for n in noms})
    oeuvres_expositions = sum(len(ex["works"]) for ex in catalogue["exhibitions"])
    oeuvres = oeuvres_expositions + len(gardees)
    chiffre = r"\d[\d  , ]*"
    mots = [  # (expositions, œuvres, artistes, « artistes et ateliers »)
        ("expositions", "œuvres", "artistes", "artistes et ateliers"),
        ("exhibitions", "works", "artists", "artists and workshops"),
        ("exposiciones", "obras", "artistas", "artistas y talleres"),
        ("Ausstellungen", "Werke", "Künstler", "Künstler und Werkstätten"),
        ("mostre", "opere", "artisti", "artisti e botteghe"),
        ("exposições", "obras", "artistas", "artistas e oficinas"),
    ]
    for fichier in site.rglob("*.html"):
        texte = fichier.read_text(encoding="utf-8")
        neuf = texte
        for ex_, oe, ar, ateliers in mots:
            neuf = re.sub(rf"(class=\"footer-figures\">{chiffre} {ex_} · ){chiffre} {oe} · {chiffre} {ar}",
                          rf"\g<1>{fine(oeuvres)} {oe} · {fine(artistes)} {ar}", neuf)
            neuf = re.sub(rf"{chiffre} {ateliers}: ", f"{fine(artistes)} {ateliers}: ", neuf)
            neuf = re.sub(rf"{chiffre} {ateliers} : ", f"{fine(artistes)} {ateliers} : ", neuf)
            neuf = re.sub(rf"<strong>{chiffre}</strong><span>{oe}</span>",
                          f"<strong>{fine(oeuvres)}</strong><span>{oe}</span>", neuf)
            neuf = re.sub(rf"<strong>{chiffre}</strong><span>{ar}</span>",
                          f"<strong>{fine(artistes)}</strong><span>{ar}</span>", neuf)
        if neuf != texte:
            fichier.write_text(neuf, encoding="utf-8")
    print(f"✓ partout : {fine(oeuvres)} œuvres ({oeuvres_expositions} dans les expositions), {fine(artistes)} artistes")
    chiffres = {"oeuvres": oeuvres, "artistes": artistes}

    # Chaque exposition : toutes ses œuvres liées dans les collections du monde, sur une page
    # (/monde/#/exposition/<nom>), annoncée en tête de la page de l'exposition.
    liees = oeuvres_liees(catalogue, gardees)
    (sortie / "donnees" / "expositions.json").write_text(json.dumps(liees, **compact), encoding="utf-8")
    mots_oeuvres = {"fr": ("œuvres", "en 3D"), "en": ("works", "in 3D"), "es": ("obras", "en 3D"),
                    "de": ("Werke", "in 3D"), "it": ("opere", "in 3D"), "pt": ("obras", "em 3D")}
    for code in blocs:
        blocs[code]["mot"], blocs[code]["en3d"] = mots_oeuvres[code]
    # Une exposition sans aucune œuvre liée : la visite n'a que son accrochage d'origine.
    for ex in catalogue["exhibitions"]:
        if ex["slug"] not in liees:
            for L in LANGUES.values():
                page = (site / L["prefixe"].lstrip("/") if L["prefixe"] else site) / ex["slug"] / "galerie" / "index.html"
                if page.exists():
                    texte = page.read_text(encoding="utf-8")
                    ajuste = puces_de_visite(texte, 0)
                    if ajuste != texte:
                        page.write_text(ajuste, encoding="utf-8")
    for slug, info in liees.items():
        n = len(info["indices"])
        exposition = next(ex for ex in catalogue["exhibitions"] if ex["slug"] == slug)
        propres = len(exposition["works"])
        # Les artistes de l'exposition : la page « Œuvres » demande à l'API toutes leurs
        # autres œuvres dans les musées du monde (outils/monde/liees.js).
        artistes = []
        for w in exposition["works"]:
            a = w.get("artist") or exposition.get("artist")
            if a and a != "Artiste inconnu" and a not in artistes:
                artistes.append(a)
        artistes_json = html.escape(json.dumps(artistes, ensure_ascii=False), quote=True)
        # Les œuvres liées, prêtes à afficher sur la page « Œuvres » de l'exposition
        # (outils/monde/liees.js) : identifiant, titre, artiste, date, vignette du musée.
        (sortie / "donnees" / f"expo-{slug}.json").write_text(json.dumps(
            [[gardees[i]["i"], gardees[i]["t"], gardees[i].get("a", ""), gardees[i].get("d", "")]
             + ([gardees[i]["vu"]] if gardees[i].get("vu") else []) for i in info["indices"]], **compact), encoding="utf-8")
        for code, L in LANGUES.items():
            dossier_langue = site / L["prefixe"].lstrip("/") if L["prefixe"] else site
            p = f'{base}{L["prefixe"]}'
            css = f'<link rel="stylesheet" href="{base}/monde/app.css"/></head>'
            bloc = html_exposition(code, p, slug, propres, n, artistes_json)
            blocs[code]["expositions"][slug] = bloc
            presentation, section, annonce = bloc["presentation"], bloc["section"], bloc["annonce"]
            # La galerie 3D : les puces ne proposent que les œuvres liées qui existent.
            page = dossier_langue / slug / "galerie" / "index.html"
            if page.exists() and n < 120:
                texte = page.read_text(encoding="utf-8")
                ajuste = puces_de_visite(texte, n)
                if ajuste != texte:
                    page.write_text(ajuste, encoding="utf-8")
            # La présentation : l'annonce, qui mène à la page des œuvres.
            page = dossier_langue / slug / "index.html"
            if page.exists():
                texte = page.read_text(encoding="utf-8")
                if "monde-liees" not in texte and '<section class="building"' in texte:
                    texte = texte.replace('<section class="building"', presentation + '<section class="building"', 1)
                    if "monde/app.css" not in texte:
                        texte = texte.replace("</head>", css, 1)
                    page.write_text(texte, encoding="utf-8")
            # La page des œuvres : toutes, à la suite de celles de la visite.
            page = dossier_langue / slug / "oeuvres" / "index.html"
            if page.exists():
                texte = page.read_text(encoding="utf-8")
                if 'id="oeuvres-liees"' not in texte and "</main>" in texte:
                    texte = texte.replace("</main>", section + "</main>", 1)
                    # En tête de page : le nombre de toutes les œuvres (complété par liees.js).
                    texte = texte.replace("</h1>", "</h1>" + annonce, 1)
                    if "monde/app.css" not in texte:
                        texte = texte.replace("</head>", css, 1)
                    texte = texte.replace("</body>", f'<script type="module" src="{base}/monde/liees.js"></script></body>', 1)
                    page.write_text(texte, encoding="utf-8")
            # L'accueil : la carte de l'exposition compte toutes ses œuvres.
            accueil = dossier_langue / "index.html"
            if accueil.exists():
                texte = accueil.read_text(encoding="utf-8")
                mot, en3d = mots_oeuvres[code]
                neuf = re.sub(rf'(<article class="ex-card[^>]*id="{re.escape(slug)}".*?<p class="tag">)(\d+) {mot} · ',
                              rf"\g<1>{fine(propres + n)} {mot} · \g<2> {en3d} · ", texte, count=1, flags=re.S)
                if neuf != texte:
                    accueil.write_text(neuf, encoding="utf-8")
    print(f"✓ expositions : {sum(len(v['indices']) for v in liees.values())} liens vers les collections du monde")
    (sortie / "donnees" / "pages.json").write_text(
        json.dumps({"chiffres": chiffres, "langues": blocs}, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    taille = sum(f.stat().st_size for f in sortie.rglob("*") if f.is_file())
    print(f"✓ /monde/ : {len(gardees)} œuvres, {taille / 1e6:.0f} Mo")


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--pages":
        pages_depuis(sys.argv[2], sys.argv[3])
    else:
        main()
