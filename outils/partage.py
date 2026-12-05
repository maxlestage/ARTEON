#!/usr/bin/env python3
"""Les images de partage du site (Open Graph, 1200 × 630), en français, anglais et espagnol.

Quand on partage une page d'ARTEON (depuis le site ou depuis l'application, qui partage
l'adresse de la page), Messages, WhatsApp, Instagram, Facebook… affichent cette carte :

- `partage/<langue>/arteon.jpg` : l'accueil et les pages générales ;
- `partage/<langue>/<exposition>.jpg` : une exposition, avec l'œuvre de sa vitrine ;
- `partage/<langue>/<exposition>/<œuvre>.jpg` : une œuvre, avec son cartel.

Les cartes reprennent la charte du site (src/style.rs, thème clair) et la police Inter
(assets/fonts/, licence OFL). Elles se font d'après le site exporté, qui a tout : les trois
catalogues (catalogue.json, en/catalogue.json, es/catalogue.json) et les images.

    python3 outils/partage.py dist

Les adresses des cartes sont celles que donne `share_image` dans src/main.rs.
"""

import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

RACINE = Path(__file__).resolve().parent.parent
POLICES = RACINE / "assets" / "fonts"
W, H = 1200, 630

# La charte du site (src/style.rs)
BG = (251, 251, 253)
FG = (22, 22, 29)
MUTED = (93, 93, 110)
LINE = (228, 228, 236)
CARD = (255, 255, 255)
BLUE = (29, 63, 143)
YELLOW = (242, 183, 5)
RED = (212, 87, 42)
GREEN = (47, 107, 79)

TEXTES = {
    "fr": dict(
        where="Site · iPhone · iPad",
        kicker="Un musée virtuel en 3D",
        title="Toute l'histoire de l'art, à visiter en 3D",
        exhibitions="expositions", rooms="salles en 3D", works="œuvres",
        work_kicker="Exposition · {}",
    ),
    "en": dict(
        where="Web · iPhone · iPad",
        kicker="A 3D virtual museum",
        title="All of art history, to visit in 3D",
        exhibitions="exhibitions", rooms="rooms in 3D", works="works",
        work_kicker="Exhibition · {}",
    ),
    "es": dict(
        where="Web · iPhone · iPad",
        kicker="Un museo virtual en 3D",
        title="Toda la historia del arte, para visitar en 3D",
        exhibitions="exposiciones", rooms="salas en 3D", works="obras",
        work_kicker="Exposición · {}",
    ),
    "de": dict(
        where="Web · iPhone · iPad",
        kicker="Ein virtuelles 3D-Museum",
        title="Die ganze Kunstgeschichte, in 3D zu besuchen",
        exhibitions="Ausstellungen", rooms="Säle in 3D", works="Werke",
        work_kicker="Ausstellung · {}",
    ),
    "it": dict(
        where="Web · iPhone · iPad",
        kicker="Un museo virtuale in 3D",
        title="Tutta la storia dell'arte, da visitare in 3D",
        exhibitions="mostre", rooms="sale in 3D", works="opere",
        work_kicker="Mostra · {}",
    ),
    "pt": dict(
        where="Web · iPhone · iPad",
        kicker="Um museu virtual em 3D",
        title="Toda a história da arte, para visitar em 3D",
        exhibitions="exposições", rooms="salas em 3D", works="obras",
        work_kicker="Exposição · {}",
    ),
}
# Les langues dont chaque œuvre a sa propre carte ; dans les autres, une œuvre partage la
# carte de son exposition (src/main.rs, share_image) : le site reste léger.
# Aucune pour l'instant : le site est servi par Heroku, dont l'application compilée doit rester
# sous 500 Mo (une carte par œuvre et par langue, c'est 150 Mo de plus).
CARTES_OEUVRES: set[str] = set()
# Les œuvres de l'accueil : les vitrines de quatre expositions, si elles sont là.
VITRINES = ["van-gogh", "klimt", "vermeer-rembrandt", "monet"]

_polices = {}


def police(graisse, taille):
    cle = (graisse, taille)
    if cle not in _polices:
        _polices[cle] = ImageFont.truetype(str(POLICES / f"Inter-{graisse}.otf"), taille)
    return _polices[cle]


def nombre(n, langue):
    """166904 → « 166 904 » (espace fine insécable), « 166,904 » en anglais, « 166.904 » en allemand."""
    texte = f"{n:,}"
    return texte if langue == "en" else texte.replace(",", "." if langue == "de" else " ")


def couleur(hexa):
    hexa = (hexa or "#1d3f8f").lstrip("#")
    return tuple(int(hexa[i:i + 2], 16) for i in (0, 2, 4))


def encre(c):
    """La couleur d'accent assombrie pour du texte (comme --accent-ink du site)."""
    return tuple(int(v * 0.85) for v in c)


def espace(d, xy, texte, font, fill, pas):
    x, y = xy
    for ch in texte:
        d.text((x, y), ch, font=font, fill=fill, anchor="ls")
        x += d.textlength(ch, font=font) + pas
    return x


def ajuste(d, texte, graisse, taille, largeur, minimum=14):
    while taille > minimum and d.textlength(texte, font=police(graisse, taille)) > largeur:
        taille -= 1
    return police(graisse, taille)


def lignes(d, texte, font, largeur, maximum):
    """Le texte coupé en lignes de `largeur` au plus ; `None` s'il en faut plus de `maximum`."""
    mots, resultat, ligne = texte.split(), [], ""
    for mot in mots:
        essai = f"{ligne} {mot}".strip()
        if d.textlength(essai, font=font) <= largeur:
            ligne = essai
        else:
            if ligne:
                resultat.append(ligne)
            ligne = mot
    if ligne:
        resultat.append(ligne)
    return resultat if len(resultat) <= maximum else None


def titre(d, texte, x, y, largeur, tailles=(46, 42, 38, 34, 30), maximum=3):
    """Le titre en gras, le plus grand qui tient en `maximum` lignes. Renvoie le bas du titre."""
    for taille in tailles:
        font = police("Bold", taille)
        coupe = lignes(d, texte, font, largeur, maximum)
        if coupe:
            break
    else:
        coupe = lignes(d, texte, font, largeur, 99)[:maximum]
        coupe[-1] = coupe[-1].rstrip(" ,.;:") + "…"
    interligne = round(taille * 1.16)
    for i, ligne in enumerate(coupe):
        d.text((x, y + taille + i * interligne), ligne, font=font, fill=FG, anchor="ls")
    return y + taille + (len(coupe) - 1) * interligne


def ombre(img, boite, rayon=14, flou=22, alpha=38, dy=10):
    masque = Image.new("L", img.size, 0)
    x0, y0, x1, y1 = boite
    ImageDraw.Draw(masque).rounded_rectangle([x0, y0 + dy, x1, y1 + dy], rayon, fill=alpha)
    masque = masque.filter(ImageFilter.GaussianBlur(flou))
    return Image.composite(Image.new("RGB", img.size, (15, 26, 58)), img, masque)


def oeuvre_en_carte(img, chemin, boite):
    """L'image d'une œuvre dans une carte blanche, centrée dans `boite` (sinon rien)."""
    x0, y0, x1, y1 = boite
    try:
        art = Image.open(chemin).convert("RGB")
    except (OSError, ValueError):
        return img
    marge = 20
    echelle = min((x1 - x0 - 2 * marge) / art.width, (y1 - y0 - 2 * marge) / art.height)
    aw, ah = max(1, round(art.width * echelle)), max(1, round(art.height * echelle))
    art = art.resize((aw, ah), Image.LANCZOS)
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    carte = (cx - aw // 2 - marge, cy - ah // 2 - marge, cx + aw // 2 + marge, cy + ah // 2 + marge)
    img = ombre(img, carte)
    ImageDraw.Draw(img).rounded_rectangle(carte, 14, fill=CARD)
    img.paste(art, (cx - aw // 2, cy - ah // 2))
    return img


def entete(img, d, x, textes):
    icone = Image.open(RACINE / "public" / "icons" / "icon-512.png").convert("RGBA").resize((60, 60), Image.LANCZOS)
    img.paste(icone, (x, 44), icone)
    espace(d, (x + 76, 86), "ARTEON", police("Bold", 30), FG, 6)


def pied(d, x, y, textes, domaine):
    """La pastille « Site · iPhone · iPad » et l'adresse du site."""
    font = police("Bold", 20)
    largeur = d.textlength(textes["where"], font=font) + 36
    d.rounded_rectangle([x, y, x + largeur, y + 42], 21, fill=BLUE)
    d.text((x + largeur / 2, y + 21), textes["where"], font=font, fill=(255, 255, 255), anchor="mm")
    d.text((x + largeur + 18, y + 21), domaine, font=ajuste(d, domaine, "Regular", 20, W - 48 - x - largeur - 18),
           fill=MUTED, anchor="lm")


def surtitre(d, x, y, texte, fill, largeur):
    texte = texte.upper()
    font = police("Bold", 17)
    while font.size > 11 and sum(d.textlength(c, font=font) for c in texte) + 3 * len(texte) > largeur:
        font = police("Bold", font.size - 1)
    espace(d, (x, y), texte, font, fill, 3)


def carte_oeuvre(site, langue, ex, w, domaine, sortie):
    textes = TEXTES[langue]
    img = Image.new("RGB", (W, H), BG)
    accent = couleur(ex.get("accent"))
    img = oeuvre_en_carte(img, site / w["image"], (40, 40, 580, 590))
    d = ImageDraw.Draw(img)
    x = 628
    entete(img, d, x, textes)
    d.line([(x, 132), (W - 48, 132)], fill=LINE, width=2)
    largeur = W - 48 - x - 26
    surtitre(d, x, 182, textes["work_kicker"].format(ex.get("short_name") or ex["title"]), encre(accent), W - 48 - x)
    haut = 204
    bas = titre(d, w["title"], x + 26, haut, largeur, tailles=(52, 48, 44, 40, 36, 32), maximum=3)
    # Le nom de l'artiste dans la langue de la carte (`artist_label`), sinon celui du catalogue.
    artiste = w.get("artist_label") or w.get("artist") or ex.get("artist") or ""
    sous = ", ".join(p for p in (artiste, w.get("year") or "") if p)
    y = bas + 44
    if sous:
        d.text((x + 26, y), sous, font=ajuste(d, sous, "Regular", 26, largeur), fill=FG, anchor="ls")
        y += 34
    for texte in (w.get("technique"), w.get("collection")):
        if texte and y < 500:
            d.text((x + 26, y), texte, font=ajuste(d, texte, "Regular", 21, largeur), fill=MUTED, anchor="ls")
            y += 30
    d.rectangle([x, haut, x + 6, y - 22], fill=accent)
    pied(d, x, 548, textes, domaine)
    sortie.parent.mkdir(parents=True, exist_ok=True)
    img.save(sortie, quality=80, optimize=True, progressive=True)


def carte_exposition(site, langue, ex, domaine, sortie):
    textes = TEXTES[langue]
    img = Image.new("RGB", (W, H), BG)
    accent = couleur(ex.get("accent"))
    if ex.get("cover"):
        img = oeuvre_en_carte(img, site / ex["cover"], (40, 40, 580, 590))
    d = ImageDraw.Draw(img)
    x = 628
    entete(img, d, x, textes)
    d.line([(x, 132), (W - 48, 132)], fill=LINE, width=2)
    largeur = W - 48 - x - 26
    surtitre(d, x, 182, ex.get("movement") or textes["kicker"], encre(accent), W - 48 - x)
    haut = 204
    bas = titre(d, ex["title"], x + 26, haut, largeur, maximum=4)
    y = bas + 40
    if ex.get("artist_dates"):
        d.text((x + 26, y), ex["artist_dates"], font=ajuste(d, ex["artist_dates"], "Regular", 24, largeur), fill=MUTED, anchor="ls")
        y += 30
    d.rectangle([x, haut, x + 6, y - 20], fill=accent)
    # Les chiffres, comme les cartes de l'accueil.
    salles = sum(1 for r in ex.get("rooms", []) if r.get("number"))
    chiffres = [(nombre(len(ex["works"]), langue), textes["works"], YELLOW)]
    if salles:
        chiffres.append((str(salles), textes["rooms"], GREEN))
    cx, cy = x, max(y + 6, 404)
    for valeur, libelle, c in chiffres:
        largeur_carte = 250
        d.rounded_rectangle([cx, cy, cx + largeur_carte, cy + 104], 12, fill=CARD)
        d.rectangle([cx, cy, cx + 5, cy + 104], fill=c)
        d.rectangle([cx + 5, cy, cx + 16, cy + 104], fill=CARD)
        d.text((cx + 22, cy + 52), valeur, font=police("Bold", 38), fill=FG, anchor="ls")
        d.text((cx + 22, cy + 84), libelle, font=police("Regular", 20), fill=FG, anchor="ls")
        cx += largeur_carte + 16
    pied(d, x, 548, textes, domaine)
    sortie.parent.mkdir(parents=True, exist_ok=True)
    img.save(sortie, quality=80, optimize=True, progressive=True)


def carte_accueil(site, langue, catalogue, domaine, sortie):
    textes = TEXTES[langue]
    img = Image.new("RGB", (W, H), BG)
    expos = {e["slug"]: e for e in catalogue["exhibitions"]}
    choix = [expos[s] for s in VITRINES if s in expos and expos[s].get("cover")]
    choix += [e for e in catalogue["exhibitions"] if e.get("cover") and e not in choix][: 4 - len(choix)]
    # Quatre vitrines en mosaïque, à gauche : des carrés réguliers, recadrés au centre.
    cote, ecart = 262, 18
    cases = [(48 + c * (cote + ecart), 44 + r * (cote + ecart)) for r in range(2) for c in range(2)]
    img = ombre(img, (48, 44, 48 + 2 * cote + ecart, 44 + 2 * cote + ecart))
    for ex, (cx, cy) in zip(choix, cases):
        try:
            art = Image.open(site / ex["cover"]).convert("RGB")
        except (OSError, ValueError):
            continue
        c = min(art.size)
        art = art.crop(((art.width - c) // 2, (art.height - c) // 2, (art.width + c) // 2, (art.height + c) // 2))
        art = art.resize((cote, cote), Image.LANCZOS)
        masque = Image.new("L", (cote, cote), 0)
        ImageDraw.Draw(masque).rounded_rectangle([0, 0, cote - 1, cote - 1], 14, fill=255)
        img.paste(art, (cx, cy), masque)
    d = ImageDraw.Draw(img)
    x = 628
    entete(img, d, x, textes)
    d.line([(x, 132), (W - 48, 132)], fill=LINE, width=2)
    surtitre(d, x, 182, textes["kicker"], BLUE, W - 48 - x)
    titre(d, textes["title"], x, 204, W - 48 - x, tailles=(46, 42, 38, 35, 32), maximum=2)
    salles = sum(1 for e in catalogue["exhibitions"] for r in e.get("rooms", []) if r.get("number"))
    chiffres = [(nombre(len(catalogue["exhibitions"]), langue), textes["exhibitions"], BLUE), (nombre(salles, langue), textes["rooms"], GREEN)]
    cx, cy = x, 404
    for valeur, libelle, c in chiffres:
        d.rounded_rectangle([cx, cy, cx + 250, cy + 104], 12, fill=CARD)
        d.rectangle([cx, cy, cx + 5, cy + 104], fill=c)
        d.rectangle([cx + 5, cy, cx + 16, cy + 104], fill=CARD)
        d.text((cx + 22, cy + 52), valeur, font=police("Bold", 38), fill=FG, anchor="ls")
        d.text((cx + 22, cy + 84), libelle, font=police("Regular", 20), fill=FG, anchor="ls")
        cx += 266
    pied(d, x, 548, textes, domaine)
    sortie.parent.mkdir(parents=True, exist_ok=True)
    img.save(sortie, quality=80, optimize=True, progressive=True)


def langue_entiere(args):
    """Toutes les cartes d'une langue (un processus par langue)."""
    site, langue, domaine = args
    site = Path(site)
    chemin = site / ("catalogue.json" if langue == "fr" else f"{langue}/catalogue.json")
    # Les textes sur une ligne : une date ou un cartel des expositions éphémères peut contenir
    # un saut de ligne, que Pillow ne sait pas mesurer.
    catalogue = une_ligne(json.loads(chemin.read_text(encoding="utf-8")))
    dossier = site / "partage" / langue
    n, ratees = 0, 0

    def carte(fonction, *args):
        """Une carte ; une carte ratée est signalée et sautée, les autres se font quand même."""
        nonlocal n, ratees
        try:
            fonction(*args)
            n += 1
        except Exception as erreur:  # noqa: BLE001
            ratees += 1
            print(f"partage : {langue} : {args[-1].name} sautée ({erreur})", file=sys.stderr)

    carte(carte_accueil, site, langue, catalogue, domaine, dossier / "arteon.jpg")
    for ex in catalogue["exhibitions"]:
        carte(carte_exposition, site, langue, ex, domaine, dossier / f"{ex['slug']}.jpg")
        for w in (ex["works"] if langue in CARTES_OEUVRES else []):
            carte(carte_oeuvre, site, langue, ex, w, domaine, dossier / ex["slug"] / f"{w['slug']}.jpg")
    return langue, n, ratees


def une_ligne(valeur):
    """Les textes d'un JSON sans sauts de ligne ni espaces répétées."""
    if isinstance(valeur, str):
        return " ".join(valeur.split())
    if isinstance(valeur, list):
        return [une_ligne(v) for v in valeur]
    if isinstance(valeur, dict):
        return {k: une_ligne(v) for k, v in valeur.items()}
    return valeur


def main():
    if len(sys.argv) < 2:
        sys.exit("usage : python3 outils/partage.py <site exporté> [adresse du site]")
    site = Path(sys.argv[1])
    adresse = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("SITE_URL", "https://arteon-1ed4594ee106.herokuapp.com")
    domaine = adresse.split("://", 1)[-1].rstrip("/")
    with ProcessPoolExecutor(max_workers=os.cpu_count() or 3) as pool:
        for langue, n, ratees in pool.map(langue_entiere, [(str(site), l, domaine) for l in TEXTES]):
            print(f"partage : {n} cartes en {langue}" + (f" ({ratees} sautées)" if ratees else ""))


if __name__ == "__main__":
    main()
