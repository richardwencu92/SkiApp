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
            .peakSelectionBox()
        }
        .navigationLinkIndicatorVisibility(.hidden)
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
            ForEach(USResortRegion.allCases) { region in
                resortSection(region)
            }
            Section {
                Button("Enter resort manually") {
                    let isListed = ResortCatalog.usResorts.values.contains { resorts in
                        resorts.contains { $0.name == selection }
                    }
                    customName = isListed ? "" : selection
                    showingCustomEntry = true
                }
            }
        }
        .peakTripList()
        .navigationTitle("Choose a resort")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search resorts")
        .alert("Enter resort manually", isPresented: $showingCustomEntry) {
            TextField("Resort name", text: $customName)
                .submitLabel(.done)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                select(trimmedCustomName)
            }
            .disabled(trimmedCustomName.isEmpty)
        }
    }

    @ViewBuilder
    private func resortSection(_ region: USResortRegion) -> some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = ResortCatalog.usResorts[region, default: []].filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.region.localizedStandardContains(query) ||
                $0.aliases.contains { $0.localizedStandardContains(query) } ||
                (ResortCatalog.passNetwork(for: $0)?.label.localizedStandardContains(query) ?? false)
        }
        if !matches.isEmpty {
            Section(LocalizedStringKey(region.rawValue)) {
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
                            if let pass = ResortCatalog.passNetwork(for: resort) {
                                Text(pass.label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.thinMaterial, in: Rectangle())
                            }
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
        let region = ResortCatalog.region(for: resort) ?? resolvedRegion
        let officialMap = ResortCatalog.trailMap(for: resort)

        HStack {
            Label {
                Text(region.map { "\(resort), \($0)" } ?? resort)
            } icon: {
                Image(systemName: "mountain.2")
            }

            Spacer(minLength: 8)

            if let url = officialMap ?? trailMapSearchURL {
                Link(destination: url) {
                    Label(officialMap == nil ? "Find Trail Map" : "Trail Map", systemImage: "map")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
        .task(id: resort) {
            resolvedRegion = nil
            guard ResortCatalog.region(for: resort) == nil,
                  let match = try? await ResortCatalog.findResort(resort),
                  !Task.isCancelled else { return }
            resolvedRegion = match.placemark.administrativeArea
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
