import FirebaseFirestore
import Foundation

struct SharedTrip: Codable, Identifiable {
    var id: String
    var name: String
    var resort: String
    var notes: String
    var startDate: Date
    var endDate: Date
    var organizerID: String
    var memberIDs: [String]

    var details: [String: Any] {
        ["name": name, "resort": resort, "notes": notes, "startDate": startDate, "endDate": endDate]
    }
}

enum SharedRSVP: String, Codable {
    case invited
    case going
    case declined

    var title: String {
        switch self {
        case .invited: "Invited"
        case .going: "Going"
        case .declined: "Can’t make it"
        }
    }
}

struct SharedTripMember: Codable, Identifiable {
    let id: String
    let name: String
    let status: SharedRSVP
    let inviteCode: String
}

@MainActor
struct SharedTripStore {
    let userID: String
    let displayName: String

    private var db: Firestore { Firestore.firestore() }
    private var trips: CollectionReference { db.collection("sharedTrips") }
    private var invites: CollectionReference { db.collection("tripInvites") }

    func watchTrips(_ onChange: @escaping (Result<[SharedTrip], Error>) -> Void) -> ListenerRegistration {
        trips.whereField("memberIDs", arrayContains: userID).addSnapshotListener { snapshot, error in
            onChange(Result {
                if let error { throw error }
                return try (snapshot?.documents ?? []).map { try $0.data(as: SharedTrip.self) }
                    .sorted { $0.startDate < $1.startDate }
            })
        }
    }

    func watchMembers(tripID: String, onChange: @escaping (Result<[SharedTripMember], Error>) -> Void) -> ListenerRegistration {
        trips.document(tripID).collection("members").addSnapshotListener { snapshot, error in
            onChange(Result {
                if let error { throw error }
                return try (snapshot?.documents ?? []).map { try $0.data(as: SharedTripMember.self) }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            })
        }
    }

    func create(_ trip: SharedTrip) async throws {
        let ref = trips.document(trip.id)
        let batch = db.batch()
        batch.setData(try Firestore.Encoder().encode(trip), forDocument: ref)
        try setMember(in: batch, trip: ref, status: .going, code: "")
        try await batch.commit()
    }

    func update(_ trip: SharedTrip) async throws {
        try await trips.document(trip.id).updateData(trip.details)
    }

    func invite(email: String, tripID: String) async throws -> String {
        let code = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        try await invites.document(code).setData([
            "tripID": tripID,
            "email": email.lowercased(),
            "expiresAt": Date.now.addingTimeInterval(6 * 24 * 60 * 60)
        ])
        return code
    }

    func join(code: String) async throws {
        guard code.range(of: "^[a-z0-9]{32}$", options: .regularExpression) != nil else {
            throw URLError(.badURL)
        }
        let invite = try await invites.document(code).getDocument(source: .server)
        guard let id = invite.get("tripID") as? String else {
            throw CocoaError(.fileReadCorruptFile)
        }

        if let existing = try? await trips.document(id).getDocument(source: .server), existing.exists {
            return
        }

        let ref = trips.document(id)
        let batch = db.batch()
        batch.updateData(["memberIDs": FieldValue.arrayUnion([userID])], forDocument: ref)
        try setMember(in: batch, trip: ref, status: .invited, code: code)
        try await batch.commit()
    }

    func setRSVP(_ status: SharedRSVP, tripID: String, memberID: String) async throws {
        try await trips.document(tripID).collection("members").document(memberID)
            .updateData(["status": status.rawValue])
    }

    private func setMember(in batch: WriteBatch, trip: DocumentReference, status: SharedRSVP, code: String) throws {
        let member = SharedTripMember(id: userID, name: displayName, status: status, inviteCode: code)
        batch.setData(try Firestore.Encoder().encode(member), forDocument: trip.collection("members").document(userID))
    }
}
