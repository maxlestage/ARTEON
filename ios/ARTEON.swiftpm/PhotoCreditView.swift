import SwiftUI

/// Le crédit d'une image de Wikimedia Commons, sous le cartel : son auteur, sa licence et la page
/// du fichier. Rien pour une image qui vient d'un musée (sa licence est déjà écrite).
struct PhotoCreditView: View {
    let image: String?

    @State private var credit: PhotoCredit?

    var body: some View {
        if let file = PhotoCredit.file(of: image), let page = PhotoCredit.page(of: file) {
            VStack(alignment: .leading, spacing: 4) {
                if let credit {
                    Text(L("Image : \(credit.line)", "Image: \(credit.line)", "Imagen: \(credit.line)"))
                        .foregroundStyle(.secondary)
                    if let licence = credit.licencePage {
                        Link(L("Le texte de la licence", "The licence text", "El texto de la licencia"), destination: licence)
                    }
                }
                Link(L("L'image sur Wikimedia Commons", "The image on Wikimedia Commons", "La imagen en Wikimedia Commons"), destination: page)
            }
            .font(.caption)
            .task(id: file) {
                credit = nil
                credit = await PhotoCredit.load(file)
            }
        }
    }
}
