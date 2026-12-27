#!/usr/bin/env python3
"""La description des collections que l'application iOS récupère elle-même chez les musées
(ios/ARTEON.swiftpm/Harvest.swift) : outils/monde/moisson.json, plus les règles de catégories
d'outils/categories.py (les mêmes que le site), en un seul fichier pour le musée embarqué.

  python3 outils/moisson.py ios/ARTEON.swiftpm/Musee/monde/moisson.json

Bibliothèque standard de Python seulement.
"""

import json
import sys
from pathlib import Path

from categories import CATEGORIES, REGLES

DOSSIER = Path(__file__).resolve().parent / "monde"


def description():
    d = json.loads((DOSSIER / "moisson.json").read_text(encoding="utf-8"))
    d.pop("_", None)
    d["categories"] = [[nom, motif] for nom, motif in CATEGORIES]
    d["affinage"] = [[nom, sorted(origines), *(motif and motif.pattern for motif in motifs)]
                     for nom, origines, *motifs in REGLES]
    return d


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sortie = Path(sys.argv[1])
    sortie.parent.mkdir(parents=True, exist_ok=True)
    sortie.write_text(json.dumps(description(), ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
