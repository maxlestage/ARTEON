// Les langues de l'application : celle de l'appareil (le français par défaut), le catalogue
// et les pages du site dans cette langue, les fichiers communs sans la langue.

import Foundation
import Testing

@testable import ARTEON

@Test func laLangueSuitCelleDeLAppareil() {
    #expect(AppLanguage.resolve(["fr-FR"]) == .fr)
    #expect(AppLanguage.resolve(["en-GB", "fr-FR"]) == .en)
    #expect(AppLanguage.resolve(["es-419"]) == .es)
    #expect(AppLanguage.resolve(["ES_es"]) == .es)
    #expect(AppLanguage.resolve(["en"]) == .en)
    // Une autre langue : la suivante qu'ARTEON parle, sinon le français.
    #expect(AppLanguage.resolve(["de-DE", "en-US"]) == .de)
    #expect(AppLanguage.resolve(["nl-NL", "en-US"]) == .en)
    #expect(AppLanguage.resolve(["nl-NL"]) == .fr)
    #expect(AppLanguage.resolve(["pt-BR"]) == .pt)
    #expect(AppLanguage.resolve(["zh-Hans-CN", "ja-JP"]) == .fr)
    #expect(AppLanguage.resolve([]) == .fr)
}

@Test func leCatalogueEtLesPagesSontDansLaLangue() {
    #expect(AppLanguage.fr.catalogueFile == "catalogue.json")
    #expect(AppLanguage.en.catalogueFile == "en/catalogue.json")
    #expect(AppLanguage.es.catalogueFile == "es/catalogue.json")
    let base = "arteon://musee/"
    #expect(Site.page("van-gogh/galerie/", in: .fr).absoluteString == base + "van-gogh/galerie/")
    #expect(Site.page("van-gogh/galerie/", in: .en).absoluteString == base + "en/van-gogh/galerie/")
    #expect(Site.page("van-gogh/oeuvres/tournesols/", in: .es).absoluteString == base + "es/van-gogh/oeuvres/tournesols/")
    // Les fichiers (images, données) restent communs à toutes les langues.
    #expect(Site.url("tableaux/van-gogh/tournesols.jpg").absoluteString == base + "tableaux/van-gogh/tournesols.jpg")
    #expect(Site.url("monde/donnees/index.json").absoluteString == base + "monde/donnees/index.json")
}

@Test func lesTextesSontDansLesTroisLangues() {
    #expect(AppLanguage.fr.pick("Favoris", "Favourites", "Favoritos") == "Favoris")
    #expect(AppLanguage.en.pick("Favoris", "Favourites", "Favoritos") == "Favourites")
    #expect(AppLanguage.es.pick("Favoris", "Favourites", "Favoritos") == "Favoritos")
    let works = (("œuvre", "œuvres"), ("work", "works"), ("obra", "obras"))
    #expect(AppLanguage.fr.count(0, works.0, works.1, works.2) == "0 œuvre")
    #expect(AppLanguage.fr.count(1, works.0, works.1, works.2) == "1 œuvre")
    #expect(AppLanguage.fr.count(2, works.0, works.1, works.2) == "2 œuvres")
    #expect(AppLanguage.en.count(0, works.0, works.1, works.2) == "0 works")
    #expect(AppLanguage.en.count(1, works.0, works.1, works.2) == "1 work")
    #expect(AppLanguage.es.count(3, works.0, works.1, works.2) == "3 obras")
    #expect(AppLanguage.en.quote("monet") == "“monet”")
    #expect(CollectionCategory.display("Peinture", in: .en) == "Painting")
    #expect(CollectionCategory.display("Autres objets", in: .es) == "Otros objetos")
    #expect(CollectionCategory.display("Peinture", in: .fr) == "Peinture")
    #expect(CollectionCategory.display("Inconnue", in: .en) == "Inconnue")
}

@Test func laLangueChoisieDansLesReglagesPasseAvantCelleDeLAppareil() {
    // « auto » (ou rien) : la langue de l'appareil ; sinon celle choisie dans ARTEON.
    #expect(AppLanguage.from(preference: nil, device: ["en-GB"]) == .en)
    #expect(AppLanguage.from(preference: "auto", device: ["es-ES"]) == .es)
    #expect(AppLanguage.from(preference: "es", device: ["en-GB"]) == .es)
    #expect(AppLanguage.from(preference: "fr", device: ["en-US"]) == .fr)
    #expect(AppLanguage.from(preference: "de", device: ["fr-FR"]) == .de)
    #expect(AppLanguage.from(preference: "nl", device: ["nl-NL"]) == .fr)
    // Les noms d'artistes traduits sont rangés par langue : changer de langue n'en mélange pas.
    ArtistNames.learn(["Maître du réglage": "Maestro del ajuste"], in: .es)
    #expect(ArtistNames.label("Maître du réglage", in: .es) == "Maestro del ajuste")
    #expect(ArtistNames.label("Maître du réglage", in: .en) == "Maître du réglage")
}

@Test func lesLanguesAjouteesTraduisentDApresLeFrancais() {
    // Un texte de la table, un texte à trous (« %@ »), et un texte absent : l'anglais.
    #expect(AppLanguage.de.pick("Avant l'histoire", "Prehistory", "Prehistoria") == "Vorgeschichte")
    #expect(AppLanguage.it.pick("Réglages", "Settings", "Ajustes") != "Settings")
    let source = "Effacer les 12 favoris"
    let german = AppLanguage.de.pick(source, "Clear 12 favourites", "Borrar 12 favoritos")
    #expect(german.contains("12") && german != "Clear 12 favourites")
    #expect(AppLanguage.pt.pick("Un texte qui n'existe nulle part", "A text that exists nowhere", "Un texto") == "A text that exists nowhere")
    #expect(AppLanguage.de.count(3, ("œuvre", "œuvres"), ("work", "works"), ("obra", "obras")).hasSuffix("Werke"))
    #expect(AppLanguage.de.quote("Kuss") == "„Kuss“")
    #expect(centuryLabel(1850, in: .de) == "19. Jahrhundert")
    #expect(centuryLabel(1850, in: .it) == "XIX secolo")
}

/// Chaque catégorie des collections a son nom dans chaque langue ajoutée.
@Test func lesCategoriesSontTraduites() {
    for language in [AppLanguage.de, .it, .pt] {
        for name in CollectionCategory.names.keys { #expect(InterfaceText.translate(name, in: language) != nil, "\(name) (\(language))") }
    }
    #expect(CollectionCategory.display("Cartes et plans", in: .de) == "Karten und Pläne")
    #expect(CollectionCategory.display("Cartes et plans", in: .en) == "Maps and plans")
}

@Test func lesPaysDesMuseesSontTraduits() {
    #expect(localizedCountry("Royaume-Uni", in: .en) == "United Kingdom")
    #expect(localizedCountry("Pays-Bas", in: .es) == "Países Bajos")
    #expect(localizedCountry("Suède", in: .de) == "Schweden")
    #expect(localizedCountry("Nulle part", in: .en) == nil)
}
