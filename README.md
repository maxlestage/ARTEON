# ARTEON

**Un musée virtuel en 3D, écrit uniquement en Rust.**

[![Déployer sur Heroku](https://www.herokucdn.com/deploy/button.svg)](https://heroku.com/deploy?template=https://github.com/maxlestage/ARTEON)

ARTEON est un musée qui n'existe pas. Chaque exposition occupe un bâtiment dessiné sur plan, souvent inspiré d'un vrai musée (la galerie d'honneur du Rijksmuseum, la nef d'Orsay, le Belvédère, la cour du Smithsonian) : les toiles sont accrochées aux murs, les sculptures — de vrais scans 3D — posées sur leurs socles. On s'y promène librement ou on suit la visite guidée, et un éditeur permet de déplacer les œuvres depuis le musée lui-même. Tout est écrit en Rust avec [Paquets](https://github.com/maxlestage/Paquets) : le serveur, les pages HTML, les scènes 3D (`paquets::ecs`) et l'interface de visite ([egui](https://github.com/emilk/egui)), compilées en WebAssembly et rendues en WebGL 2.

51 expositions sont ouvertes (514 œuvres et objets, 8 sculptures en 3D, 408 artistes, ateliers ou cultures), de l'histoire naturelle au street art, plus des expositions éphémères renouvelées chaque semaine (voir plus bas) :

| Exposition | Style | Dates | Artistes ou cultures |
|---|---|---|---|
| [L'Antiquité, des bords du Nil à la baie de Naples](expositions/antiquite.toml) | Antiquité : Égypte, Orient, Grèce, Rome | vers 2090 av. J.-C. – 120 apr. J.-C. | Mésopotamie, époque néo-sumérienne, Assyrie, règne d'Assurnasirpal II, Égypte, Moyen Empire, Égypte, Nouvel Empire, Égypte romaine, Peintre d'Amasis, Peintre de Berlin, Grèce hellénistique, Rome, fin de la République, Ennion |
| [Byzance et l'Orient chrétien, le ciel en or](expositions/byzance.toml) | Byzance et l'Orient chrétien | VIᵉ–XVIIᵉ siècle | Mosaïstes de Ravenne, Byzance, Angelos Akotantos, Égypte copte, Arménie, Éthiopie chrétienne |
| [Le Moyen Âge, l'or et la lumière](expositions/moyen-age.toml) | Art médiéval et gothique | vers 1280–1500 | Tapissiers anonymes, Cimabue, Giotto, Jean Fouquet, Frères de Limbourg, Enguerrand Quarton, Simone Martini, Fra Angelico, Duccio di Buoninsegna, Andreï Roublev |
| [Manuscrits et tapisseries, le Moyen Âge en pages et en fils](expositions/manuscrits-textiles.toml) | Manuscrits enluminés et tapisseries | VIIIᵉ – XVIᵉ siècle | Moines d'Iona et de Kells, Eadfrith de Lindisfarne, Scriptorium de Saint-Sever, Enlumineurs de la Bible de Souvigny, Peintres-scribes aztèques, Atelier anglo-saxon, Jean de Bruges et Nicolas Bataille, Ateliers des Pays-Bas du Sud, Jean Bourdichon, Abraham Cresques |
| [La Renaissance italienne, l'invention de l'homme](expositions/renaissance.toml) | Renaissance italienne | 1460–1538 | Filippo Lippi, Piero della Francesca, Andrea Mantegna, Sandro Botticelli, Léonard de Vinci, Michel-Ange, Raphaël, Giorgione, Titien |
| [Les arts de l'Islam, de Cordoue à Ispahan](expositions/arts-islam.toml) | Arts de l'Islam | IXᵉ–XVIᵉ siècle | Iran safavide, Empire ottoman, Sultanat mamelouk, Céramistes de Kashan et d'Ispahan, Ifriqiya, Califat de Cordoue |
| [Céramiques et porcelaines du monde, la terre et le feu](expositions/ceramiques.toml) | Céramiques et porcelaines du monde | XIIIᵉ–XIXᵉ siècle | Chine, fours de Longquan, Chine, fours impériaux de Jingdezhen, Japon, céramique raku, Pueblo de Zuni, Maestro Giorgio Andreoli, Faïencerie De Metaale Pot, Johann Joachim Kändler, Manufacture de Sèvres, Josiah Wedgwood |
| [Monts, jardins et empereurs : la peinture d'Asie](expositions/arts-asie.toml) | Peinture chinoise, persane et moghole | vers 1000–1630 | Fan Kuan, Guo Xi, Zhao Mengfu, Shen Zhou, Behzad, Sultan Muhammad, Reza Abbasi, Bichitr, Abu'l Hasan, Govardhan |
| [Dieux, bouddhas et princes : l'art de l'Inde et de l'Asie du Sud-Est](expositions/inde-asie-sud-est.toml) | Inde et Asie du Sud-Est | IIIᵉ siècle – 1899 | Gandhara, époque kouchane, Inde du Nord, époque gupta, Inde du Sud, époque chola, Java, dynastie Shailendra, Empire khmer, style du Bayon, Birmanie, royaume de Pagan, Thaïlande, héritage de Sukhothai, Sahibdin, Devidasa de Nurpur, Raja Ravi Varma |
| [Corée et Japon, le vert du céladon et l'or des paravents](expositions/coree-japon.toml) | Corée et Japon, paravents, céladons et rouleaux | XIIe–XVIIIe siècle | Corée, dynastie Goryeo, Corée, dynastie Joseon, Ogata Kenzan, Jeong Seon, Kim Hong-do, Ogata Kōrin, Hasegawa Tōhaku, Tawaraya Sōtatsu, Japon, époque de Heian |
| [Visages des ancêtres : arts d'Afrique, d'Océanie et des Amériques](expositions/afrique-oceanie-ameriques.toml) | Arts d'Afrique, d'Océanie et des Amériques | 900 av. J.-C. – vers 1900 | Ifé, royaume yoruba, Royaume du Bénin, Edo, Dan, Fang, Māori, Elema, golfe de Papouasie, Olmèques, Tairona, Lakota |
| [Primitifs flamands et Renaissance du Nord, le monde au plus près](expositions/renaissance-nord.toml) | Primitifs flamands et Renaissance du Nord | 1434–1568 | Jan van Eyck, Rogier van der Weyden, Hans Memling, Jérôme Bosch, Albrecht Dürer, Lucas Cranach l'Ancien, Hans Holbein le Jeune, Pieter Bruegel l'Ancien |
| [Venise, la couleur et la lumière, de Bellini à Tiepolo](expositions/venise.toml) | Venise, de Bellini à Tiepolo | 1475–1780 | Antonello de Messine, Giovanni Bellini, Vittore Carpaccio, Lorenzo Lotto, Le Tintoret, Paolo Véronèse, Giambattista Tiepolo, Rosalba Carriera, Bernardo Bellotto, Pietro Longhi, Francesco Guardi |
| [Le Baroque, le théâtre de la lumière](expositions/baroque.toml) | Baroque | 1599–1678 | Le Caravage, Artemisia Gentileschi, Georges de La Tour, Pierre Paul Rubens, Bartolomé Esteban Murillo, Francisco de Zurbarán, Diego Velázquez, Nicolas Poussin, Claude Lorrain |
| [Armes et armures, l'art de la guerre](expositions/armes-armures.toml) | Armes et armures | VIIᵉ siècle av. J.-C. – 1819 | Armuriers de la cour de France, Ateliers royaux de Greenwich, Grèce archaïque, Royaume d'Est-Anglie, Japon, époque de Kamakura, Japon, époque d'Edo, Pays-Bas bourguignons, Russie, armuriers de la cour impériale, Empire ottoman, Inde du Nord, Lucknow |
| [Vermeer et Rembrandt, le siècle d'or hollandais](expositions/vermeer-rembrandt.toml) | Siècle d'or hollandais | XVIIᵉ siècle | Rembrandt, Johannes Vermeer |
| [Flandres et Hollande, le siècle d'or du quotidien](expositions/flandres-hollande.toml) | Paysages, natures mortes et scènes de genre des Pays-Bas | 1615–1705 | Carel Fabritius, Jacob Jordaens, Antoine van Dyck, Clara Peeters, Pieter Claesz, Willem Claesz Heda, Jan Davidsz de Heem, Adriaen Coorte, Jacob van Ruisdael, Meindert Hobbema, Frans Hals, Jan Steen, Pieter de Hooch |
| [Joyaux et trésors, quatre mille ans d'orfèvrerie](expositions/joyaux.toml) | Joyaux, orfèvrerie et trésors | vers 1887 av. J.-C. – 1907 | Égypte, Moyen Empire, Rome impériale, Basse-Saxe, orfèvrerie du XIᵉ siècle, Limoges, ateliers d'émaillerie, Allemagne, orfèvres de la Renaissance, Popayán, orfèvres de la Nouvelle-Grenade, Paris, orfèvres-bijoutiers du XVIIIᵉ siècle, Maison Fabergé, René Lalique, Louis Comfort Tiffany |
| [Le siècle des Lumières, du rococo au néoclassicisme](expositions/lumieres.toml) | Rococo et néoclassicisme | 1717–1814 | Antoine Watteau, François Boucher, Jean-Honoré Fragonard, Jean Siméon Chardin, Giovanni Antonio Canal, dit Canaletto, Thomas Gainsborough, Élisabeth Vigée Le Brun, Jacques-Louis David, Jean-Auguste-Dominique Ingres |
| [Art et science, la nature dessinée](expositions/art-et-science.toml) | Art et science : la nature dessinée | 1291–1904 | Albrecht Dürer, John James Audubon, Ernst Haeckel, Maria Sibylla Merian, Pierre-Joseph Redouté, André Vésale, Léonard de Vinci, Yémen, dynastie rasoulide, Abraham Ortelius, Robert Hooke |
| [Instruments de musique du monde, l'art de faire chanter le bois](expositions/instruments-musique.toml) | Instruments de musique du monde | vers 1560–1928 | Michele Todini, Bartolomeo Cristofori, Andrea Amati, Antonio Stradivari, Joseph Benedid, Manol (Emmanuel Venios), Inde du Sud, Atelier des Gotō, Tradition mandingue, Style mangbetu |
| [Mode et costume, deux siècles d'élégance](expositions/mode-costume.toml) | Mode et costume, du XVIIIᵉ siècle aux années folles | 1765–1924 | Couturières anonymes, Charles Frederick Worth, Jacques Doucet, Paul Poiret, Mariano Fortuny, Jeanne Lanvin, Japon, XIXᵉ siècle, Tisserands asante (Ghana) |
| [Le Romantisme, la tempête et le rêve](expositions/romantisme.toml) | Romantisme | 1781–1839 | Johann Heinrich Füssli, William Blake, Francisco de Goya, Théodore Géricault, Eugène Delacroix, Caspar David Friedrich, Joseph Mallord William Turner, John Constable |
| [Ukiyo-e, les images du monde flottant](expositions/estampes-japonaises.toml) | Ukiyo-e, l'estampe japonaise | 1759–1857 | Utagawa Hiroshige, Katsushika Hokusai, Suzuki Harunobu, Kitagawa Utamaro, Tōshūsai Sharaku, Utagawa Kuniyoshi, Itō Jakuchū |
| [Du réalisme à la vie moderne](expositions/realisme.toml) | Réalisme et impressionnisme | 1849–1882 | Édouard Manet, Gustave Courbet, Rosa Bonheur, Jean-François Millet, Gustave Caillebotte, Edgar Degas, Camille Pissarro |
| [Monet, la lumière à l'œuvre](expositions/monet.toml) | Impressionnisme | 1840–1926 | Claude Monet, Hiram Powers, Ferdinand Pettrich, Edmonia Lewis |
| [Renoir, le bonheur de peindre](expositions/renoir.toml) | Impressionnisme | 1841–1919 | Pierre-Auguste Renoir |
| [Femmes peintres, quatre siècles de regards](expositions/femmes-peintres.toml) | Femmes peintres, XVIᵉ–XXᵉ siècle | 1555–1923 | Adélaïde Labille-Guiard, Sofonisba Anguissola, Judith Leyster, Rachel Ruysch, Angelica Kauffman, Berthe Morisot, Eva Gonzalès, Mary Cassatt, Anna Ancher, Suzanne Valadon |
| [L'Amérique au XIXᵉ siècle, peinture et sculpture](expositions/smithsonian.toml) | Art américain du XIXᵉ siècle | 1836–1899 | Thomas Cole, Albert Bierstadt, Frederic Edwin Church, James McNeill Whistler, Thomas Eakins, John Singer Sargent, Mary Cassatt, Winslow Homer, Horatio Greenough, John Rogers, Clark Mills, Chine, dynastie des Qi du Nord |
| [Le Salon, triomphe de l'art académique](expositions/salon-academique.toml) | Le Salon et l'art académique | 1833–1895 | Thomas Couture, Paul Delaroche, Ernest Meissonier, Lawrence Alma-Tadema, Jean-Léon Gérôme, Alexandre Cabanel, William Bouguereau, Frederic Leighton, Elizabeth Jane Gardner, Jules Bastien-Lepage |
| [Les débuts de la photographie, l'empreinte de la lumière](expositions/photographie.toml) | Les débuts de la photographie | 1827–1911 | Nicéphore Niépce, Louis Daguerre, William Henry Fox Talbot, Nadar, Julia Margaret Cameron, Gustave Le Gray, Eadweard Muybridge, Eugène Atget, Alfred Stieglitz, Sergueï Prokoudine-Gorski |
| [Cézanne, la construction de la couleur](expositions/cezanne.toml) | Post-impressionnisme | 1839–1906 | Paul Cézanne |
| [La peinture russe, des Ambulants à l'âge d'argent](expositions/peinture-russe.toml) | Peinture russe, des Ambulants à l'âge d'argent | 1850–1898 | Ilia Répine, Vassili Sourikov, Ivan Aïvazovski, Arkhip Kouïndji, Ivan Chichkine, Isaac Levitan, Viktor Vasnetsov, Mikhaïl Vroubel, Valentin Serov |
| [Europe centrale et orientale, les peintres des nations](expositions/europe-centrale.toml) | Europe centrale et orientale, XIXᵉ siècle | 1862–1912 | Jan Matejko, Mikoláš Aleš, Alfons Mucha, Mihály Munkácsy, Nicolae Grigorescu, Józef Chełmoński, Pál Szinyei Merse, Tivadar Csontváry Kosztka, Jacek Malczewski, Olga Boznańska, Osman Hamdi Bey |
| [Après l'impressionnisme, points, aplats et rêves](expositions/post-impressionnisme.toml) | Néo-impressionnisme, Nabis et art naïf | 1884–1910 | Georges Seurat, Paul Signac, Henri de Toulouse-Lautrec, Paul Sérusier, Émile Bernard, Pierre Bonnard, Édouard Vuillard, Henri Rousseau |
| [Espagne et Amérique latine, les deux rives d'une peinture](expositions/espagne-ameriques.toml) | Espagne et Amérique latine au XIXᵉ siècle | 1851–1913 | Marià Fortuny, Joaquín Sorolla, Ramon Casas, Ignacio Zuloaga, José María Velasco, Saturnino Herrán, Pedro Américo, Almeida Júnior, Prilidiano Pueyrredón, Francisco Oller |
| [Van Gogh, la couleur en mouvement](expositions/van-gogh.toml) | Post-impressionnisme | 1853–1890 | Vincent van Gogh |
| [La sculpture, du marbre de Michel-Ange au bronze de Rodin](expositions/sculpture.toml) | La sculpture, de la Renaissance à Rodin | 1513–1909 | Auguste Rodin, Michel-Ange, Le Bernin, Antonio Canova, Jean-Baptiste Carpeaux, Camille Claudel, Edgar Degas, Antoine Bourdelle, Aristide Maillol |
| [Gauguin, l'ailleurs en couleurs](expositions/gauguin.toml) | Synthétisme et primitivisme | 1848–1903 | Paul Gauguin |
| [La lumière du Nord, peinture scandinave et finlandaise](expositions/peinture-nordique.toml) | La lumière du Nord, peinture scandinave | 1883–1926 | Peder Severin Krøyer, Carl Larsson, Vilhelm Hammershøi, Anna Ancher, Harriet Backer, Anders Zorn, Nikolai Astrup, Eugène Jansson, Akseli Gallen-Kallela, Helene Schjerfbeck, Hugo Simberg |
| [L'image imprimée, de la gravure à l'affiche et à la bande dessinée](expositions/affiches-illustration.toml) | Affiches, gravure et bande dessinée | 1751–1916 | William Hogarth, Francisco de Goya, Katsushika Hokusai, Rodolphe Töpffer, John Tenniel, Gustave Doré, Jules Chéret, Aubrey Beardsley, Théophile-Alexandre Steinlen, Winsor McCay, Leonetto Cappiello, Abel Faivre |
| [Le Symbolisme, rêves, mythes et visions](expositions/symbolisme.toml) | Symbolisme et Art nouveau | 1851–1914 | Alfons Mucha, Pierre Puvis de Chavannes, Gustave Moreau, Odilon Redon, John Everett Millais, Dante Gabriel Rossetti, John William Waterhouse, Arnold Böcklin, Edvard Munch, Fernand Khnopff |
| [De l'Art nouveau à l'Art déco, l'art dans la maison](expositions/arts-decoratifs.toml) | Art nouveau et Art déco, les arts décoratifs | 1897–1926 | Alphonse Mucha, Hector Guimard, Émile Gallé, Daum frères, Tiffany Studios, Charles Rennie Mackintosh, Jacques-Émile Ruhlmann, René Lalique |
| [Klimt, l'or et la vie](expositions/klimt.toml) | Sécession viennoise | 1862–1918 | Gustav Klimt |
| [Fauves et expressionnistes, la couleur libérée](expositions/expressionnisme.toml) | Fauvisme et expressionnisme | 1904–1919 | Henri Matisse, André Derain, Franz Marc, August Macke, Ernst Ludwig Kirchner, Paula Modersohn-Becker, Egon Schiele, Amedeo Modigliani |
| [Les avant-gardes, la naissance de l'abstraction](expositions/abstraction.toml) | Avant-gardes et abstraction | 1907–1930 | Hilma af Klint, Vassily Kandinsky, Robert Delaunay, Juan Gris, Umberto Boccioni, Fernand Léger, Kasimir Malevitch, Piet Mondrian, Paul Klee, Kurt Schwitters |
| [Avant le pop art, l'image populaire, des vedettes de l'affiche aux collages](expositions/pop-art.toml) | Affiche, trompe-l'œil, caricature, collage | 1808–1920 | Toulouse-Lautrec, Mucha, Harnett, Peto, Gillray, McCay, Gris, Schwitters… |
| [Aux sources de la sculpture d'aujourd'hui, de Rodin à Gaudier-Brzeska](expositions/art-contemporain.toml) | Sculpture moderne, de Rodin au futurisme | 1875–1916 | Rodin, Lehmbruck, Saint-Gaudens, Barlach, Boccioni, Duchamp-Villon, Rosso, Gaudier-Brzeska |
| [Avant le street art, l'art des murs](expositions/street-art.toml) | Peinture murale et art de la rue | Iᵉʳ siècle av. J.-C. – 1886 | Rome, Teotihuacan, Carle Vernet, Jules Chéret, Chine des Yuan, Espagne romane… |
| [Les géants du début du XXᵉ siècle, de Matisse à Klee](expositions/geants-xxe.toml) | Les géants du début du XXᵉ siècle : Matisse, Kandinsky, Klee, Rousseau, Redon, Modigliani… | 1900–1923 | Matisse, Kandinsky, Klee, Rousseau, Redon, Modigliani, Kollwitz… |
| [Bâtir le monde : l'architecture en gravures, dessins et photographies](expositions/architecture.toml) | L'architecture du monde, en images | 1750–1912 | Giovanni Battista Piranesi, Étienne-Louis Boullée, Francis Frith, Sébah & Joaillier, Samuel Bourne, Émile Gsell, Louis-Émile Durandelle, Antoni Gaudí |
| [Trésors de la Terre, minéraux, fossiles et météorites](expositions/tresors-de-la-terre.toml) | Histoire naturelle : minéraux, fossiles et météorites | Il y a 4,5 milliards d'années – aujourd'hui | Gibeon, Namibie, Mines de Golconde, Inde, Massif du Mont-Blanc, France, Coulées de lave de la Serra Geral, Brésil, Schistes de Wheeler, Utah, Falaises de Whitby, Angleterre, Récifs de l'Indo-Pacifique, Gisement de Solnhofen, Allemagne, Forêts d'ambre de la Baltique, Formation de Morrison, Wyoming |
| [Verreries, trente-cinq siècles d'art du verre](expositions/verreries.toml) | L'art du verre, de l'Antiquité à l'Art nouveau | vers 1386 av. J.-C. – 1912 | Gallé, Tiffany, Lalique, Hermann Schwinger, Jacob Sang, verriers d'Égypte, de Rome, du Caire et de Murano… |
| [Robes, la silhouette et l'étoffe](expositions/robes.toml) | La robe, de la cour de George II aux années folles | vers 1750–vers 1926 | Maison Worth, couturières anonymes… |
| [La photographie devient un art, 1880–1930](expositions/photographie-art.toml) | Pictorialisme, Photo-Sécession et photographie documentaire | 1899–1928 | Demachy, White, Eugene, Käsebier, Stieglitz, Hine, Johnston, Blossfeldt, Atget… |
| [La petite reine, un siècle de bicyclette](expositions/velos.toml) | La bicyclette, de la draisienne à la Belle Époque | vers 1820 – 1902 | Drais, Michaux, Starley, Marey, Béraud, Toulouse-Lautrec, Mucha… |
| [Voitures, l'automobile des pionniers aux années folles](expositions/voitures.toml) | L'automobile, des origines aux années folles | 1770–1929 | Cugnot, Benz, Panhard et Levassor, De Dion-Bouton, Rolls-Royce, Ford, Hispano-Suiza, Bugatti… |

L'exposition Monet est installée dans une nef inspirée du musée d'Orsay, avec trois sculptures américaines contemporaines de ses toiles (*The Greek Slave* de Hiram Powers, *The Dying Tecumseh* de Ferdinand Pettrich, *Old Arrow Maker* d'Edmonia Lewis).

Les œuvres exposées sont dans le **domaine public** : l'artiste est mort en 1955 ou avant, et l'œuvre date d'avant 1931 (elle est donc libre en Europe comme aux États-Unis). Les photographies viennent des musées qui les publient en CC0, ou de Wikimedia Commons ; quand une photographie est sous licence libre (CC BY, CC BY-SA), son auteur, sa licence et sa source sont cités, et sa mosaïque 3D est partagée aux mêmes conditions. Les œuvres encore protégées (Picasso, Dalí, Kahlo, le pop art, l'art contemporain, le street art…) ne sont **jamais reproduites** : elles peuvent être racontées dans les textes, et les expositions consacrées à ces mouvements montrent leurs pionniers et leurs ancêtres libres de droits — l'image populaire avant le pop art, la sculpture moderne de Rodin à Gaudier-Brzeska, l'art des murs de Pompéi à Chéret, les géants de 1900–1923. ARTEON est un projet indépendant : les musées réels qui inspirent ses bâtiments n'y sont pas associés. Le site n'utilise ni cookie ni traceur ; la page « Crédits et licences » donne les mentions légales.

## Les pages

| Route | Contenu |
|---|---|
| `/` | L'accueil du musée : le concept, les chiffres clés, les expositions et comment c'est fait |
| `/<exposition>` | La présentation d'une exposition (`/van-gogh`, `/renaissance`, `/baroque`, `/estampes-japonaises`…, le nom du fichier `.toml`) : une toile sur un chevalet tournant en 3D, le parcours salle par salle, des reproductions |
| `/<exposition>/galerie` | Le musée en 3D : visite guidée ou libre, plan, éditeur |
| `/<exposition>/oeuvres` | Le catalogue : chaque toile et chaque sculpture, son cartel (technique, collection, note) et sa place dans le musée |
| `/<exposition>/oeuvres/<œuvre>` | Tout sur une œuvre : la reproduction, le cartel, ce que l'on voit, ce qu'elle évoque, son histoire, la manière, les détails à regarder, une anecdote et la biographie de l'artiste ; un lien l'ouvre dans le musée 3D, devant elle |
| `/ajouter` | Le guide pour ajouter, déplacer ou modifier une œuvre, ou créer une exposition, avec le plan des emplacements libres |
| toute autre adresse | Une page « introuvable » (404) |

## Dans le musée 3D

- **Toucher la scène** (ou le bouton **⛶**, ou la touche `F`) la met en plein écran. Sur iPhone, où le navigateur ne propose pas le plein écran aux pages web, le musée occupe tout l'écran.
- L'interface de visite est dessinée avec **egui**, par-dessus la scène : une barre d'outils, le cartel de l'œuvre regardée (avec « Voir en HD » pour les toiles), le plan et la liste des œuvres.
- **Visite guidée** : la caméra part du hall d'entrée, traverse les salles par leurs portes, contourne bancs et sculptures et s'arrête devant chaque œuvre. **‹ ❚❚ ›** (flèches, `Espace`) passent à l'œuvre précédente, mettent en pause, passent à la suivante.
- **Visite libre** (bouton « Libre » ou touche `V`) : `Z Q S D` ou `W A S D` pour marcher, les flèches pour tourner, `Maj` pour courir, la souris (glisser) pour regarder ; sur téléphone, un joystick pour avancer, l'autre pour regarder. On ne traverse ni les murs, ni les socles, ni les bancs.
- **📖 Tout savoir**, dans le cartel : la notice complète de l'œuvre regardée et la biographie de l'artiste ; la visite guidée attend devant l'œuvre pendant la lecture.
- **Plan** : cliquer une salle y emmène, cliquer une œuvre place le visiteur devant elle. **Œuvres** : la liste de l'exposition, salle par salle.
- **Éditer** : l'éditeur du musée (voir plus bas). **✕** (`Échap`) quitte le plein écran.
- La caméra recule selon la forme de l'écran : sur un téléphone en portrait, la toile reste entière.

## Ajouter ou modifier une œuvre

Une exposition = **un fichier** [`expositions/<nom>.toml`](expositions) + **un dossier d'images** [`public/tableaux/<nom>/`](public/tableaux). Pas une ligne de code à écrire.

1. Déposer l'image de la toile (JPEG ou PNG, 900 à 1000 pixels de large suffisent) dans le dossier de l'exposition, par exemple `public/tableaux/monet/`. Sur GitHub : ouvrir le dossier, puis *Add file → Upload files*.
2. Copier un bloc `[[oeuvres]]` dans le fichier de l'exposition (`expositions/monet.toml`) et changer ses valeurs :

   ```toml
   [[oeuvres]]
   titre = "Le Déjeuner sur l'herbe"
   annee = "1866"
   image = "dejeuner-sur-l-herbe.jpg"
   technique = "Huile sur toile, 130 × 181 cm"
   collection = "Musée d'Orsay, Paris"
   note = "Une partie de campagne en forêt de Fontainebleau, peinte en plein air."
   salle = 1          # 1, 2, 3…
   mur = "fond"       # "gauche", "droite" (en avançant) ou "fond"
   place = 1          # 1, 2 ou 3 (1 = près de l'entrée de la salle)
   largeur = 1.6      # en mètres, de 0,6 à 2,6 ; la hauteur suit l'image
   ```

3. Enregistrer (*Commit changes*) sur `master` : le workflow republie le site en quelques minutes. La toile apparaît dans la galerie 3D, dans le catalogue et dans la visite guidée, qui se recalcule toute seule.

Pour **modifier** une œuvre, changer les valeurs de son bloc ; pour la **retirer**, supprimer le bloc. Un bloc `[[salles]]` de plus ajoute une salle et le couloir qui y mène.

### La notice complète

Chaque œuvre a sa page, `/<exposition>/oeuvres/<nom de l'image>` (ou du modèle pour une sculpture), et un panneau **📖 Tout savoir** dans le musée 3D. Ils affichent les champs facultatifs de son bloc :

```toml
description = """
Ce que l'on voit : la scène, les personnages, la composition…"""
evocation = """
Ce qu'elle évoque : le sens, les émotions, les symboles…"""
histoire = """
Son histoire : pourquoi, pour qui, l'accueil, le parcours jusqu'au musée…"""
facture = """
La manière : la touche, les couleurs, la lumière, le cadrage…"""
details = ["Un détail précis à repérer.", "Un autre."]
themes = ["nuit", "paysage", "japonisme"]
anecdote = "Un fait marquant."
```

et, à la fin du fichier, un bloc `[[artistes]]` par artiste (`nom` identique au champ `artiste` des œuvres, `vie`, `biographie`, `style`), affiché sur la présentation de l'exposition et sur la page de chacune de ses œuvres. Toutes les œuvres actuelles ont leur notice complète, et un test le vérifie.

### Depuis le musée : l'éditeur

Dans la visite 3D, le bouton **Éditer** ouvre l'éditeur : choisir une toile ou une sculpture (ou « L'œuvre regardée »), puis sa salle, son mur, sa position, sa largeur — pour une sculpture : sa position, sa rotation, sa hauteur et son socle. La scène se met à jour aussitôt et l'éditeur signale une place déjà prise, une toile sur une porte ou une sculpture contre un mur. **Télécharger** donne le fichier `expositions/<nom>.toml` modifié (seules les lignes de placement des œuvres déplacées changent), **Copier** le met dans le presse-papiers et **Publier sur GitHub** le copie puis ouvre l'éditeur du fichier dans le dépôt : il reste à coller et à valider.

### Le plan du musée

Sans coordonnées, les salles s'enchaînent en enfilade, reliées par des couloirs. Avec un plan, chaque salle a sa place (`x` vers l'est, `z` vers le sud, en mètres), sa taille et ses portes ; une porte se déclare d'un seul côté et la salle voisine reçoit la sienne :

```toml
[[salles]]
nom = "La grande galerie"
x = 0
z = 0
largeur = 9        # est-ouest
profondeur = 30    # nord-sud
hauteur = 7
portes = ["sud", "nord", { mur = "est", position = -5 }]
```

L'entrée du musée est la première salle qui a une porte vers l'extérieur. `build.rs` vérifie que les salles ne se chevauchent pas, que les portes donnent quelque part et que chaque salle est accessible.

### Le bâtiment et les cadres

Une section `[musee]` présente le vrai musée dont le bâtiment s'inspire ; elle s'affiche sur la présentation de l'exposition (« Le bâtiment », avec le plan des salles dessiné en SVG) et dans le musée 3D (bouton **🏛 Le musée**) :

```toml
[musee]
nom = "Musée du Prado"
ville = "Madrid, Espagne"
architecte = "Juan de Villanueva"
construction = "1785–1819"
presentation = """Le vrai musée…"""
ici = """Ce que le bâtiment d'ARTEON lui emprunte, salle par salle…"""
```

Les tableaux ont un cadre en 3D, moulure par moulure : `cadre = "dore"` dans `[exposition]` pour toute l'exposition, ou dans une œuvre pour elle seule. Styles : `dore`, `baroque` (large et sculpté), `ebene` (noir, filet doré, comme au Rijksmuseum), `bois`, `blanc`, `noir` (baguette fine), `estampe` (passe-partout et baguette, pour les estampes et les miniatures) et `aucun`.

### Les sculptures

Déposer le modèle 3D (STL, OBJ ou glTF) dans [`modeles/`](modeles), puis ajouter un bloc :

```toml
[[sculptures]]
titre = "The Greek Slave"
artiste = "Hiram Powers"
annee = "1843"
modele = "greek-slave.stl"
salle = 1
x = 0              # depuis le centre de la salle, en mètres
z = 4
hauteur = 1.66     # la sculpture, sans le socle
rotation = 0       # en degrés ; 0 : elle regarde le sud
matiere = "marbre" # marbre, platre, pierre, bronze, or ou #rrggbb
socle = 0.6
```

À la compilation, le maillage est redressé, mis à l'échelle, simplifié à 20 000 triangles et compressé ; une vignette est dessinée pour le catalogue.

**Créer une exposition** : copier un fichier de `expositions/` sous un autre nom (par exemple `renoir.toml` : l'exposition sera à l'adresse `/renoir`), créer le dossier `public/tableaux/renoir/` pour ses images, puis changer les textes (section `[exposition]` : titre, artiste, introduction, couleur d'accent, nom dans le menu, ordre sur l'accueil, œuvre de la vitrine), les salles et les œuvres. Elle apparaît d'elle-même sur l'accueil et dans le menu.

Les fichiers sont vérifiés à la compilation (`build.rs`) : salle inexistante, image introuvable, place déjà prise, toiles qui se chevauchent, tableau trop grand, couleur mal écrite… La compilation s'arrête alors avec un message en français qui dit quoi corriger, par exemple :

```
✖ expositions/monet.toml : l'œuvre « Nymphéas » : l'image « nympheaz.jpg » est introuvable dans public/tableaux/monet/
```

et le site en ligne reste tel quel.

## Les expositions éphémères

`outils/ephemeres.py` monte chaque semaine des expositions qui changent avec les musées : il interroge les collections ouvertes de l'**Art Institute of Chicago**, du **Cleveland Museum of Art** et du **Metropolitan Museum de New York**, tire au sort douze œuvres parmi celles qu'ils exposent **en ce moment** dans leurs salles (domaine public, photographies publiées en CC0 par le musée), et écrit pour chacun `expositions/ephemere-<ville>.toml` et ses images. Quand un musée change son accrochage, l'exposition change avec lui ; chaque cartel dit dans quelle salle voir l'œuvre en vrai.

- Le workflow GitHub Pages lance le script avant chaque compilation et **chaque lundi** (tâche planifiée) : le site est refait et redéployé avec le tirage de la semaine.
- Un musée qui ne répond pas est sauté ; si le résultat ne se compile pas, les expositions éphémères sont retirées et le reste du site est publié.
- Les fichiers produits ne sont pas versionnés (`.gitignore`). En local : `python3 outils/ephemeres.py` (bibliothèque standard de Python seulement), ou `--graine 42` pour un autre tirage.
- Pour ajouter un musée : une fonction qui renvoie ses œuvres exposées (titre, artiste, date, technique, mesures, salle, image, lien) et une entrée dans `MUSEES`.

## Comment les toiles deviennent de la 3D

Le moteur 3D de Paquets n'affiche pas d'images (pas de textures). À la compilation, `build.rs` réduit donc chaque image à une grille dont chaque case mesure **7 mm** dans la galerie (jusqu'à 340 cases de côté), et la ramène à une palette de **64 couleurs** ; les toiles sombres sont légèrement éclaircies pour rester lisibles sous l'éclairage du musée. Les cases des mosaïques et les maillages des sculptures sont écrits dans un fichier par exposition (`donnees/<nom>.bin`), que le navigateur télécharge à l'ouverture du musée : le WebAssembly reste le même quelle que soit la taille des collections.

Dans la scène, les cases voisines de même couleur sont fusionnées en rectangles, et chaque couleur de la palette forme un seul maillage (64 au plus par tableau) : environ 500 000 triangles pour toute une exposition, ce qu'un téléphone récent affiche sans peine. Les tons clairs sont très légèrement en avant, comme des empâtements. Le catalogue, lui, montre les vraies reproductions.

## Les œuvres (domaine public)

Tous les artistes exposés sont morts en 1955 ou avant, et toutes les œuvres datent d'avant 1931 : elles sont dans le domaine public en Europe comme aux États-Unis. Les reproductions viennent de [Wikimedia Commons](https://commons.wikimedia.org/). Les sculptures sont des scans du [Smithsonian 3D](https://3d.si.edu/) publiés en CC0 (domaine public), réduits pour le navigateur dans [`modeles/`](modeles). Dans la galerie 3D, les toiles sont réinterprétées en mosaïque : ce ne sont pas des reproductions exactes.

Le catalogue complet de chaque exposition est sur le site (`/<exposition>/oeuvres`), avec une page par œuvre ; les cartels, notices et biographies sont dans les fichiers [`expositions/*.toml`](expositions). Une exposition peut réunir plusieurs artistes : chaque œuvre précise alors son `artiste`.

## Architecture

- `expositions/*.toml` : le contenu de chaque exposition (textes, plan, œuvres, sculptures).
- `public/tableaux/<nom>/` : les images des œuvres, servies à `/tableaux/<nom>/…`.
- `modeles/` : les modèles 3D des sculptures.
- `build.rs` (et `build/`) : vérifie les expositions et le plan, transforme les images en mosaïques, simplifie les sculptures, écrit le catalogue en Rust et les fichiers `donnees/<nom>.bin`.
- `src/artworks.rs` : les types du catalogue ; `src/data.rs` : la lecture des fichiers de données.
- `src/museum.rs` : le bâtiment (murs, portes, lampes, obstacles, chemins entre salles).
- `src/tour.rs` : la visite guidée, une fonction pure du temps (`tour_pose`).
- `src/gallery.rs` : les scènes 3D (`paquets::ecs`), la marche libre et l'application des modifications.
- `src/editor.rs` : les modifications de l'éditeur, leur vérification et le fichier TOML réécrit.
- `src/ui.rs` : l'interface de visite et l'éditeur, en egui (`eframe`, sur un `<canvas>` au-dessus de la scène).
- `src/viewer.rs` : le chargement des données, le plein écran, le clavier, la souris et les joysticks.
- `src/lib.rs` : les îlots (musée et vitrine, avec l'exposition en paramètre) et le point d'entrée WebAssembly.
- `src/main.rs` : le serveur et les pages.
- `src/style.rs` : le CSS, sous forme de constante Rust.
- `src/export.rs` : l'export du site en fichiers statiques, pour GitHub Pages.
- `.github/workflows/pages.yml` : compilation, tests, export, vérification et déploiement sur GitHub Pages.

La visite guidée est calculée à partir du plan et des œuvres : depuis le hall d'entrée, les salles sont parcourues de proche en proche par leurs portes, avec un arrêt devant chaque œuvre (d'autant plus loin qu'elle est grande), un détour autour des bancs et des socles, puis le retour à l'entrée. C'est une fonction pure (`tour_pose`), testée sans navigateur : un test vérifie que le visiteur ne traverse jamais un mur.

Deux contraintes du moteur sont prises en compte (et testées) : la physique de `DefaultPlugins` est retirée, sinon chaque pavé (murs, sols, tableaux) tomberait dans le vide ; et le shader ne prend en compte que 8 lampes ponctuelles : seules les 8 lampes les plus proches du visiteur sont allumées, les autres salles gardent la lumière d'ambiance.

## Lancer le projet

- Installer la commande `paquets` : `cargo install --git https://github.com/maxlestage/Paquets paquets --locked`
- Lancer en développement (http://localhost:3000, avec rechargement) : `paquets dev`
- Lancer les tests : `cargo test`
- Compiler pour la production (serveur et bundle WebAssembly optimisés) : `paquets build`

## Une application installable (PWA)

ARTEON s'installe comme une application, sur téléphone comme sur ordinateur (iPhone : Safari → Partager → « Sur l'écran d'accueil » ; Android : Chrome → ⋮ → « Installer l'application ») : icône sur l'écran d'accueil, ouverture en plein écran, et visite hors ligne des salles déjà parcourues.

- Le manifeste (`/manifest.webmanifest`), les icônes ([`public/icons/`](public/icons), dessinées par [`outils/icones.py`](outils/icones.py) comme le logo) et le service worker (`/sw.js`) viennent de `app.pwa(Pwa::new("ARTEON")…)` dans `src/main.rs` : Paquets les sert et ajoute à chaque page les balises d'installation (y compris pour iOS).
- Le service worker est généré en Rust par Paquets (pas une ligne de JavaScript écrite à la main) : les pages viennent du réseau d'abord, et de la copie gardée hors ligne ; les images, les données des expositions et les îlots 3D, du cache d'abord, mis à jour en arrière-plan ; une page jamais visitée hors ligne ouvre l'accueil. Chaque déploiement installe une nouvelle version, qui remplace les anciennes copies.
- L'export pour GitHub Pages écrit le manifeste et le service worker avec le préfixe du site (`/ARTEON`) ; sur Heroku, ils sont servis à la racine.

## Six langues

Le site et l'application parlent français (à `/`), anglais (`/en/`), espagnol (`/es/`), allemand (`/de/`), italien (`/it/`) et portugais (`/pt/`). Dans l'application, la langue suit celle de l'appareil, ou celle choisie dans Réglages → Langue.

- **L'interface.** Le code écrit chaque texte dans les trois langues d'origine, côte à côte (`t("Accueil", "Home", "Inicio")` en Rust, `L(…)` en Swift, `t(…)` dans l'explorateur). Les langues ajoutées ont une table par langue, [`traductions/<langue>.json`](traductions) : le texte français → sa traduction (666 textes). `python3 outils/interface.py extraire` relève tous les textes du code (`traductions/textes.json`), `manque` dit ce qui reste à traduire, `generer` recopie les tables pour l'application et l'explorateur ; `build.rs` les lit lui-même pour le site. Un texte absent d'une table s'affiche en anglais.
- **Les expositions.** L'anglais et l'espagnol ont une traduction complète de chaque exposition (`expositions/traductions/en/`, `es/`). Les langues ajoutées partent de la traduction anglaise, et leurs fichiers (`expositions/traductions/de/`, `it/`, `pt/`, écrits par [`outils/superposer.py`](outils/superposer.py)) en remplacent les textes déjà traduits : titres et présentations des expositions, bâtiments, salles, titres des œuvres, noms des artistes (`noms.toml`). Les notices longues (descriptions, biographies) restent pour l'instant en anglais.
- Les cartes de partage existent dans les six langues ; dans les langues ajoutées, une œuvre partage la carte de son exposition.

## Les images de partage

Un lien vers ARTEON partagé dans Messages, WhatsApp, Instagram ou Facebook — depuis le site, ou depuis l'application, qui partage l'adresse de la page — s'affiche avec une carte aux couleurs du site (1200 × 630), dans la langue de la page : celle du musée pour l'accueil et les pages générales, celle de l'exposition (l'œuvre de sa vitrine, ses chiffres), ou celle de l'œuvre (son image et son cartel).

- [`outils/partage.py`](outils/partage.py) dessine la carte de l'accueil et de chaque exposition d'après le site exporté (les `catalogue.json` et les images), en moins d'une minute : `python3 outils/partage.py dist`. Police Inter ([`assets/fonts/`](assets/fonts), licence OFL), Pillow. `heroku-build.sh` les fait à chaque déploiement, dans `public/partage/`.
- Chaque page y renvoie par `og:image` (`share_image` dans `src/main.rs`), avec l'adresse complète du site (`SITE_URL`, Heroku par défaut) ; une page d'œuvre partage l'image de l'œuvre. Si une carte manque, la page partage l'image de la vitrine de son exposition.
- Le compte Instagram du musée : [@arteon.virtuel](https://www.instagram.com/arteon.virtuel/) (pied de page du site, Réglages de l'application).

## Les styles, les genres, les techniques et les sujets

Explorer → « Styles et genres » : toutes les catégories de Wikidata qui ont au moins douze œuvres libres de droits, plus de 5 000 en cinq familles (styles et mouvements, genres, techniques, sujets représentés, musées et collections), et pour chacune ses œuvres, les plus connues d'abord, en mosaïque ou avec les titres, ouvertes en grand dans la visionneuse.

- La liste est un fichier, [`outils/monde/sujets.json`](outils/monde/sujets.json) : chaque sujet est un ou plusieurs éléments de Wikidata, avec son nom en français, en anglais et en espagnol ; sa famille dit comment les œuvres s'y rattachent (le mouvement de l'œuvre ou de son auteur, le genre, la technique, ce qui est représenté). Un sujet de plus = une entrée, sans code.
- [`outils/sujets_wikidata.py`](outils/sujets_wikidata.py) la complète avec toutes les catégories de Wikidata (comptées sur QLever, avec leurs noms dans les trois langues) ; les sujets choisis à la main restent en tête de leur famille. La page montre les 24 premiers de chaque famille, « Tout afficher » le reste, et la recherche porte sur toutes. Les plus riches sont publiés avec le site (40 Mo au plus) ; les autres, le navigateur et l'application les demandent à Wikidata quand on les ouvre.
- L'API ne cherchait que par artiste ; le même moteur ([`src/api.rs`](src/api.rs), [`outils/monde/direct.js`](outils/monde/direct.js)) cherche maintenant aussi par sujet. `arteon sujets <dossier> [minutes]` publie un catalogue par sujet (`api/sujets/<clé>.json.gz`, et `api/sujets/index.json` pour la liste), gardé une semaine ; un sujet pas encore publié est demandé par le navigateur lui-même.
- Les œuvres viennent de Wikidata, par [QLever](https://qlever.dev) (un miroir public, université de Fribourg-en-Brisgau) puis par le service officiel si QLever ne répond pas. Seulement des œuvres en deux dimensions (leur reproduction est du domaine public comme elles), d'artistes morts en 1955 ou avant, datées de 1930 au plus tard.

## L'application iPad et iPhone (Swift)

[`ios/`](ios/) est l'application native d'ARTEON en **Swift 6 et SwiftUI** (iOS 26 et
plus, compilée avec Xcode 27.2). Elle **n'embarque rien : tout passe par l'API**, et rien
n'est gardé sur l'appareil (images en mémoire le temps de la visite seulement). Le musée,
ses images, ses galeries 3D et les **collections du monde** viennent du site ARTEON ; toutes
les œuvres de chaque artiste viennent de l'**API Paquets** (`/api/artiste?nom=…`, le
serveur ARTEON, [`src/api.rs`](src/api.rs)), en direct des musées, ou des musées eux-mêmes
si le serveur ne répond pas. Les musées interrogés sont décrits une seule fois, pour l'API,
le site et l'application, dans [`outils/monde/sources.json`](outils/monde/sources.json)
(un musée de plus = une entrée, sans code). L'application montre aussi les vrais musées
reproduits avec le plan de chaque bâtiment, le Grand Musée ARTEON, les artistes de A à Z
avec leur catalogue complet, la chronologie, les thèmes, le jeu « Qui l'a fait ? »,
l'audioguide, le diaporama, l'œuvre du jour, la recherche, les favoris et l'historique.
Sur l'iPad, **Swift Playgrounds** l'ouvre et la lance sans Mac ni compte payant (release
« ipad ») ; avec un compte Apple Developer, [`ios.yml`](.github/workflows/ios.yml)
l'envoie sur TestFlight. Voir [ios/README.md](ios/README.md).

## L'application iPad (Flutter)

[`flutter/`](flutter/) est l'application native d'ARTEON pour iPad (et iPhone, Android) :
les expositions, les œuvres avec leur notice complète (image à gauche, texte à droite sur
iPad), l'image en grand, la recherche dans tout le musée, les favoris, le catalogue gardé
hors ligne, et la galerie 3D du site en plein écran. Elle lit `catalogue.json`, que le site
publie (`src/catalogue.rs`) : une exposition ajoutée au site y apparaît d'elle-même.

Elle reste pour Android ; sa construction iOS est vérifiée par
[`ipad.yml`](.github/workflows/ipad.yml), mais l'application iOS de TestFlight est celle en
Swift.

## Déployer sur Heroku depuis un téléphone

Tout se fait depuis le navigateur du téléphone, avec le [buildpack emk/rust](https://elements.heroku.com/buildpacks/emk/heroku-buildpack-rust) :

1. Appuyer sur le bouton **Deploy to Heroku** en haut de ce README (ou ouvrir `https://heroku.com/deploy?template=https://github.com/maxlestage/ARTEON`), choisir un nom d'application, puis **Deploy app**. Heroku lit [`app.json`](app.json) (pile heroku-26, buildpack `emk/rust`) ; le buildpack installe Rust et lance [`heroku-build.sh`](heroku-build.sh) par [`RustConfig`](RustConfig) : les expositions éphémères de la semaine, le serveur, les îlots 3D en WebAssembly et les données des expositions. Le [`Procfile`](Procfile) démarre `target/release/arteon`, qui écoute sur `$PORT`.
2. Déploiements automatiques : dans GitHub (l'application mobile ou le site), *Settings → Secrets and variables → Actions*, ajouter le secret `HEROKU_API_KEY` (Heroku → *Account settings* → *API Key* → *Reveal*) et la variable `HEROKU_APP_NAME` (le nom choisi). Le workflow [`heroku.yml`](.github/workflows/heroku.yml) déploie alors chaque push sur `master`, et **chaque lundi** pour renouveler les expositions éphémères, par l'API de Heroku (sans ligne de commande). Il crée l'application si elle n'existe pas et lui met le buildpack `emk/rust`. On peut aussi le lancer à la main : *Actions → Déployer sur Heroku → Run workflow*.
3. Variable de configuration facultative (Heroku → *Settings → Config Vars*) : `EPHEMERES=0` pour ne pas monter les expositions éphémères. `REPOS_TOKEN` (un jeton GitHub) ne sert que si Paquets devenait privé.

`build.rs` garde un cache des expositions déjà calculées (`arteon-cache`, dans le dossier de compilation que le buildpack conserve d'un déploiement à l'autre) : seules les expositions modifiées sont recalculées. Le premier déploiement prend plusieurs minutes ; les suivants sont bien plus rapides. Heroku n'a pas d'offre gratuite (un dyno Eco coûte environ 5 $ par mois).

## Publier sur GitHub Pages

> **Le musée est en ligne sur Heroku** (`https://arteon-1ed4594ee106.herokuapp.com/`), que l'application iOS lit aussi. Ce qui ne tient pas dans une application Heroku (500 Mo au plus) — les collections du monde (`/monde/`), Explorer, Musées et les catalogues complets des artistes (`/api/…`), près d'un gigaoctet — est fait chaque lundi par le workflow [`nuage.yml`](.github/workflows/nuage.yml) et rangé sur **Nuage**, le stockage d'ARTEON sur Heroku (sous `site/…`) ; le serveur les y lit quand on les demande, à leur adresse habituelle ([`src/nuage.rs`](src/nuage.rs), avec la variable `NUAGE_TOKEN` de l'application Heroku). Le workflow n'a besoin d'aucun secret : il présente au serveur le jeton d'identité que GitHub signe pour la construction, et le serveur, après vérification, obtient lui-même de Nuage les liens d'envoi ([`src/relais.rs`](src/relais.rs)). Le dépôt peut donc être privé : GitHub Pages n'est plus nécessaire. Le workflow `pages.yml` compile, teste et exporte le site à chaque push, sans le publier ; pour publier de nouveau sur Pages (dépôt public, ou compte payant), mettre la variable du dépôt `PUBLIER_PAGES` à `1`.

Le site est publié par le workflow `.github/workflows/pages.yml` à chaque push sur la branche par défaut (`master`), ou à la main depuis l'onglet **Actions** (« Run workflow »). Sur les autres branches et les pull requests, il compile, teste, exporte et vérifie le site sans le déployer.

Réglage unique du dépôt : **Settings → Pages → Build and deployment → Source : GitHub Actions**. Le workflow essaie de l'activer tout seul ; si le premier déploiement échoue avec « Pages not enabled », il suffit de faire ce réglage puis de relancer le workflow.

Adresse du site : `https://<compte>.github.io/ARTEON/`.

Pour produire le même export en local :

```bash
rustup target add wasm32-unknown-unknown
cargo install wasm-bindgen-cli --version 0.2.130 --locked   # la version de Cargo.lock
cargo build --lib --target wasm32-unknown-unknown --profile wasm-release
wasm-bindgen --target web --no-typescript --remove-name-section --out-dir pkg \
  target/wasm32-unknown-unknown/wasm-release/arteon.wasm
BASE_PATH=/ARTEON cargo run --release -- export dist
```

Chaque page est rendue par le serveur lui-même (le client de test en mémoire de Paquets), puis écrite dans `dist/` avec `404.html`, les images (`public/`), le bundle WebAssembly (`pkg/`) et `.nojekyll`. `BASE_PATH` préfixe tous les liens ; sans lui, le site s'exporte pour la racine d'un domaine.

## Licence

Le code d'ARTEON est sous licence MIT. Il dépend de [Paquets](https://github.com/maxlestage/Paquets), un logiciel propriétaire qui peut être utilisé librement comme dépendance (voir sa licence). Les œuvres exposées appartiennent au domaine public.
