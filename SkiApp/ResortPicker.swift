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

    private struct Resort: Identifiable {
        let name: String
        let region: String

        var id: String { name }
    }

    private let epic: [Resort] = [
        Resort(name: "Heavenly", region: "CA / NV"),
        Resort(name: "Kirkwood", region: "CA"),
        Resort(name: "Northstar California", region: "CA"),
        Resort(name: "Stevens Pass", region: "WA"),
        Resort(name: "Whistler Blackcomb", region: "BC"),
    ]

    private let ikon: [Resort] = [
        Resort(name: "Alyeska Resort", region: "AK"),
        Resort(name: "Big Bear Mountain Resort", region: "CA"),
        Resort(name: "Crystal Mountain", region: "WA"),
        Resort(name: "Cypress Mountain", region: "BC"),
        Resort(name: "June Mountain", region: "CA"),
        Resort(name: "Mammoth Mountain", region: "CA"),
        Resort(name: "Mt. Bachelor", region: "OR"),
        Resort(name: "Palisades Tahoe", region: "CA"),
        Resort(name: "Panorama Mountain Resort", region: "BC"),
        Resort(name: "RED Mountain", region: "BC"),
        Resort(name: "Revelstoke Mountain Resort", region: "BC"),
        Resort(name: "Sierra-at-Tahoe", region: "CA"),
        Resort(name: "SilverStar Mountain Resort", region: "BC"),
        Resort(name: "Snow Valley", region: "CA"),
        Resort(name: "Sun Peaks Resort", region: "BC"),
        Resort(name: "The Summit at Snoqualmie", region: "WA"),
    ]

    private var trimmedCustomName: String {
        customName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        List {
            resortSection("Epic Pass", resorts: epic)
            resortSection("Ikon Pass", resorts: ikon)
            Section {
                Button("Enter resort manually") {
                    let isListed = (epic + ikon).contains { $0.name == selection }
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
    private func resortSection(_ title: LocalizedStringKey, resorts: [Resort]) -> some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = resorts.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) || $0.region.localizedStandardContains(query)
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
