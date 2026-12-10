import SwiftUI

struct CommunalItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = ""
    var broughtBy = ""
    var broughtByID: String?
}

struct CommunalItemContributor {
    let id: String
    let name: String
    let photo: Data
}

enum CommunalItemChange {
    case add(CommunalItem)
    case edit(CommunalItem, original: CommunalItem)
    case remove(String)

    func apply(to items: inout [CommunalItem]) -> Bool {
        switch self {
        case .add(let item):
            items.append(item)
        case .edit(let item, let original):
            guard let index = items.firstIndex(where: { $0.id == original.id }) else { return false }
            if item.name != original.name { items[index].name = item.name }
        case .remove(let id):
            items.removeAll { $0.id == id }
        }
        return true
    }
}

struct CommunalItemsSection: View {
    let items: [CommunalItem]?
    let contributor: CommunalItemContributor
    let contributors: [CommunalItemContributor]
    var retry: (() -> Void)? = nil
    let save: (CommunalItemChange) async throws -> Void

    @State private var original: CommunalItem?
    @State private var draft: CommunalItem?
    @State private var saving = false
    @State private var saveFailed = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        Section("Communal Items") {
            if let retry {
                Text("Couldn’t Load Communal Items").foregroundStyle(.secondary)
                Button("Try Again", action: retry)
                    .tint(PeakTheme.pine)
            } else if let items {
                ForEach(items) { item in
                    if original?.id == item.id {
                        editor
                    } else {
                        Button {
                            beginEditing(item)
                        } label: {
                            LabeledContent {
                                Image(systemName: "pencil")
                                    .foregroundStyle(draft == nil ? PeakTheme.pine : Color.secondary)
                                    .accessibilityHidden(true)
                            } label: {
                                Text(verbatim: item.name)
                                attribution(for: item)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(draft != nil)
                        .accessibilityHint("Edit item")
                    }
                }
                if draft != nil && (original == nil || !items.contains { $0.id == original?.id }) {
                    editor
                }
                if draft == nil {
                    Button("Add Item", systemImage: "plus") { beginEditing(nil) }
                        .tint(PeakTheme.pine)
                }
            } else {
                ProgressView()
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Item", text: Binding(get: { draft?.name ?? "" }, set: { draft?.name = $0 }))
                .focused($nameFocused)
                .peakInputBox()
            if saveFailed {
                Text("Couldn’t save changes.").font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button("Cancel") { draft = nil; original = nil }
                Spacer()
                if let original {
                    Button("Remove", role: .destructive) { submit(.remove(original.id)) }
                }
                Button("Save") {
                    guard let item = cleanedDraft else { return }
                    submit(original.map { .edit(item, original: $0) } ?? .add(item))
                }
                .tint(PeakTheme.pine)
                .disabled(cleanedDraft == nil)
            }
            .buttonStyle(.borderless)
        }
        .disabled(saving)
        .padding(.vertical, 4)
    }

    private var cleanedDraft: CommunalItem? {
        guard var item = draft else { return nil }
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.name.isEmpty, item.name.utf8.count <= 120 else { return nil }
        return item
    }

    @ViewBuilder
    private func attribution(for item: CommunalItem) -> some View {
        let person = item.broughtByID == contributor.id ? contributor : contributors.first { $0.id == item.broughtByID }
        let name = person?.name.isEmpty == false ? person?.name ?? item.broughtBy : item.broughtBy
        if !name.isEmpty {
            HStack(spacing: 6) {
                ProfileAvatar(photoData: person?.photo ?? Data(), size: 24, name: name)
                    .accessibilityHidden(true)
                Text(verbatim: name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func beginEditing(_ item: CommunalItem?) {
        original = item
        let name = contributor.name.isEmpty ? String(localized: "Participant") : contributor.name
        draft = item ?? CommunalItem(broughtBy: String(name.prefix(120)), broughtByID: contributor.id)
        saveFailed = false
        nameFocused = true
    }

    private func submit(_ change: CommunalItemChange) {
        guard !saving else { return }
        saving = true
        saveFailed = false
        Task {
            defer { saving = false }
            do {
                try await save(change)
                draft = nil
                original = nil
            } catch {
                saveFailed = true
            }
        }
    }
}
