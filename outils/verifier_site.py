#!/usr/bin/env python3
"""Vérifie le site exporté avant de le publier : pages, images et galerie 3D de chaque exposition.

  python3 outils/verifier_site.py <site> [préfixe]

`préfixe` : le chemin du site (« /ARTEON », ou rien à la racine d'un domaine). Bibliothèque standard.
"""

import json
import re
import sys
from pathlib import Path

LANGUES = ("", "en/", "es/", "de/", "it/", "pt/")
# GitHub Pages refuse un site de plus d'un gigaoctet.
MAX = 1_000_000_000


def main():
    site, prefixe = Path(sys.argv[1]), (sys.argv[2] if len(sys.argv) > 2 else "").rstrip("/")
    manque = []

    def fichier(chemin):
        if not (site / chemin).is_file() or not (site / chemin).stat().st_size and chemin != ".nojekyll":
            manque.append(chemin)

    for f in ("index.html", "404.html", ".nojekyll", "style.css", "manifest.webmanifest", "sw.js", "pkg/arteon.js", "pkg/arteon_bg.wasm",
              "direct/page.js", *(f"direct/{f}.json" for f in ("moisson", "sections", "alias", "version")), *(f"{l}collections/index.html" for l in LANGUES),
              "visite/index.html", "visite/arteon_web.js", "visite/arteon_web_bg.wasm"):
        fichier(f)
    if manque:
        sys.exit("✖ manquant : " + ", ".join(manque))
    catalogue = json.loads((site / "catalogue.json").read_text(encoding="utf-8"))
    oeuvres = 0
    for exposition in catalogue["exhibitions"]:
        slug = exposition["slug"]
        for langue in LANGUES:
            for page in ("", "galerie/", "editeur/", "oeuvres/"):
                fichier(f"{langue}{slug}/{page}index.html")
            fichier(f"visite/textes/{langue.rstrip('/') or 'fr'}/{slug}.json")
        fichier(f"visite/moteur/{slug}.json")
        for oeuvre in exposition["works"]:
            oeuvres += 1
            fichier(oeuvre["image"])
            fichier(f"{slug}/oeuvres/{oeuvre['slug']}/index.html")
        musee = json.loads((site / f"visite/moteur/{slug}.json").read_text(encoding="utf-8"))
        for o in musee["oeuvres"]:
            fichier(o["image"])
        for s in musee["sculptures"]:
            fichier(f"visite/{s['maillage']}")
    # Une adresse sans le préfixe mènerait hors du site.
    for page in ("index.html", "van-gogh/galerie/index.html", "en/van-gogh/index.html"):
        texte = (site / page).read_text(encoding="utf-8")
        for adresse in re.findall(r'(?:href|src|data-page)="(/[^"/][^"]*)"', texte):
            if not adresse.startswith(prefixe + "/"):
                manque.append(f"{page} → {adresse} (sans {prefixe})")
    if manque:
        sys.exit(f"✖ {len(manque)} manquent :\n  " + "\n  ".join(manque[:30]))
    taille = sum(f.stat().st_size for f in site.rglob("*") if f.is_file())
    if taille > MAX:
        sys.exit(f"✖ {taille / 1e6:.0f} Mo : GitHub Pages n'en accepte que {MAX / 1e6:.0f}")
    monde = "avec" if (site / "monde/index.html").is_file() else "SANS"
    print(f"✓ {len(catalogue['exhibitions'])} expositions, {oeuvres} œuvres, {monde} les collections du monde, {taille / 1e6:.0f} Mo")


if __name__ == "__main__":
    main()
