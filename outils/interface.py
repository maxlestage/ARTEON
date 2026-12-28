#!/usr/bin/env python3
"""Les textes de l'interface dans les langues ajoutées (allemand, italien, portugais…).

Le site (Rust), l'application iOS (Swift) et l'explorateur (JavaScript) écrivent leurs textes
dans les trois langues d'origine, côte à côte : `t("Accueil", "Home", "Inicio")`,
`tf!("{} œuvres", "{} works", "{} obras", n)`, `L("Favoris", "Favourites", "Favoritos")`,
`t(fr, en, es)` en JavaScript. Les autres langues ont une table par langue,
`traductions/<langue>.json` : le texte français → sa traduction. Un texte absent de la table
s'affiche en anglais.

Les textes variables gardent leurs marques, dans le même ordre : `{}` et `{:.1}` (Rust),
`%@` (Swift et JavaScript, à la place de `\\(…)` et `${…}`).

  python3 outils/interface.py extraire     traductions/textes.json : tous les textes, avec
                                           l'anglais et l'espagnol pour référence
  python3 outils/interface.py manque       ce qui reste à traduire, par langue
  python3 outils/interface.py generer      les tables pour l'application et l'explorateur
                                           (ios/ARTEON.swiftpm/Interface.swift,
                                           outils/monde/traductions.js) ; build.rs lit
                                           les tables lui-même pour le site

Bibliothèque standard de Python seulement.
"""

import json
import re
import sys
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
DOSSIER = RACINE / "traductions"
# Les langues ajoutées (les trois d'origine sont dans le code).
LANGUES = ["de", "it", "pt"]


# ─── Lire les littéraux ──────────────────────────────────────────────────────

def blancs(src, i):
    """Saute les blancs et les commentaires (// et /* */)."""
    while i < len(src):
        if src[i].isspace():
            i += 1
        elif src.startswith("//", i):
            i = src.find("\n", i)
            i = len(src) if i < 0 else i
        elif src.startswith("/*", i):
            i = src.find("*/", i) + 2
        else:
            break
    return i


def rust_litteral(src, i):
    """Un littéral de chaîne Rust à la position i : (valeur, fin) ou None."""
    m = re.compile(r'r(#*)"').match(src, i)
    if m:
        dieses = m.group(1)
        fin = src.index('"' + dieses, m.end())
        return src[m.end():fin], fin + 1 + len(dieses)
    if i >= len(src) or src[i] != '"':
        return None
    j, out = i + 1, []
    while src[j] != '"':
        c = src[j]
        if c == "\\":
            n = src[j + 1]
            if n == "\n":  # continuation : la fin de ligne et les blancs qui suivent disparaissent
                j += 2
                while src[j] in " \t\n\r":
                    j += 1
                continue
            if n == "u":
                fin = src.index("}", j)
                out.append(chr(int(src[j + 3:fin], 16)))
                j = fin + 1
                continue
            out.append({"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\\": "\\", '"': '"', "'": "'"}[n])
            j += 2
            continue
        out.append(c)
        j += 1
    return "".join(out), j + 1


def swift_litteral(src, i):
    """Un littéral Swift "…" (une ligne) : (valeur avec %@ pour chaque \\(…), fin) ou None."""
    if i >= len(src) or src[i] != '"' or src.startswith('"""', i):
        return None
    j, out = i + 1, []
    while src[j] != '"':
        c = src[j]
        if c == "\\":
            n = src[j + 1]
            if n == "(":  # une interpolation : jusqu'à la parenthèse fermante
                profondeur, j = 1, j + 2
                while profondeur:
                    if src[j] == "(":
                        profondeur += 1
                    elif src[j] == ")":
                        profondeur -= 1
                    elif src[j] == '"':  # une chaîne dans l'interpolation
                        j = src.index('"', j + 1)
                    j += 1
                out.append("%@")
                continue
            out.append({"n": "\n", "t": "\t", "\\": "\\", '"': '"', "'": "'"}.get(n, n))
            j += 2
            continue
        out.append(c)
        j += 1
    return "".join(out), j + 1


def js_litteral(src, i):
    """Un littéral JavaScript "…", '…' ou `…` (avec %@ pour chaque ${…})."""
    if i >= len(src) or src[i] not in "\"'`":
        return None
    q, j, out = src[i], i + 1, []
    while src[j] != q:
        c = src[j]
        if c == "\\":
            n = src[j + 1]
            out.append({"n": "\n", "t": "\t"}.get(n, n))
            j += 2
            continue
        if q == "`" and src.startswith("${", j):
            profondeur, j = 1, j + 2
            while profondeur:
                profondeur += {"{": 1, "}": -1}.get(src[j], 0)
                j += 1
            out.append("%@")
            continue
        out.append(c)
        j += 1
    return "".join(out), j + 1


def appels(src, motif, litteral):
    """Les appels `motif(fr, en, es…)` dont les trois premiers arguments sont des littéraux."""
    for m in re.finditer(motif, src):
        i, valeurs = m.end(), []
        for k in range(3):
            i = blancs(src, i)
            lu = litteral(src, i)
            if not lu:
                break
            valeurs.append(lu[0])
            i = blancs(src, lu[1])
            if k < 2:
                if i >= len(src) or src[i] != ",":
                    break
                i += 1
        if len(valeurs) == 3:
            yield tuple(valeurs)


def extraire():
    textes = {}

    def ajoute(fr, en, es, ou):
        if not fr.strip() or fr == en == es:
            return
        e = textes.setdefault(fr, {"en": en, "es": es, "ou": []})
        if ou not in e["ou"]:
            e["ou"].append(ou)

    for f in sorted((RACINE / "src").glob("*.rs")):
        # Sans les tests (en fin de fichier) : leurs textes n'apparaissent nulle part.
        src = f.read_text(encoding="utf-8").split("#[cfg(test)]")[0]
        for fr, en, es in appels(src, r"(?<![\w.])t\(", rust_litteral):
            ajoute(fr, en, es, "site")
        for fr, en, es in appels(src, r"tf!\(", rust_litteral):
            ajoute(fr, en, es, "site")
    for f in sorted((RACINE / "ios" / "ARTEON.swiftpm").glob("*.swift")):
        src = f.read_text(encoding="utf-8")
        for fr, en, es in appels(src, r"(?<![\w.])L\(|(?<!func )\bpick\(", swift_litteral):
            ajoute(fr, en, es, "app")
    for f in sorted((RACINE / "outils" / "monde").glob("*.js")):
        if f.name == "traductions.js":
            continue
        src = f.read_text(encoding="utf-8")
        for fr, en, es in appels(src, r"(?<![\w.])t\(", js_litteral):
            ajoute(fr, en, es, "explorateur")
    # Les pluriels de l'application : Lcount(n, ("œuvre", "œuvres"), ("work", "works"), …).
    for f in sorted((RACINE / "ios" / "ARTEON.swiftpm").glob("*.swift")):
        src = f.read_text(encoding="utf-8")
        for m in re.finditer(r'\(\s*"([^"]+)",\s*"([^"]+)"\s*\),\s*\(\s*"([^"]+)",\s*"([^"]+)"\s*\),\s*\(\s*"([^"]+)",\s*"([^"]+)"\s*\)', src):
            fr1, fr2, en1, en2, es1, es2 = m.groups()
            ajoute(fr1, en1, es1, "app (singulier)")
            ajoute(fr2, en2, es2, "app (pluriel)")
    # Les catégories des collections du monde : "Dessin": ("Drawing", "Dibujo").
    noms = (RACINE / "ios" / "ARTEON.swiftpm" / "Language.swift").read_text(encoding="utf-8").split("enum CollectionCategory")[1].split("\n    ]")[0]
    for fr, en, es in re.findall(r'"([^"]+)": \("([^"]+)", "([^"]+)"\)', noms):
        textes.setdefault(fr, {"en": en, "es": es, "ou": ["catégorie"]})
    DOSSIER.mkdir(exist_ok=True)
    (DOSSIER / "textes.json").write_text(
        json.dumps(dict(sorted(textes.items())), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"{len(textes)} textes → traductions/textes.json")
    return textes


def table(langue):
    chemin = DOSSIER / f"{langue}.json"
    return json.loads(chemin.read_text(encoding="utf-8")) if chemin.exists() else {}


def marques(texte):
    return re.findall(r"\{[^{}]*\}|%@", texte.replace("{{", "").replace("}}", ""))


def manque():
    textes = json.loads((DOSSIER / "textes.json").read_text(encoding="utf-8"))
    for langue in LANGUES:
        t = table(langue)
        absents = [fr for fr in textes if fr not in t]
        fautes = [fr for fr in textes if fr in t and marques(fr) != marques(t[fr])]
        print(f"{langue} : {len(textes) - len(absents)}/{len(textes)} traduits, {len(fautes)} marques différentes")
        for fr in fautes[:10]:
            print(f"   marques : {fr!r} → {t[fr]!r}")


def generer():
    tables = {l: table(l) for l in LANGUES}
    # L'application : une chaîne JSON par langue, lue à la première demande (un grand
    # dictionnaire littéral ralentirait la compilation).
    swift = [
        "// Écrit par outils/interface.py (generer) d'après traductions/<langue>.json : ne pas modifier.",
        "// Les textes de l'interface dans les langues ajoutées : le français → la traduction.",
        "",
        "enum InterfaceTables {",
        "    static let json: [String: String] = [",
    ]
    for l, t in tables.items():
        texte = json.dumps(t, ensure_ascii=False, sort_keys=True)
        swift.append(f'        "{l}": #"""\n{texte}\n"""#,')
    swift += ["    ]", "}", ""]
    (RACINE / "ios" / "ARTEON.swiftpm" / "Interface.swift").write_text("\n".join(swift), encoding="utf-8")
    js = ("// Écrit par outils/interface.py (generer) d'après traductions/<langue>.json : ne pas modifier.\n"
          "// Les textes de l'interface dans les langues ajoutées : le français → la traduction.\n"
          f"export default {json.dumps(tables, ensure_ascii=False, sort_keys=True)};\n")
    (RACINE / "outils" / "monde" / "traductions.js").write_text(js, encoding="utf-8")
    print("ios/ARTEON.swiftpm/Interface.swift et outils/monde/traductions.js écrits :",
          ", ".join(f"{l} {len(t)}" for l, t in tables.items()))


if __name__ == "__main__":
    commande = sys.argv[1] if len(sys.argv) > 1 else "manque"
    {"extraire": extraire, "manque": manque, "generer": generer}[commande]()
