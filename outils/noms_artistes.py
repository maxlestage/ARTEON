#!/usr/bin/env python3
"""Les artistes des listes Wikidata (branche « listes », outils/listes_wikidata.py) rapprochés de
l'annuaire, dont les noms sont en français :

  - un nom qui est une autre forme d'un artiste connu (« J. M. W. Turner », « Ilya Repin ») va dans
    outils/monde/alias.json : ses œuvres rejoignent les autres, sous un seul artiste ;
  - un artiste que l'annuaire n'a pas du tout y entre (outils/monde/annuaire.json).

Deux noms ne sont réunis que si les années de naissance ET de mort sont les mêmes, et si le nom de
famille l'est aussi (un mot rare en commun, ou sa transcription : « Shishkin », « Chichkine ») ; ou si
le nom entier est le même, avec une date identique et l'autre à dix ans près. Un rapprochement incertain
n'est ni réuni ni ajouté : il attend d'être relu, et sa réponse va dans alias.json.

  git fetch origin listes && git archive FETCH_HEAD | tar -x -C <dossier>
  python3 outils/noms_artistes.py <dossier> [--essai]

Bibliothèque standard de Python seulement.
"""

import difflib
import itertools
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from listes_api import champ
from listes_ouvertes import ENTREPRISE, INCERTAIN, personne
from monde_web import cle_nom

MONDE = Path(__file__).resolve().parent / "monde"
PETITS = set("the elder younger the le la les de des du der den van von di da del della ancien aine vieux jeune l d i ii iii iv "
             "junior senior jr sr fils pere and et y zu ten ter of saint st san master maitre meister meester monogrammist".split())
SONS = [("tsch", "ch"), ("sch", "ch"), ("tch", "ch"), ("sh", "ch"), ("kh", "h"), ("zh", "j"), ("ph", "f"), ("ou", "u"),
        ("ck", "k"), ("c", "k"), ("w", "v"), ("y", "i"), ("ß", "ss"), ("ł", "l"), ("ø", "o")]
# Au Japon et en Chine, le nom de famille vient d'abord : le partager n'est pas un hasard.
FAMILLES = set("kano utagawa katsushika tosa torii kitagawa utamaro ando suzuki watanabe tani mori maruyama matsumura kikugawa "
               "keisai totoya yashima wang zhang chen li liu zhao shen wu xu yang huang zhou kim yi".split())
# Les formes trop différentes pour être devinées : surnoms, initiales, dates voisines (relues une par une).
SURS = {"adolphe ladurner": "guillaume adolphe ladurner", "benjamin constant": "jean joseph benjamin constant",
        "charles nicolas storm van s gravesande": "carel nicolaas storm van s gravesande",
        "cornelius janson van ceulen the younger": "cornelis (ii) janssens van ceulen",
        "daniel dupuis": "daniel jean baptiste dupuis", "francois langlois": "francois langlois dit chartres",
        "franz gabriel fiesinger": "gabriel fiesinger", "frederick francis foottet": "frederick foottet",
        "gion seitoku": "seitoku gion", "giovanni antonio da pordenone": "le pordenone",
        "giovanni battista brustoloni": "giambattista brustolon", "hans leonard schaufelein": "hans schaufelein",
        "hans ulrich franckh": "hans ulrich franck", "hans wechtlin": "johannes wechtlin",
        "herman jansz muller": "harmen jansz muller", "hyacinthe louis aubry lecomte": "jean baptiste aubry lecomte",
        "hyacinthe louis victor jean baptiste aubry lecomte": "jean baptiste aubry lecomte",
        "isidore stanislaus henri helman": "isidore stanislas henri helman", "jacob coelemans": "jacques coelemans",
        "jacobus smies": "jacob smies", "jacopo cestaro": "giacomo cestaro",
        "janus lutma the younger": "johannes lutma", "jean baptiste clesinger": "auguste clesinger",
        "jean baptiste lemoyne ii": "jean baptiste lemoyne", "jean philippe george": "philippe george",
        "johan jakob neuss": "johann jakob neuss", "john hoskins i": "john hoskins",
        "john hoskins the elder": "john hoskins", "john van der gucht": "john vandergucht",
        "lambert suavius": "lambert zutman dit suavius", "louis carrogis de carmontelle": "carmontelle",
        "louis pierre alphonse bichebois": "alphonse bichebois", "maria margaretha van os": "maria margrita van os",
        "master allaert claesz": "allaert claesz", "matthias nicoles marie vivier": "mathias nicolas marie vivier",
        "matthias von kinkelbach quad": "matthias quad",
        "mihail petrowitsch clodt von jurgensburg": "mikhail petrovitch klodt",
        "nicolas de larmessin nuorempi / den yngre / the younger": "nicolas iv de larmessin",
        "nicolas ozanne": "nicolas marie ozanne", "nicolas van houy": "nicolas de hoey",
        "patas": "charles emmanuel patas", "peter paul joseph noel": "paul noel",
        "philipp friedrich von hetsch": "philipp friedrich hetsch",
        "philipp jacques loutherbourg": "philipp jakob loutherbourg",
        "pieter dircksz van santvoort": "pieter dircksz santvoort", "raku donyu": "donyu",
        "robetta": "cristofano robetta", "romanino": "il romanino",
        "savelli sperandio": "sperandio di bartolommeo de savelli", "shigeharu": "ryusai shigeharu",
        "simon wynhoutsz frisius": "simon frisius", "søren emil carlsen": "emil carlsen",
        "t frantisek simon": "tavik frantisek simon", "takemoto": "takemoto hayata",
        "utagawa toyoshige": "utagawa toyokuni ii", "willem van nieuwlandt ii": "guilliam van nieulandt",
        "yamamoto shinryo baiitsu": "yamamoto baiitsu",
"domenichino": "le dominiquin", "pietro perugino": "le perugin", "antonio da correggio": "le correge",
        "henry fuseli": "johann heinrich fussli", "quinten massijs": "quentin metsys",
        "a j russell": "andrew joseph russell", "a lommelin": "adriaen lommelin",
        "alade joseph lorentz": "alcide joseph lorentz", "alexey bogolyubov": "alexei petrovitch bogoliouboff",
        "anthonie van den bos": "anthonie van den bosch", "baldassare estense": "baldassare d este",
        "baron adolf de meyer": "baron adolph de meyer", "baron francois pascal simon gerard": "francois gerard",
        "bartolommeo caporali": "bartolomeo caporali", "bernard lepicie": "francois bernard lepicie", "c l pond": "charles l pond", "caleb l howe": "caleb lysander howe",
        "christiaan sepp": "christiaan andreas sepp", "clara wolcott driscoll": "clara driscoll", "correggio": "le correge",
        "crispijn van den broeck": "crispin van den broeck", "edouard alexis daveluy": "edouard daveluy",
        "franciscus joseph octave van der donckt": "joseph octave van der donckt",
        "frederic auguste la guillermie": "auguste laguillermie", "frederick g hall": "frederick garrison hall",
        "frederique emile auguste o connell miethe": "frederique emilie auguste o connell",
        "g bleker": "gerrit claesz bleker", "georges hermann rene paul": "hermann paul",
        "gerard scotin ii": "louis gerard scotin", "giacomo palma": "palma le jeune",
        "gian jacopo caraglio": "jean jacques caraglio", "giovanni jacopo caraglio": "jean jacques caraglio",
        "girault de prangey": "philibert jos girault de prangey",
        "giuseppe cesari called cavaliere d arpino": "cavalier d arpin", "guillaume de l isle": "guillaume delisle",
        "hendrik jozef franciscus van der poorten": "hendrick josef franciscus van der poorten",
        "henri manesse": "georges henri manesse", "hippolyte lebas": "hippolyte le bas",
        "hubert francois bourguignon gravelot": "hubert francois gravelot", "huib van hove bz": "hubertus van hove",
        "isaiah west taber": "isaiah w taber", "j e whitney": "joel e whitney", "j f jarvis": "john fillis jarvis",
        "j p ball": "james presley ball", "jacob van geel": "jacob jacobsz van geel",
        "jacques raymond lucotte": "j r lucotte", "jan thomas": "jan thomas van ieperen", "jan wierix": "johannes wierix",
        "johann christoph weigel": "christoph weigel l ancien", "johann gotthard muller": "johann gotthard von muller",
        "joseph philibert girault de prangey": "philibert jos girault de prangey", "jules boilly": "julien leopold boilly",
        "jusepe ribera": "jose de ribera", "karl gustav amling": "carl gustav von amling", "kustaa iii": "gustave iii",
        "lisette wesmael": "elisabeth wesmael", "lorck melchior": "melchior lorck", "louis parnard": "louis antoine pamard",
        "maestro giorgio andreoli": "giorgio andreoli", "marco dente da ravenna": "marco dente",
        "morton livingston schamberg": "morton schamberg", "o pierre havens": "oscar pierre havens",
        "pietro sante bartoli": "pietro santi bartoli", "reinier nooms called zeeman": "reinier nooms",
        "severo da ravenna": "severo calzetta da ravenna", "sultan ali al mashadi": "sultan ali al mashhadi",
        "theodoor van loon": "theodore van loon", "theodor roos": "theodore roos",
        "theodore tscharner": "antoine theodore t scharner", "tommaso manzuoli": "maso da san friano",
        "utagawa hiroshige iii": "hiroshige iii", "w h martin": "william h martin", "watanabe nobukazu": "nobukazu",
        "wilhelm j burger": "wilhelm burger", "william de morgan": "william frend de morgan",
        "wincenty de lesseur": "wincenty fryderyck lesseur", "wolfgang huber": "wolf huber"}
# Des artistes bien distincts de ceux qui leur ressemblent (relus un par un).
DISTINCTS = {"abner reeder", "alexandre joseph boens", "alphee dubois", "anna louisa geertruyda bosboom toussaint",
             "antoon bauduin", "baron paul des granges", "bengt richter", "benjamin franklin smith", "c w j johnson",
             "carl friedrich patzschke", "carl rau", "charles e barber", "charles julian light", "charles laborde",
             "charles meunier", "charles smith allen", "chauncey bradley ives", "christiaan bos", "david wilson",
             "dr james leon williams", "dr william abraham bell", "dr william robertson", "edouard louis geerts",
             "edward c moore", "edward m estabrooke", "emery walker", "emile morren", "esther behrens", "felix hess",
             "fenna de meyier", "francis j moulton", "francis n mitchell", "frederick h langdon davies",
             "frederick t stuart", "fridolin becker", "georg christoph schmidt", "george christian gebelein",
             "george wainwright harvey", "giovanni battista bonacina", "giovanni battista caracciolo",
             "henri beraldi", "henry brown", "henry dewitt moulton", "henry dmochowski saunders", "henry king",
             "ida josephine burgess", "isaac alexander de vries", "j h field", "j w wentzel",
             "jacob laurensz van der vinne", "james bartlett rich", "james douglas richardson", "james peters",
             "james w williams", "jan jansz van der vinne", "jan karel jacob de jonge", "jan rosen",
             "jean auguste marc", "jean baptiste alfred cornilliet", "jean dubois", "jean louis toussaint caron",
             "jo davidson", "joel de lange", "johan gerard lubbers", "johan hendrik willem swellengrebel",
             "johann friedrich wilhelm muller", "johann heinrich martin bosse", "johannes cornelis zurcher",
             "johannes franciscus christ", "john a spencer", "john adams elder", "john chandler moore",
             "john eastman palmer", "john i smart", "john moyr smith", "john robert parsons", "john rowson smith",
             "john stuart", "josef lobmeyr senior", "joseph edwards", "joseph roettiers", "julius wagner",
             "karel frederik van den berg", "kaspar braun", "leon evely", "louis desire dupont", "ludowyk smits",
             "macowin tuttle", "maria tesch", "marquis fayette king", "mary russell", "o g mason",
             "ottmar elliger the younger", "owen carter jones", "paulus jolly", "pieter anne haaxman", "raku tannyu",
             "robert ball hughes", "robert lovett sr", "rudolf mayer", "samuel buell", "samuel coleman",
             "teunis d dubois", "vincent van der vinne van lee", "walter beekerk", "wesley j cady",
             "william cleveland", "william george henry wright", "william h baker", "william joseph taylor",
             "william r howell", "william smith pelletreau", "wouter muller",
             "a m allen", "abraham dircksz santvoort", "barend w arendsen", "c jay taylor", "c w woodward",
             "charles amand durand", "charles aubry", "cherry kearton", "cornelis hofstede de groot",
             "cornelius jabez hughes", "daniel chester french", "donald mennie", "edward b koster", "edwin davis french",
             "elias hainzelmann", "francois godefroy", "frank mason good", "frederick garrison hall",
             "friedrich julius von kolkow", "g w baldwin", "georg jensen", "giovanni battista nolli", "hans meyer",
             "hendrik leffert meyling", "henricus wilhelmus couwenberg", "henry p moore", "henry taylor", "hugh reinagle",
             "isaac vincentsz van der vinne", "j a williams", "j b b wellington", "j j reilly", "j p mayall",
             "james merritt ives", "james robertson", "jean baptiste de grateloup", "jean baptiste pigalle",
             "jean michel liotard", "joel e whitney", "johann baptist obernetter", "johann gotthard von muller",
             "johannes gerardus kramer", "johannes lodewijk heldring", "john reich", "jose augusto da cunha moraes",
             "josephus hendrikus petrus coppens", "julien vallou de villeneuve", "karel johan lodewijk alberdingk thijm",
             "katsukawa shunsen", "knud knudsen", "l e walker", "louis robert werner", "marie therese martinet",
             "mathew carey", "octave maus", "paul martin", "percy john delf smith", "percy robertson", "s f adams",
             "sophus williams", "theodoor soeterik", "theodor bruggemann", "washington george smith", "willem de passe",
             "william chaffers", "william henry brown", "william kinnimond burton", "william l gill", "william saunders",
             "william stinson soule"}
# Mêmes dates et un mot en commun, mais deux personnes (relus un par un).
AUTRES = {("peter vischer", "peter vischer the younger"),
          ("raoul lamourdedieu", "raoul dufy"), ("mabel loomis todd", "ralph todd"),
          ("bayard henry tyler", "james gale tyler"), ("gyokuzan asahi", "asahi meido"),
          ("george holland", "john joseph holland"), ("louise girard", "alexis francois girard"),
          ("michael s brown", "eliphalet m brown"), ("kathe kohlsaat", "kathe kollwitz"),
          ("rufus merriman", "reuben merriman"), ("t young", "august young"),
          ("aldin veranus brown", "grafton tyler brown"), ("thomas walter wilson", "laurence wilson"),
          ("frank eugene smith", "william thomas smith"), ("willem lodewijk andrea", "lodewijk hendrik arends"),
          ("rosa jenik", "mario carl rosa"), ("eustace alfred reynolds ball", "henry reynolds steer"),
          ("th storm van s gravesande lammers van toorenburg", "carel nicolaas storm van s gravesande"),
          ("benjamin dean wyatt", "john dean paul"), ("jonathan scott hartley", "thomas scott elgood"),
          ("lionel de la laurencie", "lionel walden"), ("franz xaver eissner", "franz xaver bobleter"),
          ("giovanni battista bonacina", "giovanni battista galestruzzi"), ("william skinner simpson jr", "william simpson"),
          ("johann baptiste isenring", "jean baptiste bizard"), ("theobald senefelder", "clemens senefelder"),
          ("henriette brown", "hannah brown skeele"), ("anton krafft", "johann august krafft"),
          ("francois louis watteau fils", "louis joseph watteau"), ("pierre auguste raffaelli", "jean francois raffaelli"),
          ("flaminio allegrini", "francesco allegrini da gubbio"), ("koseki hisashi", "nakanishi koseki"), ("herbert williams", "john insco williams"),
          ("hyacinthe louis victor jean baptiste aubry lecomte", "hippolyte jean baptiste garnerey")}


def son(mot):
    for avant, apres in SONS:
        mot = mot.replace(avant, apres)
    return re.sub(r"(.)\1", r"\1", mot)


def proche(a, b):
    return difflib.SequenceMatcher(None, son(a), son(b)).ratio()


def mots(cle):
    return [m for m in cle.split() if m not in PETITS and len(m) > 2]


def seuls(a, b):
    """Les mots de `a` sans équivalent dans `b` : Jean-Michel et Jean-Étienne Liotard sont deux frères."""
    return [x for x in a if all(proche(x, y) < 0.7 for y in b)]


def meme_personne(cle, autre, vie, sa_vie):
    """1 : la même, 0 : une autre, None : à relire. Ses dates ne sont pas tout à fait les mêmes."""
    a, b = mots(cle), mots(autre)
    ecarts = sorted(abs(x - y) if x and y else 99 for x, y in zip(vie, sa_vie))
    ages = [bool(re.search(r"\b(elder|ancien|aine|vieux|senior|oudere)\b", c)) - bool(re.search(r"\b(younger|jeune|junior|ii)\b", c))
            for c in (cle, autre)]
    famille, prenom = proche(a[-1], b[-1]), proche(a[0], b[0])
    if ages[0] * ages[1] >= 0 and ecarts[0] == 0 and ecarts[1] <= 10 and len(a) > 1 and len(b) > 1 and (
            famille >= 0.85 and prenom >= 0.75 and not (seuls(a, b) and seuls(b, a)) or sorted(map(son, a)) == sorted(map(son, b))):
        return 1
    # Un parent ou un homonyme : le nom de famille en commun, mais ni le prénom, ni la naissance, ni la mort.
    if len(a) > 1 and len(b) > 1 and (ecarts[0] > 0 or ecarts[1] > 10) and a[0] in seuls(a, b) and b[0] in seuls(b, a):
        return 0
    if ecarts[1] < 99 and len(a) > 1 and len(b) > 1:
        # Rien qu'un prénom en commun (« Zacharias Dolendo », « Zacharias Wehme »).
        if a[-1] in seuls(a, b) and b[-1] in seuls(b, a) and (ecarts[0] or ecarts[1] > 2):
            return 0
        # Le même nom de famille, mais ni la même naissance, ni la même mort, et l'une à plus de sept ans.
        # « Hans Ulrich Franckh » et « Hans Ulrich Franck » restent à relire : tous les mots de l'un sont dans l'autre.
        if ecarts[0] and ecarts[1] > 7 and seuls(a, b) and seuls(b, a):
            return 0
    if famille >= 0.7 or prenom >= 0.8 and ecarts[1] <= 3 or set(map(son, a)) <= set(map(son, b)):
        return None
    return 0


def siecle(ne, mort):
    """« 1501–1600 » : un siècle, pas une vie."""
    return ne % 50 <= 1 and mort % 50 in (0, 49)


# « Studio of Hans Burgkmair », « Imitator of Corot » : pas l'œuvre du maître.
DOUTEUX = re.compile(r"imitator|pupil of|studio of|forger|signature|spurious|claims to|copied|written|designed by|\bmade by|manufactured|\battr\w*uted", re.I)


def signatures(dossier):
    """(nom, naissance, mort) de chaque œuvre signée, dans toutes les listes : Wikidata, les données
    ouvertes, le Met, le Rijksmuseum, et les musées à API (<dossier>/api), dont les fiches gardent leur forme."""
    musees = {m["cle"]: m for m in json.loads((MONDE / "moisson.json").read_text(encoding="utf-8"))["musees"]}
    for fichier in Path(dossier).rglob("[0-9]*.json"):
        m = musees.get(fichier.parent.name, {})
        champs = m.get("champs", {})
        for o in json.loads(fichier.read_text(encoding="utf-8"))["oeuvres"]:
            if isinstance(o, list):
                nom, ne, mort = o[2:5]
            else:
                nom, ne, mort = (champ(o, champs[c]) if c in champs else "" for c in ("artiste", "ne", "mort"))
                nom = nom.split(m.get("artiste_jusqua", "\0"))[0].strip()
                if not ne and "vie" in champs:
                    _, ne, mort = personne("X, " + champ(o, champs["vie"]))
                # « Silversmith: Paul Revere » : comme l'application (Harvest.swift, withoutRole).
                nom = re.sub(r"^[^\W\d_]+(?: [^\W\d_]+)?: (?=.)", "", nom)
                if INCERTAIN.search(nom) or nom.startswith("Ubekendt"):
                    continue
                if m.get("artiste_inverse"):  # « Goya, Francisco, 1746-1828. », comme Harvest.swift (ordered)
                    if not ne:
                        _, ne, mort = personne("X, " + nom)
                    morceaux = list(itertools.takewhile(lambda x: not re.search(r"\d", x), nom.split(", ")))
                    if not morceaux:
                        continue
                    morceaux = [re.sub(r"(?<=\w{2})\.$", "", x) for x in morceaux]
                    nom = " ".join([*morceaux[1:2], morceaux[0], *morceaux[2:]])
            if nom and not nom.startswith("http") and not DOUTEUX.search(nom):
                yield nom, ne, mort


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    annuaire = json.loads((MONDE / "annuaire.json").read_text(encoding="utf-8"))
    alias = json.loads((MONDE / "alias.json").read_text(encoding="utf-8"))
    connus = {cle_nom(a[0]): a for a in annuaire}
    prenoms = Counter(cle.split()[0] for cle in connus if cle)
    par_vie, par_mot = defaultdict(list), defaultdict(list)
    for cle, a in connus.items():
        if a[1] and a[2]:
            par_vie[a[1], a[2]].append(cle)
        for m in set(mots(cle)):
            par_mot[m].append(cle)

    vus = defaultdict(lambda: [Counter(), Counter(), 0])
    for nom, ne, mort in signatures(sys.argv[1]):
        v = vus[cle_nom(nom)]
        v[0][nom] += 1
        v[1][ne, mort] += 1
        v[2] += 1

    reunis, nouveaux, doutes, oeuvres = {}, [], [], 0
    # Les plus présents d'abord : « Timothy O'Sullivan » rejoint « Timothy H. O'Sullivan », ajouté juste avant.
    for cle, (noms, vies, n) in sorted(vus.items(), key=lambda v: (-v[1][2], v[0])):
        if not cle or cle in connus:
            continue
        ne, mort = (int(x) if re.fullmatch(r"\d+", x) else None for x in vies.most_common(1)[0][0])
        if not ne or not mort or siecle(ne, mort) or not mots(cle):
            continue
        siens, meme_nom, meme_son, douteux = mots(cle), [], [], False
        for autre in par_vie[ne, mort]:
            if (cle, autre) in AUTRES:
                continue
            autres = mots(autre)
            if not autres:
                # « Gu Xu » et « Xugu » ; un monogramme, lui, ne dit rien.
                douteux |= sorted(cle.replace(" ", "")) == sorted(autre.replace(" ", ""))
                continue
            if any(prenoms[m] < 12 for m in set(siens) & set(autres)):
                meme_nom.append(autre)
                continue
            famille, prenom = proche(siens[-1], autres[-1]), proche(siens[0], autres[0])
            if famille >= 0.8 and prenom >= 0.6:
                meme_son.append(autre)
            elif prenom >= 0.8 and famille <= 0.4 and len(siens) > 1 and siens[0] not in FAMILLES and prenoms[cle.split()[0]] >= 12 and len(seuls(siens, autres)) >= len(siens) - 1:
                # Un prénom courant et les mêmes dates, mais un tout autre nom : une rencontre de hasard.
                continue
            elif famille >= 0.8 or prenom >= 0.8 or famille >= 0.6 and prenom >= 0.5:
                douteux = True
        choix = meme_nom or meme_son
        if cle in SURS and SURS[cle] in connus:
            choix = [SURS[cle]]
        elif cle in DISTINCTS:
            choix = []
        if not choix and cle not in DISTINCTS:
            # Le même nom de famille, mais pas les mêmes dates.
            voisins = {k for m in siens if prenoms[m] < 12 for k in par_mot[m] if mots(k)}
            avis = {k: meme_personne(cle, k, (ne, mort), connus[k][1:3]) for k in voisins
                    if abs((connus[k][1] or 9999) - ne) <= 5 or abs((connus[k][2] or 9999) - mort) <= 5}
            choix = [k for k, v in avis.items() if v and (cle, k) not in AUTRES]
            douteux |= not choix and None in avis.values()
        if len(choix) == 1:
            reunis[cle] = choix[0]
            oeuvres += n
            continue
        nom = noms.most_common(1)[0][0]
        # Un prénom seul (« Benjamin ») ne dit pas qui c'est.
        if choix or douteux and cle not in DISTINCTS or len(siens) == 1 and prenoms[siens[0]] >= 12:
            # Les artistes connus à qui le comparer.
            autour = [k for k in par_vie[ne, mort] if mots(k)] + [k for m in siens if prenoms[m] < 12 for k in par_mot[m]
                      if abs((connus[k][1] or 9999) - ne) <= 5 or abs((connus[k][2] or 9999) - mort) <= 5]
            autour.sort(key=lambda k: -difflib.SequenceMatcher(None, cle, k).ratio())
            doutes.append((n, nom, ne, mort, [f"{k} {connus[k][1]}-{connus[k][2]}" for k in dict.fromkeys(choix or autour)][:3]))
        elif mort <= 1955 and 15 < mort - ne < 110 and nom[0].isupper() and not re.search(r"\d|\((?-i:[a-zà-ÿ])|\b(after|circle|school|workshop|company|studio)\b", nom, re.I) \
                and not re.search(r"[()]", nom) and not ENTREPRISE.search(nom) and not re.search(r"\bhouse of\b|glass(house|works)|porcelain|workshops?", nom, re.I):
            nouveaux.append([nom, ne, mort, n])
            connus[cle] = nouveaux[-1]
            par_vie[ne, mort].append(cle)
            for m in set(mots(cle)):
                par_mot[m].append(cle)

    # Jamais de chaîne : un alias mène toujours à un artiste de l'annuaire.
    alias.update({k: v for k, v in reunis.items() if k not in alias and k not in alias.values()})
    # Le nom que la table a déjà choisi (« michel ange ») l'emporte sur celui de l'annuaire.
    alias.update({v: k for k, v in reunis.items() if k in alias.values()})
    alias = {k: alias.get(v, v) for k, v in alias.items() if alias.get(v, v) != k and (k, v) not in AUTRES}
    print(f"{len(reunis)} formes réunies ({oeuvres} œuvres), {len(nouveaux)} artistes nouveaux "
          f"({sum(a[3] for a in nouveaux)} œuvres), {len(doutes)} laissés de côté")
    if "--essai" in sys.argv:
        print("réunis :", [(k, v) for k, v in reunis.items() if k not in alias or alias[k] != v][:20])
        print("à relire :", [f"{k} = {v}" for k, v in reunis.items() if difflib.SequenceMatcher(None, k, v).ratio() < 0.7])
        print("nouveaux :", sorted(nouveaux, key=lambda a: -a[3])[:60])
        print("doutes :", *(" | ".join(map(str, d)) for d in sorted(doutes, reverse=True)), sep="\n  ")
        print("rapprochés :", [f"{k} = {v}" for k, v in reunis.items() if connus[v][1:3] != [*map(int, vus[k][1].most_common(1)[0][0])]])
        return
    (MONDE / "alias.json").write_text(json.dumps(dict(sorted(alias.items())), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    annuaire = sorted(annuaire + nouveaux, key=lambda a: a[0].casefold())
    (MONDE / "annuaire.json").write_text(json.dumps(annuaire, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


if __name__ == "__main__":
    main()
