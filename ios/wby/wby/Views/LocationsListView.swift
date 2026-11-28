import CoreLocation
import MapKit
import SwiftUI

struct LocationsListView: View {
    let favoritesStore: FavoritesStore
    let weatherStore: WeatherStore
    let currentLocationName: String?
    let currentCoordinate: CLLocationCoordinate2D?
    let onSelect: (FavoriteLocation?) -> Void
    let disableAutoLoad: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var searchErrorMessage = ""
    @State private var showingSearchError = false
    @State private var completer = LocationSearchCompleter()
    @State private var editMode: EditMode

    init(
        favoritesStore: FavoritesStore,
        weatherStore: WeatherStore,
        currentLocationName: String?,
        currentCoordinate: CLLocationCoordinate2D?,
        onSelect: @escaping (FavoriteLocation?) -> Void,
        previewEditing: Bool = false,
        disableAutoLoad: Bool = false
    ) {
        self.favoritesStore = favoritesStore
        self.weatherStore = weatherStore
        self.currentLocationName = currentLocationName
        self.currentCoordinate = currentCoordinate
        self.onSelect = onSelect
        self.disableAutoLoad = disableAutoLoad
        self._editMode = State(initialValue: previewEditing ? .active : .inactive)
    }

    private var backgroundColor: Color {
        Color(red: 0.07, green: 0.07, blue: 0.10)
    }

    var body: some View {
        NavigationStack {
            Group {
                if searchText.isEmpty {
                    favoritesList
                } else {
                    searchResultsList
                }
            }
            .scrollContentBackground(.hidden)
            .background { backgroundColor.ignoresSafeArea() }
            .environment(\.editMode, $editMode)
            .searchable(text: $searchText, prompt: "Search city or place")
            .onChange(of: searchText) {
                completer.update(query: searchText)
            }
            .navigationTitle("Weather")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if editMode == .inactive && !favoritesStore.favorites.isEmpty && searchText.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Edit") {
                            withAnimation { editMode = .active }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if editMode == .active {
                        Button {
                            withAnimation { editMode = .inactive }
                        } label: {
                            Image(systemName: "checkmark.circle")
                                .font(.title2)
                                .symbolRenderingMode(.monochrome)
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .alert("Place Unavailable", isPresented: $showingSearchError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(searchErrorMessage)
        }
        .task {
            guard !disableAutoLoad else { return }
            await loadWeathers()
        }
    }

    // MARK: - Lists

    private var favoritesList: some View {
        List {
            Section {
                locationCard(
                    name: currentLocationName ?? "My Location",
                    isMyLocation: true,
                    weather: currentCoordinate.flatMap { weatherStore.entry(for: $0)?.weather }
                )
                .contentShape(Rectangle())
                .onTapGesture { onSelect(nil); dismiss() }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .moveDisabled(true)
                .deleteDisabled(true)
            }

            Section {
                ForEach(favoritesStore.favorites) { favorite in
                    locationCard(
                        name: favorite.name,
                        isMyLocation: false,
                        weather: weatherStore.entry(for: favorite.coordinate)?.weather
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard editMode == .inactive else { return }
                        onSelect(favorite)
                        dismiss()
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
                .onMove { from, to in
                    favoritesStore.move(from: from, to: to)
                }
                .onDelete { offsets in
                    favoritesStore.remove(at: offsets)
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
    }

    private var searchResultsList: some View {
        List {
            ForEach(completer.results) { result in
                searchResultRow(result.completion)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Cards

    private func locationCard(name: String, isMyLocation: Bool, weather: WeatherResponse?) -> some View {
        let scene = WeatherSymbols.scene(for: weather)
        return ZStack(alignment: .leading) {
            LinearGradient(
                colors: scene.gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name)
                            .font(.title2).bold()
                            .foregroundStyle(.white)
                        if isMyLocation {
                            Label("My Location", systemImage: "location.fill")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Spacer()
                    if let temp = weather?.current.resolvedTemperature {
                        Text("\(temp.displayText())°")
                            .font(.system(size: 52, weight: .light))
                            .foregroundStyle(.white)
                            .offset(y: -4)
                    }
                }

                Spacer()

                HStack {
                    if let condition = WeatherSymbols.conditionDescription(from: weather) {
                        Text(condition)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                    if let high = weather?.dailyForecast.first?.high,
                       let low = weather?.dailyForecast.first?.low
                    {
                        Text("H:\(high.displayText())°  L:\(low.displayText())°")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 120)
    }

    private func searchResultRow(_ completion: MKLocalSearchCompletion) -> some View {
        Button {
            Task { await select(completion) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(completion.title)
                        .font(.body)
                        .foregroundStyle(.white)
                    if !completion.subtitle.isEmpty {
                        Text(completion.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Data loading

    private func loadWeathers() async {
        let coordinates = (currentCoordinate.map { [$0] } ?? []) + favoritesStore.favorites.map(\.coordinate)
        await withTaskGroup(of: Void.self) { group in
            for coordinate in coordinates {
                group.addTask { _ = try? await weatherStore.load(coordinate) }
            }
        }
    }

    private func select(_ completion: MKLocalSearchCompletion) async {
        do {
            let favorite = try await LocationSearch.favorite(for: completion)
            onSelect(favoritesStore.add(favorite))
            dismiss()
        } catch {
            searchErrorMessage = error.localizedDescription
            showingSearchError = true
        }
    }
}

// MARK: - Preview

#Preview {
    let store = LocationsListPreviewFixture.makeStore()

    LocationsListView(
        favoritesStore: store,
        weatherStore: LocationsListPreviewFixture.makeWeatherStore(store),
        currentLocationName: "Helsinki",
        currentCoordinate: CLLocationCoordinate2D(
            latitude: FavoriteLocation.previewHelsinki.latitude,
            longitude: FavoriteLocation.previewHelsinki.longitude
        ),
        onSelect: { _ in },
        disableAutoLoad: true
    )
}

#Preview("Edit Mode") {
    let store = LocationsListPreviewFixture.makeStore()

    LocationsListView(
        favoritesStore: store,
        weatherStore: LocationsListPreviewFixture.makeWeatherStore(store),
        currentLocationName: "Helsinki",
        currentCoordinate: CLLocationCoordinate2D(
            latitude: FavoriteLocation.previewHelsinki.latitude,
            longitude: FavoriteLocation.previewHelsinki.longitude
        ),
        onSelect: { _ in },
        previewEditing: true,
        disableAutoLoad: true
    )
}

private enum LocationsListPreviewFixture {
    static func makeStore() -> FavoritesStore {
        FavoritesStore(
            initialFavorites: [
                .previewTampere,
                .previewTurku,
            ],
            persistenceEnabled: false
        )
    }

    static func makeWeatherStore(_ favorites: FavoritesStore) -> WeatherStore {
        let sample = PreviewData.makeSample()
        return WeatherStore(seed: [(FavoriteLocation.previewHelsinki.coordinate, sample)]
            + favorites.favorites.map { ($0.coordinate, sample) })
    }
}
