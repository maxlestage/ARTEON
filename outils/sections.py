#!/usr/bin/env python3
"""Les mots qui rangent les œuvres du monde dans les sections de l'application : les thèmes, les
techniques et les musées des expositions (ios/ARTEON.swiftpm/Sections.swift).

    python3 outils/sections.py                 # écrit outils/monde/sections.json
    python3 outils/sections.py --essai <dir>   # compte, sur des listes d'œuvres, ce que chacun trouve

Les thèmes des expositions (« nuit ») sont écrits en français, en anglais et en espagnol dans
expositions/ : leurs traductions donnent les premiers mots cherchés dans les titres (« night »,
« noche »). EN_PLUS ajoute les autres langues des musées et les pluriels ; SANS retire les mots
qui veulent dire autre chose ailleurs (« or » en anglais, « Pierre », un prénom). Un thème nouveau
est donc rangé sans rien faire ici, une fois ce script relancé.

Le fichier : `themes`, les noms de chacun (`n`) et les mots à chercher (`m`). `techniques` : `mots`, cherchés dans la technique d'une œuvre (« ^or » : au début
seulement) ; `sauf`, ceux qui l'écartent ; `categories`, pour les œuvres sans technique. `musees` :
les noms d'un musée des expositions, et ses clés dans moisson.json.
"""

import json
import re
import sys
import tomllib
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
SORTIE = RACINE / "outils" / "monde" / "sections.json"

# Anglais (pluriels, synonymes), allemand, néerlandais, italien, portugais, suédois, finnois.
EN_PLUS = {
    "portrait": "portraits portret portretten bildnis ritratto retratos porträtt muotokuva portrett",
    "autoportrait": "self_portraits autoportraits selbstbildnis selbstporträt zelfportret autoritratto autoretrato självporträtt omakuva",
    "paysage": "landscapes paysages landschap landschaft paesaggio paisagem paisajes landskap maisema",
    "nature morte": "still_lifes natures_mortes stilleven stillleben natura_morta natureza_morta stilleben asetelma",
    "fleurs": "flower blumen blumenstück bloemen bloem fiori flores blommor kukkia bouquet",
    "fruits": "fruit früchte vruchten frutta frutas",
    "nuit": "nacht notte noite natt yö nocturne moonlight moonlit clair_de_lune mondschein maanlicht starry_night",
    "mer": "seas ocean meer zee mare hav meri seascape zeegezicht marine",
    "mort": "dead dood tod morte död kuolema deathbed",
    "enfance": "child children enfant enfants kind kinderen kinder niño niña bambino bambini criança lapsi childhood",
    "mythologie": "mythological jupiter apollo diana bacchus mercury minerva neptune hercules perseus orpheus cupid",
    "nu": "nudes nus naakt akt nudo desnudos nackt",
    "amour": "lovers amoureux liefde liebe amore cupid",
    "musique": "musician musicians musicien musiciens musik muziek concert lute guitar violin piano",
    "danse": "dancer dancers dancing danseuse danseuses danseur tanz ballo ballet tanssi",
    "intérieur": "interiors intérieurs interieurs innenraum interno sisäkuva",
    "famille": "families familie famiglia família familj perhe",
    "solitude": "lonely alone solitary",
    "jardin": "gardens jardins garten tuin giardino jardim trädgård puutarha",
    "ville": "cities town towns stad stadt città cidade stadsgezicht cityscape city_view street_scene",
    "travail": "worker workers working labour labourers arbeid arbeiter lavoro trabalho",
    "fête": "feasts festival fêtes carnival carnaval kermesse kermis fest",
    "histoire": "historical",
    "ciel": "clouds cloud nuages himmel lucht cielo wolken",
    "campagne": "rural farm farmhouse ferme boerderij",
    "cour": "courtier courtiers courtyard",
    "anges": "angel ange engel angelo anjo",
    "ange": "angels anges engel angelo anjo",
    "couple": "couples lovers",
    "poésie": "poem poems poet poète",
    "architecture": "architectural",
    "montagne": "mountains montagnes mountainous berg bergen gebirge montagna montanha alps alpes vuori mount",
    "théâtre": "theater theatrical actor actors actress stage",
    "maternité": "mother_and_child mère_et_enfant moeder_en_kind motherhood mutter_und_kind madonna",
    "femme": "women femmes vrouw vrouwen frau donna mulher kvinna nainen lady",
    "femmes": "woman femme vrouw vrouwen frauen donne mulheres kvinnor ladies",
    "venise": "venezia venedig venetian vénitien",
    "eau": "waters pond étang",
    "bouddhisme": "buddha bodhisattva buddhist bouddha guanyin avalokiteshvara",
    "jeunesse": "young jeune joven jung giovane jonge",
    "vierge": "madonna vergine jungfrau",
    "printemps": "frühling lente primavera vår kevät",
    "été": "sommer zomer verão sommar kesä summertime",
    "automne": "fall autumnal herbst herfst autunno outono syksy",
    "hiver": "inverno vinter talvi wintry",
    "égypte": "egyptian égyptien pharaoh pyramid pyramids nile",
    "mariage": "bride bridal bruiloft hochzeit matrimonio casamento",
    "fleuve": "rivers rivier fluss fiume rio joki",
    "rivière": "rivers stream rivier fluss fiume joki",
    "guerre": "battle bataille battles soldier soldiers slag schlacht battaglia batalla krieg oorlog",
    "prière": "praying prayers gebed gebet preghiera",
    "rome": "roma rom roman forum colosseum tiber",
    "bretagne": "breton bretonne bretons",
    "pluie": "rainy regen pioggia chuva sade",
    "neige": "snowy sneeuw schnee neve snö lumi",
    "village": "villages dorp dorf villaggio aldeia by_the_village",
    "repas": "supper dinner lunch breakfast banquet",
    "vieillesse": "old_man old_woman vieillard vieille_femme oude_man oude_vrouw alter_mann elderly",
    "animal": "animals animaux dieren tiere animali cow cows sheep cattle dog dogs cat lion horse horses bird birds",
    "animaux": "animal dieren tiere animali cow cows sheep cattle dog dogs cat lion horse horses",
    "oiseau": "birds oiseaux vogel vogels vögel uccello pájaro pássaro fågel lintu",
    "oiseaux": "bird oiseau vogel vogels vögel uccelli pájaros",
    "cheval": "horses chevaux paard paarden pferd pferde cavallo cavalo häst hevonen",
    "chevaux": "horse cheval paard paarden pferde cavalli",
    "chien": "dogs chiens hond hund cão koira",
    "chiens": "dog chien honden hunde cani",
    "chat": "cats chats kat katze gatto kissa",
    "forêt": "forests woods woodland bos wald bosco foresta floresta skog metsä",
    "arbres": "tree arbre bomen bäume alberi árvores träd puu",
    "soleil": "sunrise sunset sunlight sonne zon sole aurinko",
    "bal": "masquerade masked_ball dance_hall",
    "japon": "japanese japonais edo kyoto",
    "chine": "chinese chinois",
    "russie": "russian russe",
    "christ": "jesus jésus christus cristo ecce_homo crucifixion",
    "visage": "faces head heads tête",
    "chasse": "hunters hunter hunters chasseur chasseurs jagd jacht caccia",
    "paysans": "peasant paysan paysanne boer boeren bauer bauern contadini",
    "foule": "crowds crowd",
    "vie quotidienne": "daily_life everyday_life genre_scene",
    "bible": "biblical moses solomon testament",
    "evangile": "gospels",
    "ruines": "ruin ruine ruínas ruïne rovine ruinen",
    "pont": "bridges ponts brug brücke ponte bro silta",
    "maison": "houses maisons huis haus casa hus talo cottage cottages",
    "port": "harbour harbor harbours haven hafen porto hamn satama",
    "bateau": "boats boat ship ships bateaux barque schip schepen schiff schiffe barca navire sailing",
    "navire": "ships schip schepen schiff schiffe vessel_at_sea",
    "plage": "beaches strand spiaggia praia",
    "orage": "thunderstorm tempest tempête",
    "tempête": "tempest stormy orage",
    "roi": "kings koning könig re_d_italia rei kung kuningas",
    "reine": "queens koningin königin regina rainha drottning kuningatar",
    "cathédrale": "cathedrals kathedraal dom kathedrale cattedrale",
    "église": "church churches kerk kirche chiesa iglesia igreja kyrka kirkko",
    "rue": "streets straat strasse straße strada gata katu",
    "lune": "moonlight moonlit maan mond luna",
    "lecture": "reader lesende lezende lectrice liseuse",
    "saint": "saints heilige heiliger san sant são",
    "sainte": "santa heilige",
    "masque": "masks masques maske maschera máscara",
    "roses": "rose rosen rozen",
    "rose": "roses",
}

# Ce qui trompe : le mot dit autre chose dans une autre langue, ou trop de titres le portent.
SANS = {
    "*": "the te or campo negro leon victoria roman renard mare race canto recovery volume serie series album collection "
         "sable pueblo sol ave fall by re sur with son pan main mode novel san_jean saint_jean san_juan midsummer money",
    "pierre": "pierre", "vedette": "star estrella", "bois": "bois", "course": "course", "chef": "chief",
    "saint": "san", "sainte": "saint saints", "terre": "land", "enfance": "kind", "vie": "vida",
}
# Les mots de « * » gardés pour un thème.
QUAND_MEME = {"mode": "mode", "mer": "mare"}

IMPRIME = "etching engraving engraved lithograph lithography lithographie lithographs woodcut woodblock aquatint mezzotint " \
    "etched print printing letterpress estampe estampes eau_forte gravure grabado gravura stampa druck aguafuerte litografia " \
    "xilografia radierung holzschnitt collotype autotypie photoaquatint woodburytype photolithography nishiki_e"
PHOTO = "photograph photographic photographs photographie gelatin albumen collodion daguerreotype negative negatives silver_print " \
    "zilverdruk daglichtcollodiumzilverdruk daglichtgelatinezilverdruk ontwikkelgelatinezilverdruk fotografia fotografía photogravure platinum_print gélatino épreuve autochrome " \
    "stereograph carte_de_visite platinum salted_paper"
PEINT = "oil huile óleo öl olio olieverf tempera détrempe temple encaustic encaustique gesso watercolor watercolour paint painted"

# (clé, français, anglais, espagnol, allemand, italien, portugais, mots, sauf, catégories sans technique)
TECHNIQUES = [
    ("huile", "Peinture à l'huile", "Oil painting", "Pintura al óleo", "Ölmalerei", "Pittura a olio", "Pintura a óleo",
     "oil huile óleo öl ölfarbe olio olieverf olja öljy", "oil_spot", []),
    ("tempera", "Tempera et détrempe", "Tempera and distemper", "Temple", "Tempera", "Tempera", "Têmpera",
     "tempera têmpera détrempe distemper temple encaustic encaustique encáustica enkaustik encausto", "", []),
    ("fresque", "Fresque et peinture murale", "Fresco and wall painting", "Fresco y pintura mural", "Fresko und Wandmalerei",
     "Affresco e pittura murale", "Fresco e pintura mural",
     "fresco frescoes fresque fresko affresco peinture_murale wall_painting pintura_mural wandmalerei", "", []),
    ("aquarelle", "Aquarelle", "Watercolour", "Acuarela", "Aquarell", "Acquerello", "Aquarela",
     "watercolor watercolors watercolour watercolours aquarelle acuarela aquarell acquerello aquarela aquarel waterverf akvarell",
     IMPRIME, ["Aquarelle"]),
    ("gouache", "Gouache", "Gouache", "Gouache", "Gouache", "Guazzo", "Guache",
     "gouache bodycolor bodycolour guazzo guache aguada", "", []),
    ("pastel", "Pastel", "Pastel", "Pastel", "Pastell", "Pastello", "Pastel", "pastel pastels pastell pastello", "", ["Pastel"]),
    ("encre", "Encre et lavis", "Ink and wash", "Tinta y aguada", "Tinte und Lavierung", "Inchiostro e acquerellatura", "Tinta e aguada",
     "ink inks encre encres pen tinta tintas tinte tusche inchiostro inkt wash lavis plume pluma feder penna", IMPRIME + " " + PHOTO, []),
    ("fusain", "Fusain, craie et sanguine", "Charcoal and chalk", "Carboncillo y tiza", "Kohle und Kreide", "Carboncino e gesso", "Carvão e giz",
     "charcoal chalk chalks fusain craie sanguine carboncillo tiza kohle kreide carboncino carvão krijt", IMPRIME, []),
    ("crayon", "Crayon et mine de plomb", "Pencil and graphite", "Lápiz y grafito", "Bleistift und Graphit", "Matita e grafite", "Lápis e grafite",
     "graphite pencil crayon crayons mine_de_plomb lápiz grafito bleistift graphit matita grafite lápis potlood", IMPRIME, []),
    ("eau-forte", "Eau-forte", "Etching", "Aguafuerte", "Radierung", "Acquaforte", "Água-forte",
     "etching etchings etched eau_forte eaux_fortes aguafuerte radierung acquaforte água_forte drypoint pointe_sèche", "clay glass steel iron acier stoneware", []),
    ("aquatinte", "Aquatinte", "Aquatint", "Aguatinta", "Aquatinta", "Acquatinta", "Água-tinta",
     "aquatint aquatinte aguatinta aquatinta acquatinta água_tinta", "", []),
    ("burin", "Gravure au burin et en taille-douce", "Engraving", "Grabado a buril", "Kupferstich", "Incisione a bulino", "Gravura a buril",
     "engraving engravings engraved burin gravure_sur_cuivre gravure_au_pointillé buril kupferstich bulino stipple stippelwerk grabado_en_cobre "
     "incisione_su_rame gravura_em_cobre", "wood_engraving wood_engravings bronze silver gold brass steel glass iron copper ivory jade", []),
    ("maniere-noire", "Manière noire", "Mezzotint", "Mezzotinta", "Mezzotinto", "Mezzatinta", "Meia-tinta",
     "mezzotint mezzotints manière_noire mezzotinta mezzotinto mezzatinta meia_tinta schabkunst", "", []),
    ("lithographie", "Lithographie", "Lithography", "Litografía", "Lithografie", "Litografia", "Litografia",
     "lithograph lithographs lithography lithographie lithographiée litografía litografia lithografie steindruck chromolithograph "
     "chromolithography chromolithographie toonlithografie offsetlithografie autographie", "", []),
    ("bois-grave", "Gravure sur bois et estampe japonaise", "Woodcut and Japanese print", "Xilografía y estampa japonesa",
     "Holzschnitt und japanischer Druck", "Xilografia e stampa giapponese", "Xilogravura e estampa japonesa",
     "woodcut woodcuts woodblock gravure_sur_bois wood_engraving wood_engravings xilografía xilografia xilogravura holzschnitt houtsnede nishiki_e "
     "holzstich grabado_en_madera incisione_su_legno gravura_em_madeira surimono", "", ["Estampe japonaise"]),
    ("photographie", "Photographie", "Photography", "Fotografía", "Fotografie", "Fotografia", "Fotografia",
     PHOTO + " photo fotografie tirage héliographie heliograph cyanotype ambrotype tintype albuminé platine héliogravure", "", ["Photographie"]),
    ("photomecanique", "Impression photomécanique", "Photomechanical print", "Impresión fotomecánica", "Lichtdruck und Autotypie", "Stampa fotomeccanica",
     "Impressão fotomecânica", "collotype autotypie autotype photoaquatint woodburytype photolithography photogravure héliogravure photomechanical "
     "photomécanique fotomecánica heliogravüre heliogravure lichtdruck phototypie", "", []),
    ("bronze", "Bronze", "Bronze", "Bronce", "Bronze", "Bronzo", "Bronze",
     "bronze bronce bronzo copper_alloy alliage_cuivreux aleación_de_cobre kupferlegierung lega_di_rame liga_de_cobre", "", ["Sculpture en bronze"]),
    ("marbre", "Marbre", "Marble", "Mármol", "Marmor", "Marmo", "Mármore", "marble marbre mármol marmor marmo mármore marmer", PEINT, []),
    ("pierre", "Pierre", "Stone", "Piedra", "Stein", "Pietra", "Pedra",
     "stone limestone sandstone granite basalt diorite schist steatite alabaster travertine slate calcaire schiste albâtre granit grès_rouge "
     "pierre piedra caliza alabastro stein kalkstein sandstein alabaster pietra calcare pedra calcário", PEINT + " " + IMPRIME, []),
    ("platre", "Plâtre et stuc", "Plaster and stucco", "Yeso y estuco", "Gips und Stuck", "Gesso e stucco", "Gesso e estuque",
     "plaster stucco plâtre stuc yeso estuco gips stuck stucco estuque", PEINT.replace(" painted", "").replace(" paint", ""), []),
    ("bois", "Bois", "Wood", "Madera", "Holz", "Legno", "Madeira",
     "wood bois madera holz legno madeira hout oak walnut mahogany limewood boxwood chêne épicéa cyprès érable poirier ébène ebony lindenholz roble",
     PEINT + " " + IMPRIME + " " + PHOTO, ["Sculpture en bois"]),
    ("terre-cuite", "Terre cuite", "Terracotta", "Terracota", "Terrakotta", "Terracotta", "Terracota",
     "terracotta terra_cotta terre_cuite terracota terrakotta clay barro_cocido", "", ["Sculpture en terre cuite", "Vases grecs"]),
    ("ceramique", "Céramique et faïence", "Ceramics and earthenware", "Cerámica y loza", "Keramik und Fayence", "Ceramica e maiolica", "Cerâmica e faiança",
     "ceramic ceramics earthenware stoneware faience pottery céramique cerámica keramik ceramica cerâmica faïence fayence majolique maiolica majolica "
     "loza steingut steinzeug raku fritware stonepaste pâte_siliceuse grès_émaillé grès_à grès_fin gres faiança", "", ["Céramique"]),
    ("porcelaine", "Porcelaine", "Porcelain", "Porcelana", "Porzellan", "Porcellana", "Porcelana",
     "porcelain porcelaine porcelana porzellan porcellana porselein", "", ["Porcelaine"]),
    ("verre", "Verre et vitrail", "Glass and stained glass", "Vidrio y vidriera", "Glas und Glasmalerei", "Vetro e vetrata", "Vidro e vitral",
     "glass verre vidrio glas vetro vidro vitrail vitral vidriera glasmalerei vetrata", PHOTO + " " + PEINT, ["Verre"]),
    ("mosaique", "Mosaïque", "Mosaic", "Mosaico", "Mosaik", "Mosaico", "Mosaico", "mosaic mosaïque mosaico mosaik tesserae tesselles", "", []),
    ("email", "Émail", "Enamel", "Esmalte", "Email", "Smalto", "Esmalte",
     "enamel enamels enameled enamelled émail émaux émaillé esmalte esmaltes email smalto smalti cloisonné champlevé", "earthenware porcelain porcelaine grès gres", []),
    ("or", "Or et dorure", "Gold and gilding", "Oro y dorado", "Gold und Vergoldung", "Oro e doratura", "Ouro e douramento",
     "gold gilt gilded ^or et_or feuille_d_or doré dorée oro dorado vergoldet dorato ouro dourado goud", "", []),
    ("argent", "Argent", "Silver", "Plata", "Silber", "Argento", "Prata", "silver argent plata silber argento prata zilver", PHOTO, []),
    ("fer", "Fer et acier", "Iron and steel", "Hierro y acero", "Eisen und Stahl", "Ferro e acciaio", "Ferro e aço",
     "iron steel fer acier hierro acero eisen stahl ferro acciaio aço ijzer staal", "steel_engraving " + PEINT, []),
    ("cuivre", "Cuivre et laiton", "Copper and brass", "Cobre y latón", "Kupfer und Messing", "Rame e ottone", "Cobre e latão",
     "copper brass cuivre laiton cobre latón kupfer messing rame ottone latão koper",
     "copper_alloy " + PEINT + " " + IMPRIME, []),
    ("ivoire", "Ivoire et os", "Ivory and bone", "Marfil y hueso", "Elfenbein und Bein", "Avorio e osso", "Marfim e osso",
     "ivory ivoire marfil elfenbein avorio marfim ivoor bone", "", ["Ivoire"]),
    ("jade", "Jade et pierres dures", "Jade and hardstones", "Jade y piedras duras", "Jade und Hartsteine", "Giada e pietre dure", "Jade e pedras duras",
     "jade nephrite jadeite néphrite jadéite nefrita jadeíta giada agate carnelian lapis_lazuli quartz cristal_de_roche rock_crystal sardonyx onyx jasper",
     "", ["Jade et pierres dures"]),
    ("soie", "Soie", "Silk", "Seda", "Seide", "Seta", "Seda", "silk soie seda seide seta zijde",
     "ink encre tinta tinte inchiostro color colors colour colours couleurs colores farben colori cores " + PEINT, []),
    ("textile", "Laine, coton et lin", "Wool, cotton and linen", "Lana, algodón y lino", "Wolle, Baumwolle und Leinen", "Lana, cotone e lino", "Lã, algodão e linho",
     "wool cotton linen laine coton lin lana algodón lino wolle baumwolle leinen cotone lã algodão linho wol katoen",
     PEINT + " " + PHOTO + " " + IMPRIME + " paper papier cardboard ink", []),
    ("tapisserie", "Tapisserie, broderie et dentelle", "Tapestry, embroidery and lace", "Tapiz, bordado y encaje", "Tapisserie, Stickerei und Spitze",
     "Arazzo, ricamo e pizzo", "Tapeçaria, bordado e renda",
     "tapestry embroidery embroidered lace tapisserie broderie brodée brodé dentelle tapiz bordado encaje stickerei spitze arazzo ricamo pizzo "
     "tapeçaria renda needlework velours_noué", "", ["Tapisseries et tapis", "Dentelle et broderie"]),
    ("laque", "Laque", "Lacquer", "Laca", "Lack", "Lacca", "Laca", "lacquer lacquered laque laca lackarbeit lacca maki_e", "", ["Laque"]),
    ("parchemin", "Parchemin et vélin", "Parchment and vellum", "Pergamino y vitela", "Pergament und Velin", "Pergamena", "Pergaminho e velino",
     "parchment vellum parchemin vélin pergamino vitela pergament pergamena pergaminho perkament", "papier_vélin", []),
    ("rouleau", "Rouleaux et paravents", "Scrolls and screens", "Rollos y biombos", "Rollbilder und Stellschirme", "Rotoli e paraventi", "Rolos e biombos",
     "hanging_scroll handscroll folding_screen folding_screens rouleau paravent paravents rollo biombo rollbild querrolle stellschirm rotolo "
     "paravento rolo biombos scroll", "", ["Rouleaux et paravents"]),
    ("cire", "Cire", "Wax", "Cera", "Wachs", "Cera", "Cera", "wax ^cire cera wachs", "cire_perdue cera_perdida cera_persa crayon resist " + PEINT, []),
    ("collage", "Collage et papier découpé", "Collage and cut paper", "Collage y papel recortado", "Collage und Scherenschnitt", "Collage e carta ritagliata",
     "Colagem e papel recortado", "collage colagem cut_paper cut_coated_paper papier_découpé papiers_imprimés scherenschnitt", "", []),
]

# Les musées des expositions (le début de leur nom en français) et leurs clés dans moisson.json.
MUSEES = [
    ("met met-asie met-islam met-afrique-ameriques", "Metropolitan Museum of Art"),
    ("chicago", "Art Institute of Chicago"), ("cleveland", "Cleveland Museum of Art"), ("smk", "SMK – "),
    ("washington washington-estampes", "National Gallery of Art, Washington"), ("smithsonian art-americain", "Smithsonian American Art Museum"),
    ("louvre", "Musée du Louvre, Paris"), ("orsay", "Musée d'Orsay, Paris"), ("rijksmuseum rijks", "Rijksmuseum, Amsterdam"),
    ("prado", "Musée du Prado"), ("londres", "National Gallery, Londres"), ("offices", "Galerie des Offices"),
    ("ermitage", "Musée de l'Ermitage"), ("vienne", "Kunsthistorisches Museum"), ("mauritshuis", "Mauritshuis"),
    ("belvedere", "Österreichische Galerie Belvedere"), ("anvers", "Musée royal des Beaux-Arts (KMSKA)"), ("stockholm", "Nationalmuseum, Stockholm"),
    ("oslo", "Nasjonalmuseet, Oslo"), ("helsinki kansallisgalleria", "Ateneum"), ("varsovie", "Musée national de Varsovie"),
    ("carnavalet", "Musée Carnavalet"), ("boston", "Museum of Fine Arts, Boston"), ("philadelphie", "Philadelphia Museum of Art"),
    ("brooklyn", "Brooklyn Museum"), ("getty getty-ouvert", "J. Paul Getty Museum"), ("los-angeles", "Los Angeles County Museum of Art"),
    ("walters walters-objets", "Walters Art Museum"), ("munich", "Alte Pinakothek"), ("cracovie", "Musée national de Cracovie"),
    ("victoria-albert", "Victoria and Albert Museum"), ("tate", "Tate Britain"), ("prague", "Galerie nationale de Prague"),
    ("taipei", "Musée national du Palais"), ("tretiakov", "Galerie Tretiakov"), ("zurich", "Kunsthaus Zürich"),
    ("bruxelles", "Musées royaux des Beaux-Arts de Belgique"), ("barcelone", "Museu Nacional d'Art de Catalunya"), ("musee-russe", "Musée russe"),
    ("british-museum", "British Museum"), ("berlin-xixe", "Alte Nationalgalerie"), ("budapest", "Galerie nationale hongroise"),
    ("portraits-washington portraits-smithsonian", "National Portrait Gallery, Washington"), ("hambourg", "Hamburger Kunsthalle"),
    ("bale", "Kunstmuseum Basel"), ("bale", "Kunstmuseum, Bâle"), ("van-gogh", "Van Gogh Museum"), ("otterlo", "Musée Kröller-Müller"),
    ("melbourne", "National Gallery of Victoria"), ("tokyo", "Musée national de Tokyo"), ("yale yale-ouvert", "Yale University Art Gallery"),
    ("yale-britannique", "Yale Center for British Art"), ("buenos-aires", "Museo Nacional de Bellas Artes, Buenos Aires"),
    ("pinacotheque-sao-paulo", "Pinacoteca do Estado"), ("museu-paulista", "Museu Paulista"), ("pays-de-galles", "Bibliothèque nationale du pays de Galles"),
    ("national-trust", "National Trust"), ("edimbourg", "National Galleries of Scotland"), ("dresde", "Gemäldegalerie Alte Meister"),
    ("detroit", "Detroit Institute of Arts"), ("wallace", "Wallace Collection"), ("chantilly", "Musée Condé"), ("clark", "Clark Art Institute"),
    ("lenbachhaus", "Städtische Galerie im Lenbachhaus"), ("venise", "Gallerie dell'Accademia"), ("cooper-hewitt", "Cooper Hewitt"),
    ("art-asiatique", "Freer Gallery of Art"),
]


def plie(texte):
    """Comme `folded` dans l'application : sans accents, ligatures ni majuscules."""
    texte = texte.lower().replace("œ", "oe").replace("æ", "ae").replace("ß", "ss")
    return "".join(c for c in unicodedata.normalize("NFD", texte) if not unicodedata.combining(c))


def mots(texte):
    return re.findall(r"[^\W_]+", plie(texte))


def groupe(texte):
    """« nacht clair_de_lune ^or » : des mots, ou des suites de mots reliés par « _ »."""
    return ["^" * m.startswith("^") + " ".join(mots(m.replace("_", " "))) for m in texte.split()]


def oeuvres(dossier):
    for fichier in sorted((RACINE / "expositions").glob("*.toml")):
        chemin = fichier if not dossier else RACINE / "expositions" / "traductions" / dossier / fichier.name
        yield fichier.stem, tomllib.loads(chemin.read_text(encoding="utf-8")).get("oeuvres", [])


def valeurs(oeuvre, champ):
    if champ in oeuvre:
        return oeuvre[champ]
    for v in oeuvre.values():
        if isinstance(v, dict) and champ in v:
            return v[champ]
    return None


def compose():
    francais = {nom: liste for nom, liste in oeuvres("")}
    themes, lieux = defaultdict(set), defaultdict(set)
    for langue in ("", "en", "es"):
        for nom, liste in oeuvres(langue):
            for fr, autre in zip(francais[nom], liste, strict=True):
                a, b = valeurs(fr, "themes") or [], valeurs(autre, "themes") or []
                if len(a) == len(b):
                    for x, y in zip(a, b):
                        themes[plie(x)].add(" ".join(mots(y)))
                c, d = valeurs(fr, "collection"), valeurs(autre, "collection") or valeurs(fr, "collection")
                if c and d:
                    lieux[c].add(plie(d.split(" (")[0].replace("’", "'")))
    # L'allemand, l'italien et le portugais ne donnent que des noms : leurs mots, cherchés dans tous les
    # titres, tromperaient trop souvent. EN_PLUS choisit ceux qui servent.
    ailleurs = defaultdict(set)
    for langue in ("de", "it", "pt"):
        for nom, liste in oeuvres(langue):
            for fr, autre in zip(francais[nom], liste, strict=True):
                for x, y in zip(valeurs(fr, "themes") or [], valeurs(autre, "themes") or []):
                    ailleurs[plie(x)].add(" ".join(mots(y)))
    plus = {plie(k): v for k, v in EN_PLUS.items()}
    sans = {plie(k): set(groupe(v)) for k, v in SANS.items()}
    garde = {plie(k): set(groupe(v)) for k, v in QUAND_MEME.items()}
    # Un thème d'EN_PLUS peut n'être dans aucune exposition aujourd'hui.
    sortie = {}
    for theme, noms in sorted(themes.items()):
        ajout = plus.get(theme, "")
        tous = set(noms) | set(groupe(ajout))
        interdits = (sans["*"] | sans.get(theme, set())) - garde.get(theme, set())
        dits = {m for m in tous if m in interdits or m.isdigit() or len(m) < 2}
        sortie[theme] = {"n": sorted(set(noms) | ailleurs[theme] | {" ".join(mots(theme))}), "m": sorted(tous - dits)}
    techniques = [
        {"cle": t[0], "fr": t[1], "en": t[2], "es": t[3], "de": t[4], "it": t[5], "pt": t[6],
         "mots": sorted(set(groupe(t[7]))), "sauf": sorted(set(groupe(t[8])) - set(groupe(t[7]))), "categories": t[9]}
        for t in TECHNIQUES
    ]
    musees = {}
    for cles, debut in MUSEES:
        noms = set().union(*(v for k, v in lieux.items() if k.startswith(debut)))
        if not noms:
            print(f"  aucune œuvre exposée : {debut}")
        musees.setdefault(cles, set()).update(noms)
    return {
        "_": "Écrit par outils/sections.py : ne pas modifier à la main.",
        "themes": list(sortie.values()),
        "techniques": techniques,
        "musees": [{"cles": c.split(), "noms": sorted(n)} for c, n in musees.items()],
    }


def essai(donnees, dossier):
    """Ce que chaque thème et chaque technique trouvent dans des listes d'œuvres (branche `listes`)."""
    def table(entrees):
        t = defaultdict(set)
        for cle, liste in entrees:
            for m in liste:
                t[tuple(m.split())].add(cle)
        return t

    def trouve(jetons, t, ou=None):
        for i in range(len(jetons)):
            for n in range(1, 5):
                g = tuple(jetons[i : i + n])
                if len(g) < n:
                    break
                for cle in t.get(g, ()):
                    yield cle, " ".join(g)
                if i == 0:
                    for cle in t.get(("^" + g[0],) + g[1:], ()):
                        yield cle, "^" + " ".join(g)
    par_theme = table((t["n"][0], t["m"]) for t in donnees["themes"])
    par_mot = table((t["cle"], t["mots"]) for t in donnees["techniques"])
    par_veto = table((t["cle"], t["sauf"]) for t in donnees["techniques"])
    compte, preuve, exemples = Counter(), defaultdict(Counter), defaultdict(Counter)
    total = ranges = matieres = 0
    vus = {}
    restes = Counter()
    for f in Path(dossier).rglob("[0-9]*.json"):
        for r in json.loads(f.read_text(encoding="utf-8"))["oeuvres"]:
            total += 1
            cles = {}
            for cle, m in trouve(mots(r[1] or ""), par_theme):
                cles.setdefault(cle, m)
            ranges += bool(cles)
            for cle, m in cles.items():
                compte[cle] += 1
                preuve[cle][m] += 1
            if r[8]:
                if r[8] not in vus:
                    j = mots(r[8])
                    vus[r[8]] = {c for c, _ in trouve(j, par_mot)} - {c for c, _ in trouve(j, par_veto)}
                matieres += bool(vus[r[8]])
                if not vus[r[8]]:
                    restes[r[8]] += 1
                for c in vus[r[8]]:
                    exemples[c][r[8]] += 1
    print(f"{total} œuvres : {ranges} ont un thème, {matieres} une technique")
    for cle, n in compte.most_common(260):
        print(f"{cle} {n} : " + ", ".join(f"{m} {k}" for m, k in preuve[cle].most_common(4)), end=" | ")
    print()
    for t in donnees["techniques"]:
        e = exemples[t["cle"]]
        print(f"{t['cle']} {sum(e.values())} : {e.most_common(4)} … {list(e)[-3:]}")
    print("sans technique connue :", restes.most_common(50))


if __name__ == "__main__":
    donnees = compose()
    if "--essai" in sys.argv:
        essai(donnees, sys.argv[-1])
    else:
        SORTIE.write_text(json.dumps(donnees, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
        print(f"{len(donnees['themes'])} thèmes, {len(donnees['techniques'])} techniques, {len(donnees['musees'])} musées, {SORTIE.stat().st_size // 1024} Ko")
