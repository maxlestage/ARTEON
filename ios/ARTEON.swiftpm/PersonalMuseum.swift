import Foundation

/// Mon musée : les œuvres préférées du visiteur, accrochées dans des salles bâties pour elles. Le moteur
/// ouvre ce hall, puis y ajoute autant de galeries qu'il en faut (EngineView).
enum PersonalMuseum {
    /// Le hall, comme le lit le moteur (`crates/arteon-scene`, `Musee`) : une salle vide, son entrée au sud.
    static let hall = """
    {"version": 1, "slug": "mes-favoris", "titre": "", "oeuvres": [], "sculptures": [], "salles": [
      {"name": "", "theme": "", "walls": [236, 231, 220], "x": 0, "z": 0, "width": 9, "depth": 9, "height": 5,
       "corridor": false, "number": 1, "doors": [{"side": "South", "position": 0, "width": 2.4}]}]}
    """

    /// Les œuvres accrochées au plus : leurs vignettes tiennent alors dans la mémoire d'un iPhone.
    static let limit = 60

    static var exhibition: Exhibition {
        let name = L("Mon musée", "My museum", "Mi museo")
        return Exhibition(slug: "mes-favoris", title: name, shortName: name, kicker: "", artist: "", artistDates: "",
                          movement: "", ephemeral: true, introduction: "", accent: "#1d3f8f", cover: nil, gallery: "",
                          museum: nil, rooms: [], artists: [], works: [], entrance: nil)
    }

    /// Les favoris, dans l'ordre où ils ont été choisis : ceux des expositions et ceux du monde. Une œuvre
    /// sans image, ou dont le musée n'a pas encore été lu, n'y est pas.
    static func works(_ favorites: [WorkKey], _ catalogue: Catalogue, _ world: CollectionIndex?) -> [CollectionWork] {
        favorites.compactMap { key -> CollectionWork? in
            if key.exhibition == WorldCollections.favoritePrefix {
                return world?.work(key.work).flatMap { $0.thumbURL == nil ? nil : $0 }
            }
            guard let (_, work) = catalogue.work(key), !work.image.isEmpty else { return nil }
            return CollectionWork(id: key.text, title: work.title, artist: work.artist, date: work.year,
                                  imageURL: work.image, museum: "", thumbURL: work.image)
        }
        .prefix(limit).map(\.self)
    }
}
