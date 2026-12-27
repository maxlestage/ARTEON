#!/usr/bin/env python3
"""Les œuvres des musées décrits dans outils/monde/wikidata.json, demandées à Wikidata une fois
par semaine (.github/workflows/listes.yml) et rangées en fichiers que l'application lit d'un
coup : des centaines d'appareils n'ont plus à refaire les mêmes requêtes, lourdes pour lui.

  python3 outils/listes_wikidata.py <dossier> [--minutes N] [musée…]

Écrit <dossier>/<musée>/<décalage>.json, PAR_PAGE œuvres par fichier :

  {"oeuvres": [[id, titre, artiste, naissance, mort, année, fin, type, technique, image], …]}

« image » est le nom du fichier de Wikimedia Commons, déjà encodé. Sans titre
en anglais, celui d'une autre langue sert (LANGUES), puis le nom de ce fichier. Le dossier garde la liste
d'avant d'un musée si Wikidata ne répond pas, ou s'il donne bien moins d'œuvres qu'alors ; un
résumé est écrit dans <dossier>/etat.json. Une liste de moins de RECENTE jours n'est pas refaite (sauf
si sa requête a changé, ou si le musée est nommé) : une moisson arrêtée reprend où elle en était. Fini
avant que tout soit à jour (N minutes passées, ou Wikidata qui refuse), le script rend 3. Domaine public seulement (la même règle que
l'application) : artiste mort en 1955 ou avant, œuvre d'avant 1931.

Bibliothèque standard de Python seulement.
"""

import hashlib
import json
import re
import shutil
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

DESCRIPTION = Path(__file__).resolve().parent / "monde" / "wikidata.json"
SERVICE = "https://query-main.wikidata.org/sparql?format=json&query="
AGENT = "ARTEON/3.0 (musee virtuel ; https://github.com/maxlestage/ARTEON)"
PAR_PAGE = 5000
RECENTE = 5
CHAMPS = ("id", "titre", "nom", "ne", "mort", "annee", "fin", "type", "technique", "image")
DERNIERE_ANNEE, DERNIERE_MORT = 1930, 1955
# Les langues d'un titre qui manque en anglais, dans l'ordre ; ensuite n'importe laquelle.
LANGUES = ("fr", "es", "it", "de", "pt", "nl")


# Le temps entre deux requêtes ; une fois que Wikidata a refusé, une par minute (sa limite en panne).
rythme = {"pause": 2}


class Occupe(Exception):
    """Wikidata refuse encore après toutes les attentes."""


def demander(requete):
    """Les lignes d'une réponse. L'attente que Wikidata demande (Retry-After) est respectée, et
    une pause aussi longue que la réponse suit chaque requête."""
    demande = urllib.request.Request(SERVICE + urllib.parse.quote(requete),
                                     headers={"User-Agent": AGENT, "Accept": "application/sparql-results+json"})
    for attente in (15, 60, 120, 300, None):
        debut = time.time()
        try:
            with urllib.request.urlopen(demande, timeout=90) as reponse:
                lignes = json.loads(reponse.read())["results"]["bindings"]
            time.sleep(max(rythme["pause"], min(time.time() - debut, 60)))
            return lignes
        except (OSError, ValueError, KeyError) as erreur:
            if getattr(erreur, "code", 0) == 429:
                rythme["pause"] = 62
            if attente is None:
                raise Occupe(str(erreur)) from erreur
            voulu = getattr(erreur, "headers", None) and erreur.headers.get("Retry-After") or ""
            attente = max(attente, min(int(voulu), 900) if voulu.isdigit() else 0)
            print(f"    {erreur} ; nouvel essai dans {attente} s", flush=True)
            time.sleep(attente)


def nombre(texte):
    try:
        return int(texte)
    except ValueError:
        return None


def libre(o):
    """Écarte ce qui n'est sûrement pas libre ; l'application refait le tri complet."""
    annees = [nombre(o[c]) for c in ("annee", "fin")]
    mort = nombre(o["mort"])
    return not any(a is not None and a > DERNIERE_ANNEE for a in annees) and (mort is None or mort <= DERNIERE_MORT)


def titres(ids):
    """Les titres d'œuvres qui n'en ont pas en anglais, dans la première des LANGUES qui en a un."""
    trouves = {}
    for debut in range(0, len(ids), 250):
        valeurs = " ".join("wd:" + i for i in ids[debut:debut + 250])
        for ligne in demander("PREFIX wd: <http://www.wikidata.org/entity/> PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#> "
                              f"SELECT ?o ?t WHERE {{ VALUES ?o {{ {valeurs} }} ?o rdfs:label ?t }}"):
            langue = ligne["t"].get("xml:lang", "")
            rang_langue = LANGUES.index(langue) if langue in LANGUES else len(LANGUES)
            candidat = (rang_langue, langue, ligne["t"]["value"].strip())
            cle = ligne["o"]["value"].rsplit("/", 1)[1]
            if candidat[2] and (cle not in trouves or candidat < trouves[cle]):
                trouves[cle] = candidat
    return {cle: t for cle, (_, _, t) in trouves.items()}


def nommer(lignes):
    """Donne un titre aux œuvres qui n'en ont pas."""
    sans = [o[0] for o in lignes if not o[1] and re.fullmatch(r"Q\d+", o[0])]
    autres = titres(sans) if sans else {}
    return [o if o[1] else [o[0], autres.get(o[0]) or titre_du_fichier(o[9], o[2]), *o[2:]] for o in lignes]


# Ce qui, dans le nom d'une photo, n'est pas le titre de l'œuvre.
LIEU = re.compile(r"mus[eé]|galler|galer|collec|cole[cç]|google art|wikimedia|wikipedia|project|\bmsk\b|\bmnba\b|wga\d|"
                  r"\bmba ?lyon|\bmet dp|anagoria|exposition|exhibition|anonie?m|an[oó]nim|unknown|sotheby|christie|commons|fondation|foundation", re.I)
CHINOIS = re.compile(r"[\u3400-\u9fff]")


def _mots(texte):
    sans = "".join(c for c in unicodedata.normalize("NFD", texte.lower()) if not unicodedata.combining(c))
    return set(re.findall(r"[^\W\d_]{3,}", sans))


def titre_du_fichier(image, artiste):
    """« Camille%20Corot%20-%20Paysage%2C%201860.jpg », « Jean-Baptiste Camille Corot » → « Paysage ».
    Vide si le nom de la photo ne dit rien de l'œuvre."""
    nom = re.sub(r"\.\w{3,4}$", "", urllib.parse.unquote(image).replace("_", " ")).strip()
    if CHINOIS.search(nom):
        # « 清 龚贤 山水八段图卷 » : la dynastie, le peintre, le titre.
        morceaux = [m for m in nom.split() if m not in "唐宋元明清"]
        return " ".join(morceaux[1:] if len(morceaux) > 1 and len(morceaux[0]) <= 4 else morceaux)
    famille = _mots(artiste)
    nom = re.sub(r"\s*\((?:BM|MET|cropped)\b[^)]*\)", "", nom)
    for morceau in re.split(r"\s+[-–—]+\s+|\s*_\s*", nom):
        # « Heliotroop, Paul De Vigne, 1872, Koninklijk Museum… » : ce qui précède le peintre ou le lieu.
        bouts = morceau.split(", ")
        fin = next((i for i, b in enumerate(bouts) if i and (LIEU.search(b) or _mots(b) and _mots(b) <= famille)), len(bouts))
        morceau = ", ".join(bouts[:fin])
        morceau = re.sub(r"[\s,]*\(?\b((c\.|ca\.?|circa|vers)\s*)?1\d{3}([-–/]\d{2,4})?\)?\s*$", "", morceau, flags=re.I).strip(" ,.-")
        # « Turner 005 » : une photo parmi d'autres du même peintre.
        if re.search(r"\s\d{3,}$", morceau):
            continue
        mots = _mots(morceau)
        if not mots or LIEU.search(morceau) or len(mots & famille) * 2 >= len(mots):
            continue
        if re.search(r"\d[^\W\d_]{2}|[^\W\d_]{2}\d|\b(img|dsc|dscn|scan|file|image|photo)\b", morceau, re.I):
            continue
        return morceau[:1].upper() + morceau[1:]
    return ""


def oeuvres(musee):
    """Toutes les œuvres libres d'un musée, sans doublon, dans l'ordre de leurs lots."""
    trouvees = {}
    for valeur in musee.get("valeurs") or [""]:
        for ligne in demander(musee["requete"].replace("{v}", valeur)):
            o = {c: ligne.get(c, {}).get("value", "").strip() for c in CHAMPS}
            if o["id"] and "Special:FilePath/" in o["image"] and libre(o):
                o["image"] = o["image"].split("Special:FilePath/")[1]
                trouvees.setdefault(o["id"], [o[c] for c in CHAMPS])
    # Toujours dans le même ordre : une liste qui n'a pas changé garde son empreinte.
    return sorted(trouvees.values(), key=rang)


def rang(o):
    return int(o[0][1:]) if o[0][1:].isdigit() else 0, o[0]


def contenu(dossier):
    """L'empreinte d'une liste : l'application ne retélécharge que celles où elle a changé."""
    somme = hashlib.sha256()
    for fichier in sorted(dossier.glob("*.json"), key=lambda f: int(f.stem)):
        somme.update(fichier.read_bytes())
    return somme.hexdigest()[:16]


def lire(dossier):
    fichiers = sorted(dossier.glob("*.json"), key=lambda f: int(f.stem))
    return sum(len(json.loads(f.read_text(encoding="utf-8"))["oeuvres"]) for f in fichiers)


def completer(dossier):
    """Donne leur titre aux œuvres d'une liste faite avant que `nommer` existe."""
    for fichier in dossier.glob("*.json"):
        lignes = json.loads(fichier.read_text(encoding="utf-8"))["oeuvres"]
        neuves = nommer(lignes)
        if neuves != lignes:
            fichier.write_text(page(neuves), encoding="utf-8")


def page(lignes):
    return ('{"oeuvres":[\n' + ",\n".join(json.dumps(o, ensure_ascii=False, separators=(",", ":")) for o in lignes)
            + "\n]}\n")


def ecrire(dossier, lignes):
    """Une page de plus, vide, si la dernière est pleine : l'application s'arrête à la première
    page incomplète."""
    neuf = dossier.with_name(dossier.name + ".neuf")
    shutil.rmtree(neuf, ignore_errors=True)
    neuf.mkdir(parents=True)
    for debut in range(0, len(lignes) + 1, PAR_PAGE):
        (neuf / f"{debut}.json").write_text(page(lignes[debut:debut + PAR_PAGE]), encoding="utf-8")
    shutil.rmtree(dossier, ignore_errors=True)
    neuf.rename(dossier)


def empreinte(musee):
    return hashlib.sha256(json.dumps([musee["requete"], musee.get("valeurs")]).encode()).hexdigest()[:12]


def main():
    args = sys.argv[1:]
    minutes = 0
    if "--minutes" in args:
        i = args.index("--minutes")
        minutes = int(args[i + 1])
        del args[i:i + 2]
    if not args:
        sys.exit(__doc__)
    sortie, voulus, debut = Path(args[0]), set(args[1:]), time.time()
    sortie.mkdir(parents=True, exist_ok=True)
    fichier = sortie / "etat.json"
    etat = json.loads(fichier.read_text(encoding="utf-8")) if fichier.exists() else {}
    for cle in etat:
        if not etat[cle].get("titres"):
            try:
                completer(sortie / cle)
                etat[cle]["titres"] = True
            except Occupe as erreur:
                print(f"{cle} : {erreur} ; ses titres seront pour la prochaine fois", flush=True)
                break
    for cle in etat:
        etat[cle]["contenu"] = contenu(sortie / cle)
    if etat:
        fichier.write_text(json.dumps(etat, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    limite = time.strftime("%Y-%m-%d", time.gmtime(debut - RECENTE * 86400))

    def a_jour(musee):
        e = etat.get(musee["cle"], {})
        return e.get("date", "") > limite and e.get("requete") == empreinte(musee)

    tous = json.loads(DESCRIPTION.read_text(encoding="utf-8"))["musees"]
    musees = [m for m in tous if (m["cle"] in voulus if voulus else not a_jour(m))]
    # Les listes les plus anciennes d'abord : une semaine difficile n'oublie pas toujours les mêmes ;
    # à égalité, celles qui demandent le moins de requêtes.
    musees.sort(key=lambda m: (etat.get(m["cle"], {}).get("date", ""), len(m.get("valeurs") or [1])))
    refus, reste = 0, len(musees)
    for musee in musees:
        if minutes and time.time() - debut > minutes * 60:
            break
        cle, avant = musee["cle"], lire(sortie / musee["cle"])
        try:
            lignes = oeuvres(musee)
            refus, titrees = 0, True
            try:
                lignes = nommer(lignes)
            except Occupe:
                # La liste sert déjà ; `completer` lui donnera ses titres au prochain passage.
                titrees = False
        except Occupe as erreur:
            print(f"{cle} : {erreur} ; la liste d'avant ({avant} œuvres) reste", flush=True)
            refus += 1
            if refus == 3:
                print("Wikidata ne répond plus : la suite sera pour la prochaine fois.", flush=True)
                break
            continue
        reste -= 1
        e = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(lignes), "requete": empreinte(musee), "titres": titrees}
        if not lignes or len(lignes) * 2 < avant:
            print(f"::warning::{cle} : {len(lignes)} œuvres contre {avant} avant ; la liste d'avant reste", flush=True)
            e["oeuvres"] = avant
        else:
            ecrire(sortie / cle, lignes)
            print(f"{cle} : {len(lignes)} œuvres (avant : {avant})", flush=True)
        etat[cle] = {**e, "contenu": contenu(sortie / cle)}
        fichier.write_text(json.dumps(etat, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"{sum(e['oeuvres'] for e in etat.values())} œuvres de {len(etat)} musées ; {reste} listes à refaire", flush=True)
    sys.exit(3 if reste else 0)


if __name__ == "__main__":
    main()
