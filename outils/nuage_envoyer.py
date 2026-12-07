#!/usr/bin/env python3
"""Envoie un dossier dans les fichiers de l'application ARTEON sur Nuage DB.

L'application iOS n'embarque plus le musée : elle lit sur Nuage le catalogue, les images,
les galeries 3D (pages, WebAssembly, données) et les collections du monde, puis garde sur
l'appareil ce qu'elle a vu. Ce script y envoie le musée préparé par ios/preparer-musee.sh et
les collections écrites par outils/collections_monde.py :

  NUAGE_TOKEN=<jeton lecture-écriture> python3 outils/nuage_envoyer.py ios/ARTEON.swiftpm/Musee

Chaque fichier garde son chemin (`tableaux/van-gogh/iris.jpg`, `van-gogh/galerie/index.html`,
`collections/vignettes-met.bin`). Un fichier déjà sur Nuage, de même taille et de même
empreinte MD5 (l'etag du bucket), n'est pas renvoyé : seules les nouveautés partent.
Les octets vont directement au bucket, par un lien signé (voir le README de Nuage).

Dans GitHub Actions, sans aucun secret : sans NUAGE_TOKEN, le script passe par le relais du
serveur ARTEON sur Heroku (ARTEON_RELAIS, src/relais.rs), qui vérifie le jeton d'identité
que GitHub signe pour la construction (OIDC, `permissions: id-token: write`) et demande
lui-même à Nuage, avec le jeton de l'application Heroku.

Bibliothèque standard de Python.
"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

SERVEUR = os.environ.get("NUAGE_URL", "https://nuage-f48a8945f31c.herokuapp.com").rstrip("/")
IGNORES = {"LISEZMOI.md", ".DS_Store"}


def requete(methode, url, jeton=None, corps=None, entetes=None, essais=5):
    for essai in range(essais):
        try:
            r = urllib.request.Request(url, data=corps, method=methode, headers=dict(entetes or {}))
            if jeton:
                r.add_header("Authorization", f"Bearer {jeton}")
            with urllib.request.urlopen(r, timeout=300) as reponse:
                return reponse.read()
        except urllib.error.HTTPError as erreur:
            if erreur.code in (400, 401, 403, 404) or essai + 1 == essais:
                raise
        except Exception:
            if essai + 1 == essais:
                raise
        time.sleep(2 * 2 ** essai)
    return b""


RELAIS = os.environ.get("ARTEON_RELAIS", "https://arteon-1ed4594ee106.herokuapp.com/nuage").rstrip("/")
_oidc = {"jeton": None, "quand": 0.0}


def oidc():
    """Le jeton d'identité de la construction GitHub Actions (audience arteon), renouvelé
    toutes les quatre minutes (il ne vaut que quelques minutes)."""
    if _oidc["jeton"] and time.time() - _oidc["quand"] < 240:
        return _oidc["jeton"]
    url = os.environ.get("ACTIONS_ID_TOKEN_REQUEST_URL")
    demande = os.environ.get("ACTIONS_ID_TOKEN_REQUEST_TOKEN")
    if not url or not demande:
        sys.exit("ni NUAGE_TOKEN, ni jeton d'identité de GitHub Actions (permissions: id-token: write)")
    r = urllib.request.Request(url + ("&" if "?" in url else "?") + "audience=arteon",
                               headers={"Authorization": f"bearer {demande}"})
    with urllib.request.urlopen(r, timeout=60) as reponse:
        _oidc["jeton"] = json.loads(reponse.read())["value"]
    _oidc["quand"] = time.time()
    return _oidc["jeton"]


def prefixes(noms, plafond=5000):
    """Les préfixes à lister pour ces fichiers. Sur Nuage, un préfixe compte aussi tout ce qui
    est dessous (« site/monde/ » contient les 65 000 vignettes de « site/monde/v/ ») : le
    préfixe s'allonge, caractère par caractère sur le chemin entier, jusqu'à ne couvrir que
    `plafond` fichiers au plus ; une liste entière de Nuage, des centaines de milliers de
    fichiers, ne tient pas dans les trente secondes d'une réponse de Heroku."""
    resultat = []

    def decouper(prefixe, groupe):
        if len(groupe) <= plafond:
            # Le début commun du groupe (un fichier seul : son nom entier), jamais plus large.
            commun = os.path.commonprefix(groupe)
            resultat.append(commun if len(commun) > len(prefixe) else prefixe)
            return
        suites = {}
        for nom in groupe:
            # Un nom égal au préfixe est couvert par le préfixe suivant, plus court (le sien).
            suites.setdefault(nom[:len(prefixe) + 1], []).append(nom)
        if len(suites) == 1 and next(iter(suites)) == prefixe:
            resultat.append(prefixe)
            return
        for suite, sous_groupe in sorted(suites.items()):
            decouper(suite, sous_groupe)

    decouper("", sorted(set(noms)))
    return resultat


def distants(jeton, noms=None):
    """Les fichiers déjà sur Nuage (sous les préfixes de `noms`) : nom → (taille, etag)."""
    vus = {}
    for prefixe in (prefixes(noms) if noms else [""]):
        filtre = f"?prefix={urllib.parse.quote(prefixe)}" if prefixe else ""
        if jeton:
            liste = json.loads(requete("GET", f"{SERVEUR}/v1/files{filtre}", jeton))
        else:
            liste = json.loads(requete("POST", f"{RELAIS}/liste{filtre}", oidc(), corps=b""))
        vus.update({f["name"]: (f["size"], (f.get("etag") or "").strip('"')) for f in liste["files"]})
    return vus


def liens(jeton, noms):
    """Les liens signés pour envoyer ces fichiers : directement à Nuage avec le jeton, sinon
    par le relais, cinquante à la fois."""
    if jeton:
        return {nom: json.loads(requete("POST", f"{SERVEUR}/v1/files/{urllib.parse.quote(nom)}", jeton)) for nom in noms}
    corps = json.dumps({"noms": list(noms)}).encode()
    return json.loads(requete("POST", f"{RELAIS}/liens", oidc(), corps=corps,
                              entetes={"Content-Type": "application/json"}))["liens"]


def md5(fichier):
    h = hashlib.md5()
    with open(fichier, "rb") as f:
        for bloc in iter(lambda: f.read(1 << 20), b""):
            h.update(bloc)
    return h.hexdigest()


def envoyer(lien, fichier):
    with open(fichier, "rb") as f:
        donnees = f.read()
    requete(lien.get("method", "PUT"), lien["url"], corps=donnees,
            entetes={"Content-Length": str(len(donnees))})
    return len(donnees)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("dossier", help="le dossier à envoyer (ios/ARTEON.swiftpm/Musee)")
    parser.add_argument("--fils", type=int, default=8)
    parser.add_argument("--essai", action="store_true", help="dire ce qui partirait, sans rien envoyer")
    args = parser.parse_args()

    # Sans jeton : le relais du serveur ARTEON (GitHub Actions).
    jeton = os.environ.get("NUAGE_TOKEN", "").strip() or None
    racine = Path(args.dossier)
    locaux = {}
    for fichier in sorted(racine.rglob("*")):
        if fichier.is_file() and fichier.name not in IGNORES:
            nom = fichier.relative_to(racine).as_posix()
            locaux[nom] = fichier
    # Sans fichier (l'essai du relais) : le seul dossier site/monde/donnees/, petit.
    deja = distants(jeton, list(locaux) or ["site/monde/donnees/version.json"])

    a_envoyer = []
    for nom, fichier in locaux.items():
        taille = fichier.stat().st_size
        if nom in deja and deja[nom][0] == taille and (not deja[nom][1] or deja[nom][1] == md5(fichier)):
            continue
        a_envoyer.append((nom, fichier, taille))
    # Nuage n'accepte que des lettres, des chiffres, « . », « _ » et « - » : un nom autre ferait
    # échouer tout son paquet.
    refuses = [nom for nom, _, _ in a_envoyer if not re.fullmatch(r"[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*", nom) or len(nom.encode()) > 512]
    if refuses:
        print(f"⚠ {len(refuses)} noms que Nuage refuserait, laissés de côté :", *refuses[:10], sep="\n  ")
        a_envoyer = [x for x in a_envoyer if x[0] not in set(refuses)]
    total = sum(t for _, _, t in a_envoyer)
    print(f"{len(locaux)} fichiers, {len(a_envoyer)} à envoyer ({total / 1e6:.0f} Mo), "
          f"{len(locaux) - len(a_envoyer)} déjà sur Nuage")
    if args.essai or not a_envoyer:
        return

    debut, envoyes, echecs, fait = time.time(), 0, [], 0

    def lot(pool, paquet, taille):
        """Un paquet : les liens (une demande), puis les octets. Si le relais ne répond pas, le
        paquet est redemandé en plus petits morceaux ; ce qui échoue encore est rendu."""
        nonlocal envoyes
        try:
            signes = liens(jeton, [nom for nom, _, _ in paquet])
        except Exception as erreur:
            if len(paquet) > taille:
                return [r for k in range(0, len(paquet), taille) for r in lot(pool, paquet[k:k + taille], taille)]
            return [(nom, fichier, t, f"lien : {erreur}") for nom, fichier, t in paquet]
        rates = []
        futurs = {pool.submit(envoyer, signes[nom], fichier): (nom, fichier, t) for nom, fichier, t in paquet if nom in signes}
        for futur in concurrent.futures.as_completed(futurs):
            try:
                envoyes += futur.result()
            except Exception as erreur:
                rates.append((*futurs[futur], str(erreur)))
        return rates

    reprise = []
    with concurrent.futures.ThreadPoolExecutor(args.fils) as pool:
        for k in range(0, len(a_envoyer), 50):
            paquet = a_envoyer[k:k + 50]
            reprise += lot(pool, paquet, 10)
            fait += len(paquet)
            if fait % 1000 < 50 or fait == len(a_envoyer):
                print(f"  {fait}/{len(a_envoyer)} fichiers, {envoyes / 1e6:.0f} Mo", flush=True)
        # Une seconde passe pour ce qui a échoué (Heroku qui redémarre, Nuage qui s'endort…).
        for attente in (60, 180):
            if not reprise:
                break
            print(f"  {len(reprise)} fichiers à reprendre dans {attente} s", flush=True)
            time.sleep(attente)
            a_reprendre, reprise = [(n, f, t) for n, f, t, _ in reprise], []
            for k in range(0, len(a_reprendre), 10):
                reprise += lot(pool, a_reprendre[k:k + 10], 10)
    echecs = [f"{nom} ({erreur})" for nom, _, _, erreur in reprise]
    print(f"✓ {len(a_envoyer) - len(echecs)} fichiers envoyés sur Nuage en {(time.time() - debut) / 60:.1f} min")
    if echecs:
        print("✖ échecs :", *echecs[:20], sep="\n  ")
        sys.exit(1)


if __name__ == "__main__":
    main()
