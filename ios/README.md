# ARTEON pour iPad et iPhone, en Swift

L'application native d'ARTEON, écrite entièrement en **Swift 6** et **SwiftUI**. **Elle est son
propre serveur** : aucun service d'ARTEON n'est nécessaire.

- **Le musée est embarqué** (environ 180 Mo) : les catalogues dans les six langues, les images,
  les galeries 3D, l'annuaire des artistes et les sujets. L'application les sert elle-même, à
  l'adresse `arteon://musee/…` ([`LocalServer.swift`](ARTEON.swiftpm/LocalServer.swift)) : il
  s'ouvre sans Internet.
- **Les œuvres du monde arrivent par Internet, directement des musées**
  ([`Harvest.swift`](ARTEON.swiftpm/Harvest.swift)) : 154 collections
  dont le Louvre, Orsay, le Rijksmuseum, le Prado, la National Gallery de Londres, l'Ermitage, le
  Met, Chicago, Cleveland et Yale (par leur API ouverte, ou par les listes que GitHub tire de
  Wikidata chaque semaine, branche `listes` ; les images viennent alors de Wikimedia Commons).
  Leur liste est gardée sur l'appareil, reprend où
  elle en était après une interruption et se refait chaque mois ; les images et les fiches
  viennent du musée quand on les regarde.
- **Toutes les œuvres d'un artiste ou d'un sujet** sont demandées en direct aux musées et à
  Wikidata ([`Api.swift`](ARTEON.swiftpm/Api.swift)), et s'affichent à mesure qu'ils répondent.
- **Un musée de plus = une entrée, sans code**, dans
  [`outils/monde/moisson.json`](../outils/monde/moisson.json) (les collections) ou
  [`sources.json`](../outils/monde/sources.json) (la recherche par artiste). L'application relit
  ces listes toutes les trois heures dans le dépôt public (branche `master`) : l'ajout arrive sans la réinstaller.

## Ce qu'elle fait

- **Musée** : quatre tableaux au hasard qui se retournent, un fil d'œuvres qui arrivent des musées, l'œuvre du jour, « reprendre la visite » (les dernières œuvres vues), les
  expositions filtrées par style ou « en ce moment ».
- **Exposition** : sa couverture, son bâtiment, ses salles et leurs œuvres, ses artistes ;
  la **visite en 3D**, le **diaporama** et l'**introduction lue à voix haute**.
- **Œuvre** : sur iPad à l'horizontale, l'image à gauche et la notice complète à droite (ce
  que l'on voit, ce qu'elle évoque, son histoire, la manière, les détails, les thèmes,
  l'anecdote, l'artiste, la reproduction et sa licence) ; l'**audioguide** (une voix
  de l'appareil, dans la langue de l'application, lit le cartel et la notice), les autres œuvres du même artiste,
  le **partage** (l'image et son cartel), favori, précédente et suivante, image en grand
  (pincer, glisser, toucher deux fois).
- **Musées** : les vrais musées dont ARTEON reproduit les bâtiments (Orsay, le Prado, le
  Rijksmuseum, le Guggenheim, le British Museum, la Tate Modern…), pays par pays, chacun
  avec son histoire, ce qu'ARTEON lui emprunte, son **plan interactif** dessiné en natif
  (les salles à la couleur de leurs murs, les portes, chaque tableau le long de son mur,
  les socles, l'entrée : toucher une salle montre ses œuvres) et l'entrée en 3D. Et un
  musée **original**, le **Grand Musée ARTEON** : un bâtiment imaginaire où toutes les
  expositions sont des pavillons, en six ailes qui suivent le temps.
- **Collections du monde** : des centaines de milliers d'œuvres du domaine public, venues
  directement des collections ouvertes des musées (voir plus haut), par musée, par catégorie, par
  siècle ; dans la recherche, les favoris et les pages d'artistes.
- **Galerie 3D** : le moteur d'ARTEON 2.0 (Rust et Metal, `crates/arteon-ios`, `EngineView.swift`) :
  visite guidée ou libre, plan, liste des œuvres, notices, aile des collections du monde,
  ouverte devant l'œuvre choisie. La galerie du site (WebGL 2, servie par l'application à
  l'adresse `arteon://musee/…`) reste dans son menu, avec l'éditeur du musée ; elle la
  remplace dans Swift Playgrounds, où la bibliothèque du moteur n'est pas.
- **Mon musée** : les favoris, accrochés en 3D dans un musée bâti pour eux.
- **Artistes** : les quelque 400 artistes, ateliers et cultures de A à Z (index sur le
  côté), chacun avec sa biographie à lire ou à écouter, toutes ses œuvres et ses
  expositions.
- **Explorer** : l'**atlas** (les musées du monde sur une carte, ville par ville), la **chronologie** (siècle par siècle, des météorites au street art), les
  **styles et genres** (près de 190 mouvements, genres, techniques et sujets : pour chacun,
  ses œuvres libres de droits dans les musées du monde, les plus connues d'abord, en
  mosaïque puis en grand ; `StylesView.swift` : la liste est embarquée, les œuvres viennent de
  Wikidata), les **thèmes** (la nuit, la mer, le portrait…), les **musées du monde** où
  voir les œuvres en vrai, les **techniques**, une œuvre au hasard, et le jeu
  **« Qui l'a fait ? »** (une œuvre, quatre artistes de la même époque, une série et un record).
  Chaque section grandit avec les œuvres qui arrivent des musées (`Sections.swift`) : les mots
  de `outils/monde/sections.json` (écrits par `outils/sections.py`) rangent chaque œuvre par thème
  et par technique ; les expositions montrent aussi les œuvres du monde qui s'y rattachent.
- **Favoris** et **œuvres vues**, avec diaporama ; **recherche** dans tout le musée (œuvres,
  artistes, expositions, thèmes), sans tenir compte des accents, mot par mot
  (« monet nuit »).
- **Réglages** : les œuvres récupérées et leur place sur l'appareil, la vitesse de la voix, l'effacement des favoris et de l'historique, les crédits.
- Le style d'iOS 26 : onglets en barre latérale sur iPad (`TabView` `.sidebarAdaptable`),
  Liquid Glass, mode sombre, Dynamic Type, VoiceOver.
- **En français, en anglais et en espagnol**, comme le site : voir « Les langues » plus bas.

## Les langues

L'application parle la langue de l'appareil (ou celle choisie pour ARTEON dans
*Réglages → ARTEON → Langue*) : le français (la langue d'origine), l'anglais ou l'espagnol ;
toute autre langue donne le français.
[`Language.swift`](ARTEON.swiftpm/Language.swift) :

- `AppLanguage.current` (`fr`, `en`, `es`), tirée de `Locale.preferredLanguages` au lancement ;
- le catalogue de la langue : `catalogue.json`, `en/catalogue.json` ou `es/catalogue.json`
  (les titres, notices et biographies y sont déjà traduits) ;
- les **pages** du musée dans la langue (`Site.page`) : la galerie
  3D (`en/van-gogh/galerie/`) ; les **fichiers** (images, `donnees/`, `monde/`) gardent
  leur chemin commun (`Site.url`) ;
- les textes de l'interface écrits dans les trois langues côte à côte, comme le `t()` du
  site : `L("Favoris", "Favourites", "Favoritos")`, `worksCount(n)` (« 1 œuvre »,
  « 12 works »). Rien à empaqueter (ni catalogue de chaînes, ni `.lproj`) : le même code se
  compile avec Xcode, avec Swift Playgrounds et sous Linux. Les langues sont déclarées à iOS
  par `CFBundleLocalizations` ([`project.yml`](project.yml)) ;
- l'audioguide prend une voix de la langue (fr-FR, en-GB, es-ES, ou celle de la région de
  l'appareil) ; les catégories des collections du monde, écrites en français dans les
  données, sont traduites à l'affichage.

## Le musée embarqué

`ARTEON.swiftpm/Musee/` reçoit le site exporté, réduit à ce que lit l'application :

| Fichier | Contenu |
|---|---|
| `catalogue.json`, `en/catalogue.json`… | les expositions, les œuvres, les notices, les artistes (`crates/arteon-catalogue`) |
| `tableaux/` | les images des œuvres |
| `donnees/` | les mosaïques et sculptures des galeries 3D, et leurs textes |
| `pkg/`, `style.css` | les îlots 3D en WebAssembly |
| `<exposition>/galerie/`, `en/<exposition>/galerie/`… | la page de chaque galerie 3D |
| `monde/` | l'annuaire des artistes, les sujets, les musées à interroger |

Il n'est pas versionné (les images sont déjà dans `public/tableaux/`) :
[`preparer-musee.sh`](preparer-musee.sh) le remplit, et le workflow
[`musee.yml`](../.github/workflows/musee.yml) le fait avant chaque compilation. **Sans lui,
l'application ne s'ouvre pas** : elle le dit à l'écran. Une nouvelle exposition arrive avec une
nouvelle version de l'application.

## Versions

- **Xcode 27.2** et le **SDK iOS 27.2**, sur l'image `xcode-27` de GitHub Actions
  (macOS 27) ; **Swift 6.4**, en mode de langage Swift 6 (concurrence stricte).
- L'application demande **iOS / iPadOS 26** ou plus récent (Liquid Glass, onglets
  adaptatifs, index des listes).
- XcodeGen 2.46.0 génère le projet Xcode ; les tests sont écrits avec Swift Testing.

## L'ouvrir sur l'iPad, sans Mac et sans compte payant : Swift Playgrounds

`ARTEON.swiftpm` est un *App Playground* : l'app **Swift Playgrounds** (gratuite, App Store)
le compile et le lance sur l'iPad.

1. Sur l'iPad, télécharger **ARTEON.swiftpm.zip** de la release
   [« ipad »](https://github.com/maxlestage/ARTEON/releases/tag/ipad) (refaite à chaque
   push sur `master`), ou l'artefact **ARTEON-swift-playgrounds** du dernier run de
   **Actions → Application iOS (Swift)**. Les deux contiennent le musée embarqué (le
   « Download ZIP » du dépôt, lui, ne l'a pas).
2. Dans l'app Fichiers, toucher le zip pour l'ouvrir, puis toucher **ARTEON.swiftpm** :
   Swift Playgrounds l'ouvre.
3. Toucher ▶ : ARTEON se lance.

## Sur l'iPhone

L'application est la même sur iPhone (onglets en bas ; les artistes sont dans Explorer, la
barre n'ayant que cinq places). Swift Playgrounds n'existe pas sur iPhone : il faut
**TestFlight** (ci-dessous), ou un Mac avec Xcode et un compte Apple gratuit (brancher
l'iPhone, choisir son équipe dans *Signing & Capabilities*, ▶ ; l'application doit alors
être réinstallée tous les 7 jours).

## L'installer comme une vraie app : TestFlight

Avec un compte Apple Developer (99 € par an), le workflow
[`ios.yml`](../.github/workflows/ios.yml) signe l'application (musée compris) sur un Mac de
GitHub et l'envoie sur TestFlight ; les étapes, toutes faisables depuis un téléphone, sont
en tête du fichier. L'app TestFlight l'installe ensuite sur l'iPhone comme sur l'iPad (le
même achat de l'application, les deux appareils), avec chaque nouvelle version.

## Développer (sur un Mac)

```sh
ios/preparer-musee.sh        # le musée embarqué (Rust, wasm32, wasm-bindgen : voir le README)
cd ios
brew install xcodegen        # ou la version 2.46.0 de github.com/yonaskolb/XcodeGen
xcodegen generate            # ARTEON.xcodeproj
open ARTEON.xcodeproj        # ou : open ARTEON.swiftpm (le même code)
```

Arguments de lancement : `-musee <dossier>` (un autre musée embarqué), `-ouvrir van-gogh`, `-ouvrir van-gogh/tournesols`,
`-ouvrir 3d:van-gogh`, `-ouvrir chronologie`, `-ouvrir jeu`, `-ouvrir musee:Rijksmuseum`,
`-ouvrir grand-musee`, `-ouvrir collections`, `-ouvrir collection:met`, `-onglet musees`,
`-onglet artistes`. Une autre langue : `-AppleLanguages "(en)"`, `-AppleLanguages "(es)"`.

## Tests

Le modèle (`Models.swift`, `Library.swift`, `LocalServer.swift`, `Harvest.swift`…) n'utilise que
Foundation : `swift test` dans `ios/` le teste sous Linux comme sur un Mac
([`Package.swift`](Package.swift)), et vérifie le vrai musée embarqué quand il a été
préparé (chaque œuvre a son image, chaque exposition sa galerie, les dates se lisent, le
jeu tire de bonnes questions). Sur GitHub, un push sur une branche ne lance que ces tests, sous
Linux ; le Mac compile et envoie sur TestFlight depuis la branche par défaut. Les mêmes tests et les
captures d'écran sur le simulateur : Actions → Application iOS (Swift) → Run workflow → « simulateur ».
