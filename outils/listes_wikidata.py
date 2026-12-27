#!/usr/bin/env python3
"""Les œuvres des musées décrits dans outils/monde/wikidata.json, demandées à Wikidata une fois
par semaine (.github/workflows/listes.yml) et rangées en fichiers que l'application lit d'un
coup : des centaines d'appareils n'ont plus à refaire les mêmes requêtes, lourdes pour lui.

  python3 outils/listes_wikidata.py <dossier> [--minutes N] [musée…]

Écrit <dossier>/<musée>/<décalage>.json, PAR_PAGE œuvres par fichier :

  {"oeuvres": [[id, titre, artiste, naissance, mort, année, fin, type, technique, image], …]}

« image » est le nom du fichier de Wikimedia Commons, déjà encodé. Le dossier garde la liste
d'avant d'un musée si Wikidata ne répond pas, ou s'il donne bien moins d'œuvres qu'alors ; un
résumé est écrit dans <dossier>/etat.json. Une liste de moins de RECENTE jours n'est pas refaite (sauf
si sa requête a changé, ou si le musée est nommé) : une moisson arrêtée reprend où elle en était. Fini
avant que tout soit à jour (N minutes passées, ou Wikidata qui refuse), le script rend 3. Domaine public seulement (la même règle que
l'application) : artiste mort en 1955 ou avant, œuvre d'avant 1931.

Bibliothèque standard de Python seulement.
"""

import hashlib
import json
import shutil
import sys
import time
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


def oeuvres(musee):
    """Toutes les œuvres libres d'un musée, sans doublon, dans l'ordre de leurs lots."""
    trouvees = {}
    for valeur in musee.get("valeurs") or [""]:
        for ligne in demander(musee["requete"].replace("{v}", valeur)):
            o = {c: ligne.get(c, {}).get("value", "").strip() for c in CHAMPS}
            if o["id"] and "Special:FilePath/" in o["image"] and libre(o):
                o["image"] = o["image"].split("Special:FilePath/")[1]
                trouvees.setdefault(o["id"], [o[c] for c in CHAMPS])
    return list(trouvees.values())


def lire(dossier):
    fichiers = sorted(dossier.glob("*.json"), key=lambda f: int(f.stem))
    return sum(len(json.loads(f.read_text(encoding="utf-8"))["oeuvres"]) for f in fichiers)


def ecrire(dossier, lignes):
    """Une page de plus, vide, si la dernière est pleine : l'application s'arrête à la première
    page incomplète."""
    neuf = dossier.with_name(dossier.name + ".neuf")
    shutil.rmtree(neuf, ignore_errors=True)
    neuf.mkdir(parents=True)
    for debut in range(0, len(lignes) + 1, PAR_PAGE):
        (neuf / f"{debut}.json").write_text(
            '{"oeuvres":[\n' + ",\n".join(json.dumps(o, ensure_ascii=False, separators=(",", ":"))
                                         for o in lignes[debut:debut + PAR_PAGE]) + "\n]}\n",
            encoding="utf-8")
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
            refus = 0
        except Occupe as erreur:
            print(f"{cle} : {erreur} ; la liste d'avant ({avant} œuvres) reste", flush=True)
            refus += 1
            if refus == 3:
                print("Wikidata ne répond plus : la suite sera pour la prochaine fois.", flush=True)
                break
            continue
        reste -= 1
        e = {"date": time.strftime("%Y-%m-%d", time.gmtime()), "oeuvres": len(lignes), "requete": empreinte(musee)}
        if not lignes or len(lignes) * 2 < avant:
            print(f"::warning::{cle} : {len(lignes)} œuvres contre {avant} avant ; la liste d'avant reste", flush=True)
            e["oeuvres"] = avant
        else:
            ecrire(sortie / cle, lignes)
            print(f"{cle} : {len(lignes)} œuvres (avant : {avant})", flush=True)
        etat[cle] = e
        fichier.write_text(json.dumps(etat, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"{sum(e['oeuvres'] for e in etat.values())} œuvres de {len(etat)} musées ; {reste} listes à refaire", flush=True)
    sys.exit(3 if reste else 0)


if __name__ == "__main__":
    main()
