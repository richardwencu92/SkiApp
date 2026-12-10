import Combine
import MapKit
import PhotosUI
import SwiftUI

struct TripLodgingView: View {
    let trip: SkiTrip
    let onSave: (TripLodging?) -> Bool

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access
    @State private var editor: Editor?

    private enum Editor: Hashable, Identifiable {
        case lodging(isNew: Bool)
        case room(LodgingRoomEditor)

        var id: Self { self }
    }

    private var canManageLodging: Bool { access?.isOrganizer != false || access?.ownsLodging == true }

    var body: some View {
        Group {
            if let lodging = trip.lodging {
                List {
                    if let photo = lodging.scannedCoverPhoto, let image = UIImage(data: photo) {
                        LodgingCoverPhoto(image: image)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    }
                    Section("Lodging Details") {
                        let carCount = (trip.rentals ?? []).filter { !$0.isSample }.count
                        Label(lodging.name, systemImage: "bed.double")
                        if !lodging.address.isEmpty {
                            Label(lodging.address, systemImage: "mappin.and.ellipse")
                                .textSelection(.enabled)
                        }
                        LodgingDoorCodeLabel(code: lodging.doorCode)
                            .textSelection(.enabled)
                        if lodging.isSkiInSkiOut == true {
                            Label("Ski-in/ski-out", systemImage: "figure.skiing.downhill")
                        }

                        if let capacity = lodging.parkingSpots {
                            let spotsLeft = max(0, capacity - carCount)
                            LabeledContent {
                                Text("\(spotsLeft) of \(capacity) available")
                            } label: {
                                Label("Parking Spots", systemImage: "parkingsign.circle")
                            }
                        }
                        Label(SkiTrip.dateLabel(from: lodging.checkIn, to: lodging.checkout, locale: locale),
                              systemImage: "calendar")
                        if let time = lodging.checkInTime {
                            LabeledContent("Check-in time", value: TripClock.label(time, locale: locale))
                        }
                        if let time = lodging.checkOutTime {
                            LabeledContent("Checkout time", value: TripClock.label(time, locale: locale))
                        }
                        if let capacity = lodging.parkingSpots, carCount > capacity {
                            Text("Extra parking needed for \(carCount - capacity) vehicles.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    TripCostSummary(
                        costs: trip.finalizedCosts.map { [$0.lodgingCents] } ?? [lodging.costCents],
                        capacity: trip.capacity,
                        finalizedCount: trip.finalizedCosts?.participantCount
                    )

                    LodgingRoomsSection(trip: trip, rooms: lodging.rooms ?? [], onEdit: { editor = .room($0) }) { rooms in
                        var updated = lodging
                        updated.rooms = rooms
                        return onSave(updated)
                    }

                    if !lodging.notes.isEmpty {
                        Section("Notes") {
                            Text(lodging.notes)
                        }
                    }
                }
                .peakTripList()
            } else {
                ContentUnavailableView {
                    Label("No lodging added", systemImage: "bed.double")
                } actions: {
                    Button("Add Lodging") { editor = .lodging(isNew: true) }
                        .buttonStyle(PeakPanelButtonStyle())
                }
                .peakPageBackground()
            }
        }
        .toolbar {
            if trip.lodging != nil && canManageLodging {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editor = .lodging(isNew: false) }
                }
            }
        }
        .sheet(item: $editor) { editor in
            Group {
                switch editor {
                case .lodging(let isNew):
                    TripLodgingForm(
                        lodging: trip.lodging ?? TripLodging(checkIn: trip.startDate, checkout: trip.endDate),
                        locale: locale,
                        isNew: isNew,
                        onDelete: !isNew && canManageLodging ? { onSave(nil) } : nil
                    ) { lodging in
                        guard isNew ? trip.lodging == nil : trip.lodging != nil && canManageLodging else { return false }
                        return onSave(lodging)
                    }
                case .room(let roomEditor):
                    roomForm(for: roomEditor)
                }
            }
            .presentationDetents([.large])
        }
    }

    @ViewBuilder
    private func roomForm(for editor: LodgingRoomEditor) -> some View {
        switch editor {
        case .add:
            LodgingRoomForm { name, counts in
                guard let counts else { return false }
                return saveRoom(id: nil, name: name, counts: counts)
            }
        case .edit(let id):
            if let room = trip.lodging?.rooms?.first(where: { $0.id == id }) {
                LodgingRoomForm(room: room) { name, counts in
                    saveRoom(id: id, name: name, counts: counts)
                }
            } else {
                ContentUnavailableView("Room No Longer Available", systemImage: "bed.double")
            }
        }
    }

    private func saveRoom(id: UUID?, name: String, counts: TripRoom.BedCounts?) -> Bool {
        guard canManageLodging, var lodging = trip.lodging else { return false }
        var rooms = lodging.rooms ?? []
        if let id {
            guard let index = rooms.firstIndex(where: { $0.id == id }) else { return false }
            if let counts {
                guard counts.sleepingSpots >= rooms[index].occupants.count else { return false }
                rooms[index].updateBedCounts(counts)
            }
            rooms[index].name = name
        } else if let counts {
            rooms.append(TripRoom(name: name, bedCounts: counts))
        } else {
            return false
        }
        lodging.rooms = rooms
        return onSave(lodging)
    }
}

private struct TripLodgingForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @State private var draft: TripLodging
    @State private var cost: String
    let locale: Locale
    @State private var showSaveError = false
    @State private var confirmDelete = false
    @State private var showDeleteError = false
    @State private var screenshot: PhotosPickerItem?
    @State private var scanningScreenshot = false
    @State private var scanMessage: LocalizedStringKey?

    let isNew: Bool
    let onDelete: (() -> Bool)?
    let onSave: (TripLodging) -> Bool

    init(lodging: TripLodging, locale: Locale, isNew: Bool, onDelete: (() -> Bool)?, onSave: @escaping (TripLodging) -> Bool) {
        _draft = State(initialValue: lodging)
        _cost = State(initialValue: TripCost.input(lodging.costCents, locale: locale))
        self.locale = locale
        self.isNew = isNew
        self.onDelete = onDelete
        self.onSave = onSave
    }

    private var parkingCount: Binding<Int> {
        Binding(
            get: { draft.parkingSpots ?? -1 },
            set: { draft.parkingSpots = $0 < 0 ? nil : $0 }
        )
    }

    private var trimmedDraft: TripLodging {
        var lodging = draft
        lodging.name = lodging.name.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.address = lodging.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = lodging.doorCode?.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.doorCode = code == "" ? nil : code
        lodging.notes = lodging.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        lodging.costCents = TripCost.cents(from: cost, locale: locale)
        return lodging
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $screenshot, matching: .images) {
                        Label("Upload Booking Screenshot", systemImage: "photo.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PeakPanelButtonStyle())
                    .disabled(scanningScreenshot)
                    if scanningScreenshot {
                        ProgressView("Reading screenshot…")
                    } else if let scanMessage {
                        Text(scanMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let photo = draft.scannedCoverPhoto, let image = UIImage(data: photo) {
                        LodgingCoverPhoto(image: image)
                        Button("Remove Photo", role: .destructive) { draft.scannedCoverPhoto = nil }
                    }
                }
                Section("Lodging Details") {
                    TextField("Property name", text: $draft.name)
                        .peakInputBox()
                    LodgingAddressField(address: $draft.address)
                    TextField("Door code (optional)", text: optionalText(\.doorCode))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .peakInputBox()
                    Toggle("Ski-in/ski-out", isOn: Binding(
                        get: { draft.isSkiInSkiOut == true },
                        set: { draft.isSkiInSkiOut = $0 }
                    ))
                    TripCountStepper(value: parkingCount, minimum: -1, maximum: TripCountLimit.parkingSpots) {
                        LabeledContent("Parking Spots") {
                            if let spots = draft.parkingSpots {
                                Text(spots, format: .number)
                            } else {
                                Text("Not set")
                            }
                        }
                    }
                    TripDateRangeField(
                        start: $draft.checkIn,
                        end: $draft.checkout,
                        title: "Check-in and Check-out",
                        calendarTitle: "Stay Dates"
                    )
                    TripTimeField(time: optionalText(\.checkInTime), title: "Check-in time", allowsClear: true)
                    TripTimeField(time: optionalText(\.checkOutTime), title: "Checkout time", allowsClear: true)
                }

                TripCostField(cost: $cost, locale: locale, isRequired: isNew)
                TripPayerPicker(payerID: $draft.payerID, defaultPayer: "Lodging Owner")

                Section("Notes") {
                    TextField("Parking, check-in instructions, or other details", text: $draft.notes, axis: .vertical)
                        .peakInputBox()
                        .keyboardDoneToolbar()
                }
                if onDelete != nil {
                    Section {
                        Button("Delete Lodging", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .peakTripList()
            .navigationTitle(Text(isNew ? "Add Lodging" : "Edit Lodging"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if onSave(trimmedDraft) {
                            dismiss()
                        } else {
                            showSaveError = true
                        }
                    }
                    .disabled(scanningScreenshot || trimmedDraft.name.isEmpty || draft.checkout < draft.checkIn || !TripCost.isValid(cost, locale: locale, required: isNew))
                }
            }
            .task(id: screenshot) {
                if let screenshot { await scan(screenshot) }
            }
            .alert("Couldn’t Save Lodging", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            }
            .alert("Delete Lodging?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Lodging", role: .destructive) {
                    if onDelete?() == true { dismiss() } else { showDeleteError = true }
                }
            } message: {
                Text("This removes the lodging, rooms, and room assignments from the trip.")
            }
            .alert("Couldn’t Delete Lodging", isPresented: $showDeleteError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func optionalText(_ field: WritableKeyPath<TripLodging, String?>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: field] ?? "" },
            set: { draft[keyPath: field] = $0.isEmpty ? nil : $0 }
        )
    }

    private func scan(_ selection: PhotosPickerItem) async {
        scanningScreenshot = true
        scanMessage = nil
        defer {
            scanningScreenshot = false
            screenshot = nil
        }
        do {
            guard let data = try await selection.loadTransferable(type: Data.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let scan = try await BookingScreenshotText.scan(data, extractsPhoto: true)
            try Task.checkCancellation()
            let imported = LodgingScreenshotImport(text: scan.text, checkInReference: draft.checkIn,
                                                    checkOutReference: draft.checkout, calendar: calendar)
            guard imported.hasDetails else {
                scanMessage = "Couldn’t find lodging details. Try a screenshot of the booking summary."
                return
            }
            if let name = imported.name { draft.name = name }
            if let address = imported.address { draft.address = address }
            if let checkIn = imported.checkIn { draft.checkIn = checkIn }
            if let checkOut = imported.checkOut { draft.checkout = checkOut }
            if let time = imported.checkInTime { draft.checkInTime = time }
            if let time = imported.checkOutTime { draft.checkOutTime = time }
            if let photo = scan.photo { draft.scannedCoverPhoto = photo }
            if let total = imported.total, let cents = TripCost.cents(from: total, locale: Locale(identifier: "en_US")) {
                cost = TripCost.input(cents, locale: locale)
            }
            scanMessage = "Review the imported lodging details before saving."
        } catch is CancellationError {
            return
        } catch {
            scanMessage = "Couldn’t read this screenshot."
        }
    }
}

private struct LodgingCoverPhoto: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Lodging Photo")
    }
}

private struct LodgingAddressField: View {
    @Binding var address: String
    @FocusState private var focused: Bool
    @StateObject private var suggestions = LodgingAddressSuggestions()

    private var query: String {
        focused ? address.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    var body: some View {
        TextField("Address", text: $address, axis: .vertical)
            .peakInputBox()
            .textContentType(.fullStreetAddress)
            .focused($focused)
            .keyboardDoneToolbar(focus: $focused)
            .onChange(of: query) { _, value in suggestions.search(value) }
            .onDisappear { suggestions.search("") }

        if focused {
            ForEach(suggestions.matches.prefix(5), id: \.self) { match in
                Button {
                    address = [match.title, match.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
                    focused = false
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(match.title)
                        if !match.subtitle.isEmpty {
                            Text(match.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

private final class LodgingAddressSuggestions: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var matches: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.resultTypes = .address
        completer.delegate = self
    }

    func search(_ query: String) {
        matches = []
        guard query.count >= 3 else {
            completer.cancel()
            completer.queryFragment = ""
            return
        }
        completer.queryFragment = query
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard completer.queryFragment.count >= 3 else { return }
        matches = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        matches = []
    }
}


struct LodgingDoorCodeLabel: View {
    let code: String?

    var body: some View {
        if let code, !code.isEmpty {
            Label("Door code: \(code)", systemImage: "key")
        }
    }
}
