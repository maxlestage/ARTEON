#!/usr/bin/env python3
"""Ce que lisent les pages en direct du site (public/direct/), refait à chaque publication :

  moisson.json    les musées, leurs listes et les règles de catégories (outils/moisson.py)
  sections.json   les thèmes et les techniques : leurs noms dans les six langues, et leurs mots
  alias.json      les autres noms des artistes (outils/monde/alias.json)
  vitrine-fr.json (et chaque langue)  les tableaux des expositions, dont l'accueil tire ceux qu'il montre
  version.json    la version du site : une page ouverte la compare à la sienne (version.js)

  python3 outils/direct.py <dossier>        SITE_VERSION : la version (sinon « locale »)

Bibliothèque standard de Python.
"""

import json
import os
import re
import sys
import tomllib
from collections import Counter, defaultdict
from pathlib import Path

import moisson
from sections import RACINE, mots, plie

MONDE = RACINE / "outils" / "monde"
LANGUES = ("fr", "en", "es", "de", "it", "pt")


def cle_theme(nom):
    """« femme » et « femmes » sont un seul thème : comme `themeKey` (ios/ARTEON.swiftpm/Library.swift)."""
    nom = plie(nom)
    if len(nom) <= 3 or nom.endswith("ss") or nom in ("lumieres", "paris"):
        return nom
    for plusieurs, un in (("women", "woman"), ("horsemen", "horseman"), ("eaux", "eau"), ("aux", "al"), ("ales", "al")):
        if nom.endswith(plusieurs):
            return nom[: -len(plusieurs)] + un
    return nom.removesuffix("s")


def oeuvres(langue, fichier):
    chemin = fichier if langue == "fr" else RACINE / "expositions" / "traductions" / langue / fichier.name
    if not chemin.is_file():
        return []
    d = tomllib.loads(chemin.read_text(encoding="utf-8"))
    return d.get("oeuvres", []) + d.get("sculptures", [])


def themes(lexique):
    connus = defaultdict(set)
    for t in lexique["themes"]:
        for nom in t["n"]:
            connus[cle_theme(nom)] |= set(t["m"])
    noms = defaultdict(lambda: defaultdict(Counter))
    for fichier in sorted((RACINE / "expositions").glob("*.toml")):
        if fichier.stem.startswith("ephemere-"):
            continue
        toutes = {l: oeuvres(l, fichier) for l in LANGUES}
        for i, o in enumerate(toutes["fr"]):
            for j, theme in enumerate(o.get("themes", [])):
                cle = cle_theme(theme)
                for l in LANGUES:
                    autres = toutes[l][i].get("themes", []) if i < len(toutes[l]) else []
                    if j < len(autres):
                        noms[cle][l][autres[j]] += 1
    resultat = []
    for cle, par_langue in sorted(noms.items()):
        fr = par_langue["fr"].most_common(1)[0][0]
        cherches = connus.get(cle_theme(" ".join(mots(fr))), set())
        if cherches:
            resultat.append({"cle": re.sub(r"[^a-z0-9]+", "-", cle).strip("-"), "m": sorted(cherches),
                             **{l: par_langue[l].most_common(1)[0][0] if par_langue[l] else fr for l in LANGUES}})
    return resultat


def vitrine(langue):
    """[exposition, image, titre, artiste, année, largeur / hauteur] pour chaque tableau."""
    fichier_noms = RACINE / "expositions" / "traductions" / langue / "noms.toml"
    noms = tomllib.loads(fichier_noms.read_text(encoding="utf-8")).get("noms", {}) if fichier_noms.is_file() else {}
    liste = []
    for fichier in sorted((RACINE / "expositions").glob("*.toml")):
        d = tomllib.loads(fichier.read_text(encoding="utf-8"))
        ailleurs = oeuvres(langue, fichier)
        for i, o in enumerate(d.get("oeuvres", [])):
            if (RACINE / "public" / "tableaux" / fichier.stem / o["image"]).is_file():
                artiste = o.get("artiste") or d["exposition"].get("artiste", "")
                titre = ailleurs[i].get("titre", o["titre"]) if i < len(ailleurs) else o["titre"]
                liste.append([fichier.stem, o["image"], titre, noms.get(artiste, artiste), o.get("annee", ""),
                              round(o["largeur"] / o["hauteur"], 2) if o.get("hauteur") else None])
    return liste


def main():
    dossier = Path(sys.argv[1])
    dossier.mkdir(parents=True, exist_ok=True)

    def ecrire(nom, contenu):
        (dossier / nom).write_text(json.dumps(contenu, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    lexique = json.loads((MONDE / "sections.json").read_text(encoding="utf-8"))
    liste = themes(lexique)
    ecrire("moisson.json", moisson.description())
    ecrire("sections.json", {"themes": liste, "techniques": lexique["techniques"]})
    ecrire("alias.json", json.loads((MONDE / "alias.json").read_text(encoding="utf-8")))
    for langue in LANGUES:
        ecrire(f"vitrine-{langue}.json", vitrine(langue))
    ecrire("version.json", {"v": os.environ.get("SITE_VERSION") or "locale"})
    print(f"✓ {dossier} : {len(liste)} thèmes, {len(lexique['techniques'])} techniques")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main()
