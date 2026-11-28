import MapKit
import SwiftUI

struct LocationSidebar: View {
    let model: AppModel

    @State private var query = ""
    @State private var completer = LocationSearchCompleter()
    @State private var searchError: String?
    @FocusState private var listFocused: Bool

    var body: some View {
        List {
            if query.isEmpty {
                locations
            } else {
                searchResults
            }
        }
        .focused($listFocused)
        .searchable(text: $query, placement: .sidebar, prompt: "Search city or place")
        .onChange(of: query) {
            completer.update(query: query)
        }
        .onSubmit(of: .search) {
            if let first = completer.results.first {
                Task { await select(first.completion) }
            }
        }
        .onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.downArrow) { step(1) }
        .onDeleteCommand {
            if case .favorite(let id) = model.selection {
                model.removeFavorite(id: id)
            }
        }
        .alert(
            "Place Unavailable",
            isPresented: Binding(get: { searchError != nil }, set: { if !$0 { searchError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(searchError ?? "")
        }
        .task {
            await model.loadAllWeather()
        }
    }

    @ViewBuilder
    private var locations: some View {
        card(for: .gps)

        ForEach(model.favoritesStore.favorites) { favorite in
            card(for: .favorite(favorite))
                .contextMenu {
                    Button("Remove from Favorites", systemImage: "trash", role: .destructive) {
                        model.removeFavorite(id: favorite.id)
                    }
                }
        }
        .onMove { source, destination in
            model.favoritesStore.move(from: source, to: destination)
        }

        if model.favoritesStore.favorites.isEmpty {
            Text("Search for a place to add it here.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
                .padding(.top, 4)
        }
    }

    private func card(for location: WeatherLocation) -> some View {
        let id: WeatherPageID = switch location {
        case .gps: .gps
        case .favorite(let favorite): .favorite(favorite.id)
        }
        return LocationSidebarRow(
            name: model.name(for: location),
            isCurrentLocation: location == .gps,
            isSelected: model.selection == id,
            coordinate: model.coordinate(for: location),
            weather: model.weather(for: location)
        )
        .onTapGesture { choose(id) }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 3, leading: -6, bottom: 3, trailing: -6))
    }

    @ViewBuilder
    private var searchResults: some View {
        Section("Places in Finland") {
            ForEach(completer.results) { result in
                Button {
                    Task { await select(result.completion) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.completion.title)
                        if !result.completion.subtitle.isEmpty {
                            Text(result.completion.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if completer.results.isEmpty, query.count >= 2 {
                Text("No matching places.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func choose(_ id: WeatherPageID) {
        model.selection = id
        listFocused = true
    }

    private func step(_ delta: Int) -> KeyPress.Result {
        guard query.isEmpty else { return .ignored }
        model.selectAdjacent(delta, wraps: false)
        return .handled
    }

    private func select(_ completion: MKLocalSearchCompletion) async {
        do {
            let favorite = try await LocationSearch.favorite(for: completion)
            model.addFavorite(favorite)
            query = ""
        } catch {
            searchError = error.localizedDescription
        }
    }
}
