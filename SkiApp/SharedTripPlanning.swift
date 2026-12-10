import CryptoKit
import FirebaseFirestore
import Foundation

struct SharedTripPlanning: Codable {
    var revision = 0
    var flights: [String: TripFlights] = [:]
    var cars: [String: [TripRental]] = [:]
    var lodging: TripLodging?
    var roomClaims: [String: String] = [:]
    var carClaims: [String: String] = [:]
    var gear: [String: [TripGearOffer]] = [:]
    var gearClaims: [String: [String]] = [:]

    nonisolated static func personID(_ uid: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(uid.utf8)))
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    var driverUserIDs: Set<String> {
        Set(cars.keys.filter { cars[$0]?.isEmpty == false })
    }

    var rentals: [TripRental] {
        let drivers = driverUserIDs
        let passengers = carClaims.filter { !drivers.contains($0.key) }
        return cars.sorted { $0.key < $1.key }.flatMap(\.value).map { car in
            var car = car
            car.passengerIDs = occupants(of: car.id, claims: passengers)
            return car
        }
    }

    var property: TripLodging? {
        guard var lodging else { return nil }
        lodging.rooms = lodging.rooms?.map { room in
            var room = room
            room.occupants = occupants(of: room.id, claims: roomClaims)
            return room
        }
        return lodging
    }

    func expenseCharges(for trip: SharedTrip) -> [TripReimbursements.Charge] {
        let members = Set(trip.memberIDs)
        var charges: [TripReimbursements.Charge] = []
        if let lodging, let cost = lodging.costCents {
            let payer = lodging.payerID.flatMap { members.contains($0) ? $0 : nil }
                ?? lodging.ownerID.flatMap { members.contains($0) ? $0 : nil } ?? trip.organizerID
            charges.append(.init(cents: cost, payerID: payer, splitIDs: trip.memberIDs))
        }
        for (driver, rentals) in cars where members.contains(driver) {
            for rental in rentals where !rental.isSample {
                guard let cost = rental.costCents else { continue }
                let payer = rental.payerID.flatMap { members.contains($0) ? $0 : nil } ?? driver
                charges.append(.init(cents: cost, payerID: payer, splitIDs: trip.memberIDs))
            }
        }
        return charges
    }

    var offers: [TripGearOffer] {
        gear.sorted { $0.key < $1.key }.flatMap { owner, offers in
            offers.map { offer in
                var offer = offer
                offer.offeredBy = Self.personID(owner)
                offer.claimedBy = gearClaims.sorted { $0.key < $1.key }
                    .first { $0.key != owner && $0.value.contains(offer.id.uuidString) }
                    .map { Self.personID($0.key) }
                return offer
            }
        }
    }

    func rentalDrivers(members: [SharedTripMember], userID: String, displayName: String) -> [UUID: String] {
        var names = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.name) })
        names[userID] = displayName
        var drivers: [UUID: String] = [:]
        for (owner, rentals) in cars {
            for rental in rentals { drivers[rental.id] = names[owner] ?? String(localized: "Participant") }
        }
        return drivers
    }

    func tripViewData(_ trip: SharedTrip, members: [SharedTripMember], userID: String, displayName: String) -> SkiTrip {
        let drivers = rentalDrivers(members: members, userID: userID, displayName: displayName)
        return SkiTrip(
            id: Self.personID(userID),
            name: trip.name, resort: trip.resort, startDate: trip.startDate, endDate: trip.endDate, notes: trip.notes,
            participants: members.filter { $0.id != userID }.map { member in
                let status: TripParticipant.RSVP = switch member.status {
                case .invited: .maybe
                case .going: .going
                case .declined: .declined
                }
                return TripParticipant(id: Self.personID(member.id), name: member.name, status: status)
            },
            flights: Dictionary(uniqueKeysWithValues: flights.map { (Self.personID($0.key), $0.value) }),
            rentals: rentals.map { rental in
                var rental = rental
                rental.driver = drivers[rental.id] ?? rental.driver
                return rental
            },
            lodging: property, gearOffers: offers, capacity: trip.capacity, finalizedCosts: trip.finalizedCosts
        )
    }

    mutating func reviseCars(_ rentals: [TripRental], userID: String, memberIDs: [String], isOrganizer: Bool) {
        var owners: [UUID: String] = [:]
        for (owner, cars) in cars {
            for car in cars { owners[car.id] = owner }
        }

        let editable = rentals.filter { isOrganizer || (owners[$0.id] ?? userID) == userID }
        let byOwner = Dictionary(grouping: editable) { owners[$0.id] ?? userID }
        let editableOwners = isOrganizer ? Set(cars.keys).union(byOwner.keys) : Set([userID])
        for owner in editableOwners {
            cars[owner] = byOwner[owner]?.map {
                var car = $0
                car.passengerIDs = nil
                return car
            }
        }
        let drivers = driverUserIDs
        let editableMembers = isOrganizer ? memberIDs : [userID]
        updateAssignments(for: rentals.map { ($0.id, $0.passengerIDs ?? []) },
                          claims: &carClaims, users: editableMembers.filter { !drivers.contains($0) })
        for uid in editableMembers where drivers.contains(uid) {
            carClaims[uid] = nil
        }
    }

    mutating func reviseLodging(_ property: TripLodging?, userID: String, memberIDs: [String], isOrganizer: Bool) {
        let canManage = isOrganizer || lodging?.ownerID == userID
        guard let property else {
            if canManage {
                lodging = nil
                roomClaims.removeAll()
            }
            return
        }
        let rooms = property.rooms ?? []
        if canManage || lodging == nil {
            var property = property
            property.ownerID = lodging == nil ? userID : lodging?.ownerID
            if canManage {
                property.rooms = rooms.map {
                    var room = $0
                    room.occupants = []
                    return room
                }
            } else {
                property.rooms = lodging?.rooms
            }
            lodging = property
        }
        updateAssignments(for: rooms.map { ($0.id, $0.occupants) },
                          claims: &roomClaims, users: isOrganizer ? memberIDs : [userID])
    }

    func hasRoomClaim(for userID: String) -> Bool {
        guard let claim = roomClaims[userID] else { return false }
        return lodging?.rooms?.contains { $0.id.uuidString == claim } == true
    }

    mutating func reviseGear(_ offers: [TripGearOffer], userID: String, memberIDs: [String], isOrganizer: Bool) {
        for uid in isOrganizer ? memberIDs : [userID] {
            let person = Self.personID(uid)
            gear[uid] = offers.filter { $0.offeredBy == person }.map {
                var offer = $0
                offer.claimedBy = nil
                return offer
            }
            gearClaims[uid] = offers.filter { $0.claimedBy == person }.map { $0.id.uuidString }
        }
    }

    private func occupants(of id: UUID, claims: [String: String]) -> [UUID] {
        claims.keys.sorted().filter { claims[$0] == id.uuidString }.map(Self.personID)
    }
}

private func updateAssignments(for options: [(UUID, [UUID])], claims: inout [String: String], users: [String]) {
    for uid in users {
        let person = SharedTripPlanning.personID(uid)
        claims[uid] = options.first { $0.1.contains(person) }?.0.uuidString
    }
}

extension SharedTripStore {
    func watchPlanning(tripID: String, onChange: @escaping (Result<SharedTripPlanning, Error>) -> Void) -> ListenerRegistration {
        planningDocument(tripID).addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
            guard snapshot?.metadata.hasPendingWrites != true else { return }
            onChange(Result {
                if let error { throw error }
                guard let snapshot, snapshot.exists else { return SharedTripPlanning() }
                return try snapshot.data(as: SharedTripPlanning.self)
            })
        }
    }

    func savePlanning(_ planning: SharedTripPlanning, tripID: String) async throws {
        // Rules require the next revision, so a stale snapshot cannot overwrite a more recent edit.
        let fields = try Firestore.Encoder().encode(planning)
        try await planningDocument(tripID).setData(fields)
    }

    func planningDocument(_ tripID: String) -> DocumentReference {
        Firestore.firestore().collection("sharedTrips").document(tripID).collection("planning").document("details")
    }
}
