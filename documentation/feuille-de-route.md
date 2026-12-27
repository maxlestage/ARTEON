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

- [ ] Moins dépendre de Wikidata : 78 musées passent par son service de requêtes, en panne et limité à une
  requête par minute le 27 décembre 2026. Préparer ces listes une fois par semaine dans GitHub Actions et
  les publier en fichiers statiques (ou les embarquer) : l'application les lirait d'un coup, et les
  musées resteraient la source des images.
- [ ] Images des sujets : `python3 outils/sujets_wikidata.py --images` (à relancer quand Wikidata va mieux).
- [x] SMK (Copenhague) : la moisson marche dans l'application, sur le simulateur de la CI : déjà 18 208
  œuvres quand la capture a été prise (27 décembre 2026).
- [x] Smithsonian American Art Museum : les 10 lots aboutissent (5 375 œuvres, 27 décembre 2026).
- [x] 28 musées d'Europe et des États-Unis par Wikidata : Louvre, Orsay, Rijksmuseum, Prado, National
  Gallery (Londres), Offices, Ermitage, Vienne, Yale… : environ 112 000 œuvres (27 décembre 2026).
- [x] Wellcome Collection (Londres), par son API ouverte : 21 730 peintures, dessins et estampes d'avant
  1931, moisson complète mesurée (27 décembre 2026).
- [ ] Rijksmuseum : son API ouverte compte 391 867 estampes, 49 155 dessins et 122 702 photographies avec
  image, mais la recherche ne donne que des identifiants et la moisson (OAI-PMH) répond en XML, par
  petites pages. Trop pour un téléphone : trouver un choix raisonnable, et lire le XML.
- [ ] Musées de Paris (Petit Palais, Carnavalet…) et Louvre : même recherche dans leurs données ouvertes.
- [x] 47 musées de plus par Wikidata (Munich, Tate, British Museum, Taipei, Tokyo, São Paulo,
  Wellington…) : 53 573 œuvres mesurées, 27 décembre 2026. En tout, environ 375 000 œuvres de 81
  musées, sans compter le SMK.
- [ ] Afrique, Inde, Chine, Corée, Amérique latine : chercher les fonds ouverts, avec une image libre.
- [ ] Annuaire des artistes : ajouter ceux que les nouvelles collections apportent.
- [ ] Les artistes dont le nom varie d'un musée à l'autre : compléter `outils/monde/alias.json`.

## 2. L'application

- [ ] L'aile des œuvres liées dans la galerie 3D (`monde/donnees/expo-….json`) : l'application
  la compose elle-même avec les œuvres récupérées.
- [ ] Les expositions éphémères de la semaine, composées dans l'application.
- [ ] La mémoire : 321 417 œuvres prennent 105 Mo sur le disque et 345 Mo de mémoire une fois relues
  (mesuré sous Linux) ; mesurer sur un vrai iPad, puis réduire si besoin.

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

- [ ] Audit : ce que fait chaque fichier de `src/` et le crate qui le recevra
  (`documentation/architecture.md`).
- [ ] Transformer le dépôt en espace de travail Cargo, sans déplacer le moteur actuel.
- [ ] `arteon-core` : les types et leurs tests.
- [ ] `arteon-catalogue` : lire toutes les expositions de `expositions/` et comparer le résultat
  au catalogue actuel.
- [ ] `arteon-scene` : la salle d'une exposition, comparée à `src/gallery.rs`.
- [ ] `arteon-render` : une salle et ses tableaux avec wgpu, dans le navigateur.
- [ ] Alpha : une exposition, trois plateformes, un seul moteur.
- [ ] Flutter : relever ce qui n'existe que dans `flutter/`, le reprendre, puis retirer le dossier.

Ensuite : Studio, atlas et chronologie du monde, communauté, éducation et conservation.
