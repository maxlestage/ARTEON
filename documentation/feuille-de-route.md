# Feuille de route

La suite d'ARTEON, en petites tâches. **La première case non cochée est la prochaine tâche.** Une
tâche finie est cochée, avec la date et ce qui a été mesuré ; une tâche bloquée le dit et passe
à la suivante.

Règles, pour chaque tâche :

- vérifier une source sur de vraies réponses avant de l'ajouter ; rien n'est inventé ;
- domaine public seulement (artiste mort en 1955 au plus tard, œuvre d'avant 1931), licence et page
  du musée gardées pour chaque œuvre ;
- respecter les limites de chaque API (`pause` dans `moisson.json`) ;
- ne casser ni les expositions ni le fonctionnement hors ligne ; `swift test` dans `ios/` et, si
  du Rust change, `cargo test`, avant d'envoyer ;
- aucune IA dans le produit.

## 1. Plus d'œuvres et d'artistes

- [x] Les listes des 78 musées connus par Wikidata, préparées chaque semaine par GitHub
  (`.github/workflows/listes.yml`, `outils/listes_wikidata.py`, branche `listes`) : l'application les lit
  d'un coup. Un musée de plus par Wikidata : sa requête dans `outils/monde/wikidata.json`, le reste dans
  `outils/monde/moisson.json`.
- [ ] Images des sujets : 322 de plus les 28 et 29 décembre 2026, par QLever ; restent surtout les « sujets et motifs » les plus riches (`python3 outils/sujets_wikidata.py --images`, une demande par minute au plus).
- [x] SMK (Copenhague) : la moisson marche dans l'application, sur le simulateur de la CI : déjà 18 208
  œuvres quand la capture a été prise (27 décembre 2026).
- [x] Smithsonian American Art Museum : les 10 lots aboutissent (5 375 œuvres, 27 décembre 2026).
- [x] 28 musées d'Europe et des États-Unis par Wikidata : Louvre, Orsay, Rijksmuseum, Prado, National
  Gallery (Londres), Offices, Ermitage, Vienne, Yale… : environ 112 000 œuvres (27 décembre 2026).
- [x] Wellcome Collection (Londres), par son API ouverte : 21 730 peintures, dessins et estampes d'avant
  1931, moisson complète mesurée (27 décembre 2026).
- [x] Rijksmuseum : ses 850 814 fiches ouvertes sont toutes lues par GitHub (`.github/workflows/rijksmuseum.yml`,
  `outils/liste_rijksmuseum.py`), 655 236 œuvres sûrement libres. L'application en montre au plus 120 000 (`rijks`
  dans `moisson.json`) : estampes, dessins, photographies et objets, chaque artiste compris, à côté des tableaux
  de Wikidata et sans les répéter. Relevé de 60 000 le 27 décembre 2026.
- [x] Licence privée (27 décembre 2026) : `LICENSE`, le site et l'application. Vérifié pour un usage commercial :
  les musées de `moisson.json` donnent leurs images en CC0 ou domaine public, et aucune image des expositions
  n'est « non commerciale » ; celles en CC BY et CC BY-SA sont créditées.
- [ ] Le photographe et la licence d'une image de Wikimedia Commons, sur la page de l'œuvre dans l'application
  (environ 2 300 photos de sculptures et d'objets) : écrit et testé, ainsi que dans l'explorateur du
  site ; à voir sur un iPhone.
- [ ] Europeana : remplacer la clé publique d'essai (`outils/monde/sources.json`) par une clé de projet, gratuite,
  à demander par le titulaire.
- [ ] Musées de Paris : leur API demande une clé gratuite (vérifié le 27 décembre 2026) ; bloqué sans elle.
- [x] Louvre : son site exclut les robots de ses images, donc rien n'y est récolté ; l'application garde
  les œuvres du Louvre venues de Wikimedia Commons (27 décembre 2026).
- [x] Quatre collections en données ouvertes CC0 (`outils/listes_ouvertes.py`), publiées le 27 décembre 2026 :
  art asiatique (4 690 œuvres) et art africain (109) du Smithsonian, Cooper Hewitt (19 509 choisies sur
  52 200), Walters (19 271 manuscrits et objets, sans ses tableaux déjà venus de Wikidata).
- [x] Smithsonian, deux musées de plus par ses données ouvertes CC0 : National Portrait Gallery, 13 232
  photographies, estampes, silhouettes et portraits (sans les tableaux déjà venus de Wikidata), et Hirshhorn,
  389 œuvres (Eakins, Eilshemius…). Mesuré avec le code de l'application sur les vraies fiches (27 décembre
  2026) ; à l'écran une fois la liste publiée et `moisson.json` sur `master`. Au passage, les dates de vie
  avec jour et mois (« 27 Mar 1879 - 25 Mar 1973 ») sont lues, et une personne dont la mort n'est pas
  connue n'est gardée que pour une œuvre d'avant 1876.
- [x] Galerie nationale de Finlande, par son catalogue ouvert CC0 : 11 552 dessins, estampes et peintures de
  1 208 artistes (Edelfelt, Simberg, Gallen-Kallela…), sans les pages de carnets, les lettres ni ce qui venait
  déjà de Wikidata. Mesuré avec le code de l'application ; liste publiée le 27 décembre 2026.
- [x] 47 musées de plus par Wikidata (Munich, Tate, British Museum, Taipei, Tokyo, São Paulo,
  Wellington…) : 53 573 œuvres mesurées, 27 décembre 2026. En tout, environ 375 000 œuvres de 81
  musées, sans compter le SMK.
- [x] 55 musées de plus par Wikidata (Pékin, Shanghai, Buenos Aires, São Paulo, Rio, La Havane, Erevan,
  Écosse, pays de Galles, Gand, Dresde, Versailles, Petit Palais, Bratislava…) : 54 listes publiées,
  82 286 œuvres (27 décembre 2026) ; le Museu Paulista est redemandé chaque semaine.
- [x] Afrique, Inde, Corée, Iran, Turquie, Amérique ancienne : trois listes du Met par ses données ouvertes CC0
  (`outils/liste_met.py`, `.github/workflows/met.yml`) : islam 12 371 œuvres, Asie 19 996 (choisies sur
  25 887, le Japon et la Chine en dernier), Afrique, Océanie et Amériques 6 039 ; 1 022 artistes. Iran 5 347,
  Égypte 3 208, Inde 1 011, Turquie 529, Corée 363. Choix mesuré sur le catalogue entier, 600 images essayées,
  toutes trouvées (27 décembre 2026) ; publiées en entier
  le 28 : 38 386 œuvres.
- [x] Le Getty (Los Angeles) par ses données liées CC0 : 85 657 œuvres libres, 60 000 au plus dans l'application
  (photographies, manuscrits, dessins, antiquités ; 758 avant). La National Gallery of Art (Washington) par
  son catalogue CC0 : 10 404 estampes, photographies et dessins que Wikidata ne connaît pas (28 décembre
  2026).
- [x] La New York Public Library, par son catalogue CC0 : 19 675 estampes, planches d'histoire naturelle, photographies,
  manuscrits peints et cartes, signées (Goya, Whistler, Audubon, Redouté, Anna Atkins, David Roberts). Les menus,
  les vues stéréoscopiques, les papiers et les œuvres sans auteur nommé sont laissés. Une catégorie de plus :
  « Cartes et plans » (28 décembre 2026).
- [x] La Yale University Art Gallery, par ses données liées CC0 (29 décembre 2026) : 222 945 fiches lues, 59 903
  œuvres libres (estampes, orfèvrerie, textiles, antiques), récoltées par `yale.yml` en six heures, puis chaque
  semaine. 1 068 artistes de plus, 45 177 dans l'annuaire : orfèvres et graveurs américains surtout.
- [x] Le Smithsonian American Art Museum, par ses données ouvertes CC0 : 6 477 œuvres que Wikidata ne connaît pas,
  surtout des estampes, des dessins, des pastels et des photographies ; 107 artistes de plus, 44 037 dans l'annuaire (puis 44 109 après relecture des cas incertains)
  (28 décembre 2026).
- [x] Les musées à API ouverte (Chicago, Cleveland, Minneapolis, Wellcome, SMK) relevés chaque semaine par
  GitHub (`outils/listes_api.py`, `outils/monde/api.json`) : quelques fichiers au lieu de centaines de demandes
  par téléphone. Cleveland rendait une page vide à la 500e œuvre et la moisson s'y arrêtait : 41 906
  œuvres au lieu de 4 257. Le SMK : 39 550 œuvres.
- [x] Les titres absents en anglais (1 658 des 1 877 œuvres du Petit Palais, 1 448 à Tallinn, 1 007 à
  Bratislava…) : ceux de Wikidata dans une autre langue, le français d'abord, sinon le nom de la photo sur
  Commons (`nommer`, `outils/listes_wikidata.py`). Essayé sur 500 œuvres : toutes ont un titre.
- [x] Annuaire et noms des artistes (`outils/noms_artistes.py`, d'après les listes Wikidata) : 2 166 formes
  d'un nom réunies avec l'artiste de l'annuaire (« J. M. W. Turner » et William Turner, « Ilya Repin » et
  Ilia Répine), soit 23 818 œuvres mieux rangées, et 938 artistes nouveaux (27 décembre 2026).
  Repassé sur 101 musées : 349 formes et 152 artistes de plus, 31 909 artistes dans l'annuaire.
- [x] Les cas laissés de côté, relus : réglés le 27 décembre 2026. 193 formes réunies (2 945
  œuvres : Claude Lorrain et Claude Gellée, Jan Gossaert et Jan Mabuse…) et 318 artistes ajoutés
  (1 478 œuvres : Olga Boznańska, Hiram Powers…) ; 33 085 artistes dans l'annuaire.
- [x] Les artistes du Met, de Finlande et du Smithsonian (27 décembre 2026) : 288 formes réunies et 805 artistes
  ajoutés (William Bache, Carle van Loo, Gustav Vigeland…) ; 33 890 artistes dans l'annuaire.
- [x] Repassé sur le Rijksmuseum et le Met complets (28 décembre 2026) : un parent ou un homonyme (autre prénom,
  autres dates) n'écarte plus un artiste ; 1 356 de plus (Anna Atkins, Francis Frith, William Henry Fox
  Talbot, Samuel Bourne…), 41 223 dans l'annuaire.
- [x] Les artistes du Getty, de Cleveland, de Minneapolis et de Chicago (28 décembre 2026) : 1 208 formes réunies
  (11 112 œuvres) et 2 202 artistes ajoutés (Julia Margaret Cameron, Felice Beato, Charles Marville…), 43 425
  dans l'annuaire. Les métiers (« Silversmith: ») sont retirés des noms, dans l'application aussi.
- [x] Ceux de la New York Public Library, de la Wellcome et du SMK (28 décembre 2026) : 505 artistes de plus,
  43 930 dans l'annuaire. « Unknown », « Ubekendt dansk », « Unidentified artist, Italy » ne passent plus pour des
  artistes : 3 300 œuvres sous « Artiste inconnu », leur origine gardée.
- [ ] Environ 670 cas incertains restent à relire, de une ou deux œuvres le plus souvent (`python3 outils/noms_artistes.py <listes> --essai` les montre, avec les artistes à comparer) ; 260 de plus réglés le 29 décembre 2026, 45 383 artistes dans l'annuaire.

## 2. L'application

- [x] Le direct, visible (vu sur l'iPhone simulé le 28 décembre 2026) : un bandeau sur Expositions, Musées, Explorer, Collections et Réglages (« En direct ·
  +5 000 œuvres », puis l'heure de la dernière visite), les compteurs qui défilent, « Elles viennent
  d'arriver ». Application ouverte, les empreintes des listes sont relues toutes les cinq minutes. Données
  testées sous Linux (27 décembre 2026) ; l'affichage reste à compiler sur le Mac et à voir sur un iPhone.
- [x] Toutes les sections suivent les œuvres qui arrivent (vu sur l'iPhone simulé le 28 décembre 2026 : Van Gogh et 655 œuvres du
  monde, Pastel 1 063, Architecture 12 408) : thèmes, techniques, siècles, musées, expositions,
  jeu et œuvre au hasard. Mesuré sous Linux avec 558 284 œuvres (28 décembre 2026) : 290 000 ont au moins un
  thème, 388 000 une technique ; 1,3 s de plus pour l'index, 7,5 s à part pour les expositions. Reste à voir
  sur un iPhone.
- [x] L'aile des œuvres liées dans la galerie 3D : l'application la compose avec les œuvres récoltées des
  artistes de l'exposition, et sert leurs vignettes ; « Sa page » ouvre la fiche dans l'application.
  Vérifié sous Linux avec les vraies œuvres (27 décembre 2026) ; à revoir sur un iPad.
- [x] L'aile des expositions sans artiste connu (Antiquité, Byzance, robes, armures…), d'après les
  conditions de `outils/monde/liens_expositions.json` : 52 expositions sur 53 avaient une aile, mesuré sur
  310 587 œuvres ; au plus 2,8 s de calcul, hors du fil d'affichage (27 décembre 2026).
- [x] L'aile de « Trésors de la Terre » : les musées d'art n'ont pas de minéraux bruts, mais des pierres
  gravées, des coupes de nautile et du cristal de roche (339 œuvres, au plus 240 accrochées).
- [x] Les œuvres paraissent au fil de leur arrivée : l'écran suit toutes les trente secondes, une liste pas
  encore publiée est redemandée à l'ouverture suivante sans retenir les autres musées, et les listes de
  Wikidata sont relues chaque semaine (27 décembre 2026).
- [x] Rien n'est retéléchargé sans raison (`WorkCache.swift`) : images, fiches et catalogues d'artistes restent
  sur l'appareil d'une visite à l'autre (1 Go au plus) et servent hors connexion ; une liste n'est
  redemandée que si son empreinte a changé (`etat.json`). Mesuré avec 210 322 œuvres : 8 Ko à l'ouverture
  au lieu de 48 Mo (27 décembre 2026).
- [x] Les expositions éphémères de la semaine, composées dans l'application, sans réseau : deux musées, un
  artiste et un genre, douze œuvres chacun, du lundi au dimanche (0,09 s de calcul sur 310 587 œuvres,
  27 décembre 2026) ; à revoir sur un iPad.
- [x] La mémoire : 310 587 œuvres relues et indexées prennent 250 Mo au lieu de 355 (mesuré sous Linux,
  27 décembre 2026) : champs rares à part, adresses d'images abrégées, noms partagés, texte de recherche
  bout à bout. Une recherche prend 16 à 34 ms, avec les mêmes résultats. Avec les listes du même jour :
  419 109 œuvres, 337 Mo ; avec le Met, la Finlande et le Smithsonian : 482 640 œuvres, 373 Mo ; avec le
  Rijksmuseum : 542 429 œuvres, 411 Mo.
- [x] La note de chaque œuvre (582) et ses thèmes (1 256 mots) en allemand, italien et portugais (29 décembre
  2026).
- [ ] Les longues notices en allemand, italien et portugais : elles y sont encore en anglais (environ 3 millions de
  signes par langue).
- [x] Les 44 catégories des collections et quatre textes des fiches (« né en »…) sont traduits en allemand, italien
  et portugais : ils s'affichaient en anglais. Un test le vérifie (28 décembre 2026).
- [x] L'index se calcule par tranches sur tous les cœurs (28 décembre 2026) : 733 455 œuvres en 5,1 s au lieu de
  10,2 sur quatre cœurs, sous Linux, même résultat.
- [x] Les œuvres rangées bout à bout dans un fichier que le système lit à la demande (`WorkList.swift`, 27 décembre
  2026) : 542 429 œuvres prennent 55 Mo au lieu de 382, et 292 Mo au plus au lieu de 829 pendant que l'index
  est refait (mesuré sous Linux, mêmes résultats). À voir encore sur un vrai iPhone ; le plafond du Rijksmuseum
  peut alors monter.

## 3. ARTEON 2.0 (Rust, wgpu ; Web, iOS, VR)

Le moteur actuel (`src/`, un seul crate) reste en service et sert de référence. Un crate n'est
créé que lorsqu'il a un premier usage réel, dans cet ordre :

| Ordre | Crate | Rôle | Dépend de |
|---|---|---|---|
| 1 | `arteon-core` | identifiants stables, œuvres, artistes, expositions, sources et licences | — |
| 2 | `arteon-catalogue` | catalogue versionné, lecture des `exposition.toml` actuels | core |
| 3 | `arteon-scene` | salles, murs, accrochage, parcours, collisions, sans affichage | core |
| 4 | `arteon-render` | rendu wgpu et shaders WGSL | scene |
| 5 | `arteon-web` | le client Web (WebAssembly) | render, catalogue |
| 6 | `arteon-ios` | le pont vers SwiftUI | render, catalogue |
| 7 | `arteon-xr` | la réalité virtuelle | render |

- [x] Audit : ce que fait chaque fichier de `src/` et le crate qui le recevra
  (`documentation/architecture.md`), 27 décembre 2026.
- [x] Transformer le dépôt en espace de travail Cargo, sans déplacer le moteur actuel (27 décembre 2026 :
  45 tests passent, le site et sa version navigateur compilent).
- [x] `arteon-core` : les types et leurs tests : les langues, les années, la règle du domaine public, les murs, les
  portes et les salles, utilisés par le site. Les expositions qui possèdent leurs données sont `File`
  (`arteon-catalogue`) et `Musee` (`arteon-scene`), que lisent les trois plateformes ; les types figés du site
  (`src/artworks.rs`) ne servent plus qu'à l'ancienne galerie et resteront avec elle (29 décembre 2026).
- [x] `arteon-catalogue`, la lecture : les expositions, leurs cinq traductions et le plan de leurs salles,
  lus par ce crate dans `build.rs` ; les 409 fichiers produits pour le site sont restés identiques, octet
  pour octet (27 décembre 2026).
- [x] Le site se reconstruit entièrement en moins d'une minute sur quatre cœurs : chaque mosaïque n'est plus
  calculée qu'une fois pour les six langues, et tous les cœurs travaillent (27 décembre 2026).
- [x] `arteon-catalogue`, l'accrochage : la place de chaque tableau et de chaque sculpture, et toutes les
  vérifications (murs, portes, plafond, crédits, pages, artistes), avec leurs tests ; les fichiers des expositions
  sont toujours identiques, octet pour octet (27 décembre 2026).
- [x] `arteon-catalogue`, le catalogue : `catalogue.json` écrit d'après les fichiers, sans rien compiler ; un test
  du site vérifie qu'il est identique, octet pour octet, dans les six langues (27 décembre 2026).
- [x] `arteon-catalogue`, le catalogue publié : il mesure lui-même les images et les modèles, et écrit
  `catalogue.json` à la compilation du site, dans les six langues ; identique, octet pour octet, à celui de
  `src/catalogue.rs`, qui est retiré (28 décembre 2026).
- [x] `arteon-scene`, le bâtiment : murs percés de portes, sols, plafonds, lampes, bancs, obstacles, passages
  et chemins ; utilisé par le site, identique à l'ancien calcul sur les 273 salles (27 décembre 2026).
- [x] `arteon-scene`, la visite : le parcours guidé, la marche libre et l'œuvre visée ; utilisés par le site,
  identiques à l'ancien calcul sur 10 260 instants, trois formes d'écran (27 décembre 2026).
- [x] `arteon-scene`, l'aile ajoutée pendant la visite (27 décembre 2026) : le site s'en sert (399 ailes comparées,
  identiques à l'ancien calcul), et `Musee::agrandir` l'offre au nouveau moteur.
- [x] `arteon-scene`, la suite : la place d'une œuvre (`place.rs`). Les mêmes règles à la publication et dans
  l'éditeur, qui refuse maintenant aussi deux sculptures trop proches (28 décembre 2026).
- [x] `arteon-render`, le premier rendu : une exposition entière avec wgpu et des shaders WGSL (murs, parquet,
  lampes, cadres, cartels, tableaux dans leurs vraies couleurs), dessinée hors écran ; un test place chaque
  tableau et vérifie sa couleur (27 décembre 2026). `cargo run -p arteon-render --example capture`.
- [x] `arteon-web`, l'essai : la même exposition dans une page du navigateur, en WebGPU ou sinon en WebGL 2,
  visite guidée et visite libre (27 décembre 2026). Vu dans Chromium avec les deux. `outils/alpha.sh <dossier>`
  écrit la page ; elle n'est pas publiée. Le moteur pèse 2,4 Mo, 0,9 Mo compressé.
- [x] `arteon-render`, les sculptures (27 décembre 2026) : la lecture des modèles 3D est dans
  `arteon-catalogue`, chaque sculpture arrive après l'ouverture du musée et prend sa place.
- [x] `arteon-render`, les cartels (27 décembre 2026) : la page dessine le texte et donne l'image au moteur, qui
  n'a besoin d'aucune police.
- [x] `arteon-render`, la comparaison avec le moteur actuel (28 décembre 2026) : Van Gogh dans Chromium, 1 000 × 640,
  rendu par le processeur. Mêmes places, mêmes cadres ; le nouveau écrit les cartels et garde mieux les couleurs des
  tableaux. À télécharger : 2,7 Mo compressés au lieu de 5,3 ; première image en 0,4 s au lieu de 0,9 ; 30 appels
  de dessin au lieu de 131. La cadence, d'abord trois fois plus basse, est maintenant la même (6 images par seconde) :
  les murs ne lisent plus d'image, les toiles ne calculent plus de reflet, et ce qui est devant se dessine d'abord.
  Les images n'ont pas changé. Reste à mesurer sur un vrai iPhone (ci-dessous).
- [x] `arteon-ios`, le pont (27 décembre 2026) : les fonctions C d'`include/arteon.h`, que Swift appellera ; la
  visite elle-même (`arteon_render::Visite`) est la même que dans le navigateur. Compilé pour iOS à chaque
  push ; pas encore essayé sur un iPhone.
- [x] L'écran SwiftUI du nouveau moteur (`EngineView.swift`, 27 décembre 2026) : visite guidée et libre, cartels,
  fiche de l'œuvre ; vu sur l'iPhone simulé (Van Gogh, Smithsonian), derrière un bouton d'essai. La
  bibliothèque est bâtie sous Linux (`outils/moteur_ios.sh`) ; celle du simulateur contourne un défaut de
  `wgpu` 31.0.1, à retirer avec la prochaine version.
- [x] L'aile des collections du monde dans le nouveau moteur de l'application (28 décembre 2026) : jusqu'à 24 œuvres
  reçues des musées, accrochées pendant la visite ; vue sur l'iPhone simulé (Van Gogh, estampes japonaises).
- [x] Le nouveau moteur est la galerie 3D de l'application (29 décembre 2026, décidé par le titulaire) : pour les
  57 expositions et leurs 582 œuvres, avec le plan (où l'on est), la liste des œuvres et l'ouverture devant une
  œuvre. La galerie du site reste dans le menu, pour l'éditeur du musée et si le moteur ne démarre pas.
- [x] Le plan, la liste des œuvres et l'ouverture devant une œuvre dans la page web du nouveau moteur, pour les 57
  expositions (29 décembre 2026) : vu dans Chromium, sur ordinateur et sur téléphone.
- [x] Les six langues et les notices dans la page web du nouveau moteur (29 décembre 2026) : elle suit la langue du
  navigateur, ou `&langue=en` ; vue en allemand et en anglais.
- [x] L'aile des collections du monde dans la page web du nouveau moteur (29 décembre 2026) : 24 œuvres, ou
  `&oeuvres=0` à `120`, d'après `monde/donnees/expo-<exposition>.json` ; essayée avec une liste d'essai.
- [x] Le nouveau moteur est la galerie 3D du site (29 décembre 2026) : à `/<exposition>/galerie`, dans les six
  langues ; l'ancienne, avec l'éditeur, est à `/<exposition>/editeur`. Sans le dossier `visite`
  (`outils/visite.sh --site visite`), le site garde l'ancienne.
- [x] Le site est publié sur GitHub Pages par `site.yml` (29 décembre 2026).
- [x] La réalité virtuelle (WebXR, 29 décembre 2026) : la page web montre un bouton « Réalité virtuelle » si un
  casque est là. Le moteur dessine les deux yeux d'un coup ; on marche au manche gauche, on tourne au droit, et
  la gâchette mène d'une œuvre à l'autre. Essayée avec un casque simulé (Quest 3, iwer), pas encore avec un vrai.
- [x] Alpha : une exposition, trois plateformes (application, web, casque), un seul moteur (29 décembre 2026).
- [ ] La visite dans un vrai casque : le confort et la cadence.
- [x] Flutter est retiré (28 décembre 2026, décidé par le titulaire) : aucun contenu ni écran n'existait que là.
  ARTEON n'a plus d'application Android ; le site y reste accessible. Le dossier est dans l'historique Git,
  jusqu'au commit `0e451a8`.

- [x] L'atlas du monde, dans Explorer (29 décembre 2026) : les 154 musées sur une carte, dans leurs 104 villes
  (coordonnées de GeoNames) ; toucher une ville montre ses musées, puis leurs œuvres.

- [x] Mon musée (29 décembre 2026) : les favoris du visiteur, accrochés dans des salles bâties pour eux par le
  nouveau moteur (soixante au plus) ; un bouton des Favoris l'ouvre.

- [x] La visite commentée (29 décembre 2026) : dans la galerie 3D, la voix de l'appareil lit le cartel, la note et
  l'anecdote de chaque œuvre, et la visite attend qu'elle ait fini avant de repartir.

- [x] Le site se met à jour seul, comme l'application (29 décembre 2026) : la page `/collections` lit les listes de la
  branche `listes` dans le navigateur (899 299 œuvres libres de 153 musées), les garde, et ne redemande que celles qui
  ont changé ; le nombre d'œuvres de l'accueil monte de même (`public/direct/`).

- [x] L'accueil vivant (29 décembre 2026) : d'autres tableaux à chaque ouverture, qui se retournent l'un après l'autre ;
  un fil d'œuvres qui arrivent des musées ; des chiffres qui montent. Artistes, thèmes, techniques et siècles se
  comptent en direct dans `/collections` (69 163 artistes).
- [x] Le site entier se republie chaque jour et dès que les listes sont refaites, avec les expositions de la semaine ;
  une page ouverte passe d'elle-même à la nouvelle version (`public/direct/version.js`).
- [x] L'application au niveau du site (29 décembre 2026) : le même accueil vivant (`ios/ARTEON.swiftpm/Alive.swift`), et
  les listes lues plusieurs à la fois, chaque œuvre six fois plus vite. Mesuré sous Linux, réseau simulé : 521 734
  œuvres en 16 s au lieu de 137 ; relues à l'ouverture en 2 s au lieu de 7. À voir sur un vrai iPhone.

Ensuite : Studio, chronologie du monde, communauté, éducation et conservation.
