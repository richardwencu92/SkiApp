import MapKit
import SwiftUI

struct ResortField: View {
    @Binding var resort: String

    var body: some View {
        NavigationLink {
            ResortPicker(selection: $resort)
        } label: {
            LabeledContent {
                if resort.isEmpty {
                    Text("Choose a resort")
                } else {
                    Text(resort)
                }
            } label: {
                Text("Ski resort")
            }
        }
    }
}

private struct ResortPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var search = ""
    @State private var customName = ""
    @State private var showingCustomEntry = false

    private var trimmedCustomName: String {
        customName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        List {
            resortSection("Epic Pass", resorts: ResortCatalog.epic)
            resortSection("Ikon Pass", resorts: ResortCatalog.ikon)
            Section {
                Button("Enter resort manually") {
                    let isListed = (ResortCatalog.epic + ResortCatalog.ikon).contains { $0.name == selection }
                    customName = isListed ? "" : selection
                    showingCustomEntry = true
                }
            }
        }
        .peakPageBackground()
        .navigationTitle("Choose a resort")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search resorts")
        .alert("Enter resort manually", isPresented: $showingCustomEntry) {
            TextField("Resort name", text: $customName)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                select(trimmedCustomName)
            }
            .disabled(trimmedCustomName.isEmpty)
        }
    }

    @ViewBuilder
    private func resortSection(_ title: LocalizedStringKey, resorts: [ListedSkiResort]) -> some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = resorts.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.region.localizedStandardContains(query) ||
                $0.aliases.contains { $0.localizedStandardContains(query) }
        }
        if !matches.isEmpty {
            Section(title) {
                ForEach(matches) { resort in
                    Button {
                        select(resort.name)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(resort.name)
                                    .foregroundStyle(.primary)
                                Text(resort.region)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if resort.name == selection {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(resort.name == selection ? .isSelected : [])
                }
            }
        }
    }

    private func select(_ name: String) {
        selection = name
        dismiss()
    }
}

struct ResortDetailRows: View {
    let resort: String
    @State private var resolvedRegion: String?

    var body: some View {
        Label {
            Text((ResortCatalog.region(for: resort) ?? resolvedRegion).map { "\(resort), \($0)" } ?? resort)
        } icon: {
            Image(systemName: "mountain.2")
        }
        .task(id: resort) {
            resolvedRegion = nil
            guard ResortCatalog.region(for: resort) == nil,
                  let match = try? await ResortCatalog.findResort(resort),
                  !Task.isCancelled else { return }
            resolvedRegion = match.placemark.administrativeArea
        }

        if let url = ResortCatalog.trailMap(for: resort) {
            Link(destination: url) {
                Label("Trail Map", systemImage: "map")
            }
        } else {
            if let url = trailMapSearchURL {
                Link(destination: url) {
                    Label("Find Trail Map", systemImage: "map")
                }
            }
        }
    }
    private var trailMapSearchURL: URL? {
        var search = URLComponents()
        search.scheme = "https"
        search.host = "www.google.com"
        search.path = "/search"
        search.queryItems = [URLQueryItem(name: "q", value: resort + " ski resort official trail map")]
        return search.url
    }
}
