# Le moteur actuel, et le crate qui recevra chaque fichier

Audit du 27 décembre 2026, première étape d'ARTEON 2.0 (voir `feuille-de-route.md`). Un seul crate :
21 fichiers et 12 922 lignes dans `src/`, 1 391 lignes dans `build.rs`, 43 tests. Rien n'est déplacé par
cet audit ; le moteur actuel reste en service et sert de référence.

## Fichier par fichier

| Fichier | Lignes | Tests | Ce qu'il fait | Destination |
|---|---:|---:|---|---|
| `artworks.rs` | 578 | 3 | les types : exposition, musée, œuvre, notice, crédit ; murs, portes et salles sont déjà dans `arteon-core` | `arteon-core` |
| `langue.rs` | 277 | 2 | les six langues, celle de la page en cours | la liste des langues : `arteon-core` ; les textes de l'interface : `arteon-web` |
| `build.rs` | 638 | — | réduit images et modèles, écrit du Rust ; lire les expositions et leurs traductions, placer les salles et accrocher les œuvres sont déjà dans `arteon-catalogue` | l'écriture : `arteon-catalogue`, quand il produira `catalogue.json` |
| `catalogue.rs` | 298 | 3 | `catalogue.json`, que lit l'application iOS ; `arteon-catalogue` écrit déjà le même | `arteon-catalogue`, quand il mesurera les images |
| `data.rs` | 103 | 0 | lit les mosaïques et les maillages (`donnees/*.bin`) | `arteon-catalogue` |
| `texts.rs` | 127 | 0 | lit les textes longs avec le JSON du navigateur | `arteon-catalogue`, avec un lecteur JSON commun |
| `museum.rs` | 76 | — | met en place la scène d'une exposition du site avec `arteon-scene` | fait |
| `tour.rs` | 152 | 4 | la visite guidée d'`arteon-scene`, cadrée dans la part de l'écran que l'interface laisse libre | fait |
| `aile.rs` | 483 | 2 | l'aile ajoutée pendant la visite | `arteon-scene` |
| `editor.rs` | 385 | 3 | déplacer une œuvre, réécrire le `.toml` | `arteon-scene` (contrôles), `arteon-catalogue` (réécriture) |
| `gallery.rs` | 1 539 | 5 | la scène 3D, sur le moteur de Paquets | marche, regard, œuvre visée : `arteon-scene` ; cadres, socles, lumières : `arteon-render` |
| `surfaces.rs` | 189 | 2 | plâtre et parquet calculés | `arteon-render` |
| `viewer.rs` | 854 | 0 | le navigateur : téléchargements, clavier, doigts, plein écran | `arteon-web` |
| `ui.rs` | 1 004 | 0 | barre de visite, cartel, minicarte (egui) | `arteon-web` |
| `lib.rs` | 165 | 0 | les îlots WebAssembly | `arteon-web` |
| `main.rs` | 2 601 | 0 | les pages du site | reste dans le site |
| `style.rs` | 562 | 0 | le style des pages | reste dans le site |
| `export.rs` | 354 | 6 | le site en fichiers statiques | reste dans le site |
| `api.rs` | 1 405 | 8 | les œuvres d'un artiste, demandées aux musées | reste dans le site ; la règle du domaine public va dans `arteon-core` |
| `embellir.rs` | 282 | 1 | les ajouts des collections aux pages | reste dans le site |
| `nuage.rs`, `relais.rs` | 419 | 2 | le stockage Nuage et son relais | restent dans le site |

## Ce qui facilite le passage

- `museum.rs`, `tour.rs`, `aile.rs`, `data.rs` et `editor.rs` n'utilisent ni le moteur 3D ni le
  navigateur : des nombres en entrée, des nombres en sortie.
- La géométrie est déjà en mètres, et `catalogue.json` donne déjà les plans à l'application iOS.

## Ce qui bloque, à régler dans cet ordre

1. **Tout est figé à la compilation.** Les types ne contiennent que des `&'static str` et des
   `&'static [T]`, écrits par `build.rs` : une exposition ne peut pas être chargée pendant l'exécution.
   `arteon-core` aura des types qui possèdent leurs données et se lisent avec `serde`.
2. **La langue est une variable cachée.** `Notice::sections` et `Exhibition::years` appellent
   `crate::langue`, réglée par fil d'exécution. Dans `arteon-core`, la langue sera un paramètre.
3. **Des mémoires globales.** `once_per_exhibition` reconnaît une exposition à l'adresse de ses
   données et ne rend jamais la mémoire ; `aile.rs` ne la rend pas non plus ; `tour::set_insets` règle les
   marges par une variable cachée. Dans `arteon-scene`, une valeur `Scene` gardera ces calculs.
4. ~~`build.rs` faisait quatre métiers~~ : lire, placer les salles et accrocher sont passés dans
   `arteon-catalogue`, avec leurs tests (27 décembre 2026) ; il ne lui reste que les images et les modèles.
5. **`viewer.rs`, `ui.rs` et `main.rs` n'ont pas de test** : 4 459 lignes. Ils passeront en dernier.

## Comment comparer sans rien casser

- `arteon-catalogue` lira les fichiers de `expositions/` et produira `catalogue.json` : il devra être
  égal à celui d'aujourd'hui, exposition par exposition.
- `arteon-scene` donnera, pour chaque exposition, les mêmes murs, obstacles, passages et arrêts que
  `museum.rs` et `tour.rs`.
- Le site n'utilisera un nouveau crate qu'une fois cette égalité vérifiée par un test.
