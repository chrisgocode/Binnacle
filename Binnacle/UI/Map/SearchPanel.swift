import MapKit
import SwiftUI

struct SearchPanel: View {
    @Environment(AppModel.self) private var app
    @Bindable var search: PlaceSearch
    var close: () -> Void
    @FocusState private var focus: Bool
    private struct Category {
        var title: String
        var symbol: String
        var query: String
    }

    private static let categories = [
        Category(title: "Fuel", symbol: "fuelpump.fill", query: "Gas station"),
        Category(title: "Charging", symbol: "bolt.car.fill", query: "EV charging"),
        Category(title: "Parking", symbol: "parkingsign", query: "Parking"),
        Category(title: "Coffee", symbol: "cup.and.saucer.fill", query: "Coffee"),
        Category(title: "Food", symbol: "fork.knife", query: "Restaurant"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").fontWeight(.semibold)
                TextField("Place or address", text: $search.text)
                    .font(.headline)
                    .focused($focus)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit {
                        Task { await search.find(search.text, near: app.hub.fix?.coordinate) }
                    }
                if search.busy { ProgressView() }
                Button {
                    search.text = ""
                    close()
                } label: {
                    Image(systemName: "xmark").frame(width: 40, height: 44)
                }.accessibilityLabel("Close search")
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .frame(height: 54)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if search.text.isEmpty && search.places.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Self.categories, id: \.title) { category in
                                Button {
                                    Task { await search.find(category.query, near: app.hub.fix?.coordinate) }
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: category.symbol)
                                            .font(.system(size: 18))
                                            .frame(height: 22)
                                        Text(category.title).font(.caption)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 60)
                                    .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
                                }.buttonStyle(PressStyle())
                            }
                        }.padding(12)
                        if let home = app.settings.prefs.home {
                            row("Home", home.name, "house.fill") { go(.init(home)) }
                        }
                        if let work = app.settings.prefs.work {
                            row("Work", work.name, "briefcase.fill") { go(.init(work)) }
                        }
                        ForEach(app.settings.prefs.recents) { result in
                            row(result.name, result.subtitle, "clock") { go(.init(result)) }
                        }
                    } else if !search.places.isEmpty {
                        ForEach(Array(search.places.enumerated()), id: \.offset) { _, place in
                            row(
                                place.name,
                                place.subtitle,
                                "mappin",
                                app.hub.fix.map {
                                    app.units.distanceText(
                                        MKMapPoint($0.coordinate).distance(to: MKMapPoint(place.coordinate))
                                    )
                                }
                            ) { go(place) }
                        }
                    } else {
                        ForEach(search.results, id: \.self) { result in
                            row(result.title, result.subtitle, "mappin") {
                                Task { if let destination = await search.resolve(result) { go(destination) } }
                            }
                        }
                    }
                    if search.failed {
                        Text("Nothing found. Check your connection or try another name.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.dim)
                            .padding(18)
                    }
                }
            }
            .frame(maxHeight: 400)
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(Theme.ink)
        .floating(22)
        .onAppear { focus = true }
    }

    private func go(_ destination: Destination) {
        focus = false
        close()
        search.text = ""
        app.navigate(to: destination)
    }

    private func row(
        _ title: String,
        _ subtitle: String,
        _ symbol: String,
        _ distance: String? = nil,
        _ action: @escaping () -> Void
    )
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.dim)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.medium))
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.dim)
                    }
                }.lineLimit(1)
                Spacer(minLength: 0)
                if let distance {
                    Text(distance)
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 58)
            .contentShape(.rect)
        }.buttonStyle(PressStyle())
    }
}
