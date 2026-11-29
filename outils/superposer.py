#!/usr/bin/env python3
"""Écrit les traductions partielles d'une langue ajoutée (allemand, italien, portugais…) :
expositions/traductions/<langue>/<nom>.toml, d'après un dossier de fichiers JSON
(<nom>.json : {"exposition": {…}, "musee": {…}, "salles": [{nom, theme}], "oeuvres":
[{titre}], "sculptures": [{titre}]}).

build.rs lit ces fichiers par-dessus la traduction anglaise : ce qu'ils ne donnent pas
(les notices longues, pour l'instant) reste en anglais. Les listes suivent l'ordre du
fichier de l'exposition, élément par élément.

  python3 outils/superposer.py <langue> <dossier des JSON>
"""

import json
import sys
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent


def chaine(s):
    return json.dumps(s, ensure_ascii=False)  # une chaîne JSON est une chaîne TOML valide


def table(lignes, d):
    for k, v in d.items():
        if isinstance(v, str) and v.strip():
            lignes.append(f"{k} = {chaine(v)}")


def ecrire(langue, source):
    dossier = RACINE / "expositions" / "traductions" / langue
    dossier.mkdir(parents=True, exist_ok=True)
    n = 0
    for f in sorted(Path(source).glob("*.json")):
        d = json.loads(f.read_text(encoding="utf-8"))
        lignes = [f"# {d['slug']} : les textes déjà traduits (le reste vient de la traduction anglaise ; voir outils/superposer.py).", ""]
        for section in ("exposition", "musee"):
            if d.get(section):
                lignes.append(f"[{section}]")
                table(lignes, d[section])
                lignes.append("")
        for liste in ("salles", "oeuvres", "sculptures"):
            for element in d.get(liste, []):
                lignes.append(f"[[{liste}]]")
                table(lignes, element)
                lignes.append("")
        (dossier / f"{d['slug']}.toml").write_text("\n".join(lignes).rstrip() + "\n", encoding="utf-8")
        n += 1
    print(f"{langue} : {n} expositions écrites dans {dossier.relative_to(RACINE)}")


if __name__ == "__main__":
    ecrire(sys.argv[1], sys.argv[2])
