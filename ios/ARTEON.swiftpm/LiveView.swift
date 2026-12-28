import SwiftUI

/// Le direct : ce que l'application est en train de recevoir des musées, ou l'heure de sa
/// dernière visite. Elle y retourne toutes les cinq minutes tant qu'elle est ouverte
/// (CatalogueStore.followLive).
struct LiveBar: View {
    @Environment(CatalogueStore.self) private var store

    private enum Status { case receiving, checking, upToDate, offline }

    private var status: Status {
        if store.loadingCollections { return store.harvest.received > 0 ? .receiving : .checking }
        return store.offline || store.collectionsError ? .offline : store.checkedAt == nil ? .checking : .upToDate
    }

    var body: some View {
        let status = self.status
        HStack(spacing: 12) {
            Image(systemName: status == .offline ? "wifi.slash" : status == .upToDate ? "checkmark.circle.fill" : "dot.radiowaves.left.and.right")
                .font(.title3.weight(.semibold))
                .foregroundStyle(color(status))
                .symbolEffect(.variableColor.iterative, isActive: status == .receiving || status == .checking)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(status))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(store.harvest.received)))
                Text(detail(status))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if store.arrivedToday > 0 {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("+\(store.arrivedToday.formatted())")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.green)
                        .contentTransition(.numericText(value: Double(store.arrivedToday)))
                    Text(L("aujourd'hui", "today", "hoy"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.card, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(color(status).opacity(status == .receiving ? 0.6 : 0.2)))
        .animation(.snappy, value: status)
        .animation(.snappy, value: store.harvest.received)
        .accessibilityElement(children: .combine)
    }

    private func color(_ status: Status) -> Color {
        switch status {
        case .receiving: .red
        case .checking: .orange
        case .upToDate: .green
        case .offline: .gray
        }
    }

    private func title(_ status: Status) -> String {
        switch status {
        case .receiving:
            let n = store.harvest.received.formatted()
            return L("En direct · +\(n) œuvres", "Live · +\(n) works", "En directo · +\(n) obras")
        case .checking: return L("En direct · visite des musées…", "Live · visiting the museums…", "En directo · visita a los museos…")
        case .upToDate: return L("En direct · à jour", "Live · up to date", "En directo · al día")
        case .offline: return L("Les musées ne répondent pas", "The museums are not responding", "Los museos no responden")
        }
    }

    private func detail(_ status: Status) -> String {
        switch status {
        case .receiving: return store.harvest.museum ?? ""
        case .checking: return L("L'application cherche les nouvelles œuvres", "The app is looking for new works", "La aplicación busca nuevas obras")
        case .upToDate:
            let time = (store.checkedAt ?? Date()).formatted(date: .omitted, time: .shortened)
            return L("Musées vérifiés à \(time)", "Museums checked at \(time)", "Museos comprobados a las \(time)")
        case .offline:
            return L("Nouvel essai dans quelques minutes ; tout ce qui est gardé reste visible",
                     "Trying again in a few minutes; everything saved stays available",
                     "Nuevo intento en unos minutos; todo lo guardado sigue visible")
        }
    }
}

/// La place des œuvres du monde, tant qu'elles se préparent : à l'ouverture, quelques secondes.
struct WorldComing: View {
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(L("Les œuvres des musées du monde arrivent…", "The works of the world's museums are on their way…", "Llegan las obras de los museos del mundo…"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

/// Les dernières œuvres arrivées : elles entrent une à une par la gauche, au fil de la moisson.
struct ArrivalsRow: View {
    @Environment(CatalogueStore.self) private var store

    var body: some View {
        if !store.arrivals.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(L("Elles viennent d'arriver", "Just arrived", "Acaban de llegar"))
                    .padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.arrivals) { work in
                            NavigationLink(value: Route.collectionWork(work.id)) {
                                CollectionCard(work: work).frame(width: 170)
                            }
                            .buttonStyle(.plain)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .animation(.snappy, value: store.arrivals.map(\.id))
        }
    }
}
