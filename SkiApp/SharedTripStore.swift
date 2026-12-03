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
    var capacity: Int? = nil

    var previewID: UUID { UUID(uuidString: id) ?? SharedTripPlanning.personID(id) }

    var preview: SkiTrip {
        SkiTrip(id: previewID, name: name, resort: resort, startDate: startDate, endDate: endDate, notes: notes)
    }

    var details: [String: Any] {
        var fields: [String: Any] = [
            "name": name, "resort": resort, "notes": notes, "startDate": startDate, "endDate": endDate,
        ]
        if let capacity {
            fields["capacity"] = capacity
        } else {
            fields["capacity"] = FieldValue.delete()
        }
        return fields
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
    var skiingLevel: String? = nil
    var snowboardingLevel: String? = nil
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

    func textInvite(tripID: String) async throws -> String {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let code = "t-\(token)"
        try await db.collection("tripTextInvites").document(code).setData([
            "tripID": tripID,
            "expiresAt": Date.now.addingTimeInterval(6 * 24 * 60 * 60),
        ])
        return code
    }

    func join(code: String) async throws {
        guard code.range(of: "^(t-)?[a-z0-9]{32}$", options: .regularExpression) != nil else {
            throw URLError(.badURL)
        }
        let isTextInvite = code.hasPrefix("t-")
        let inviteRef = (isTextInvite ? db.collection("tripTextInvites") : invites).document(code)
        let invite = try await inviteRef.getDocument(source: .server)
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
        if isTextInvite {
            batch.updateData(["claimedBy": userID], forDocument: inviteRef)
        }
        do {
            try await batch.commit()
        } catch {
            // A concurrent attempt by the same person may already have joined the trip.
            if let existing = try? await ref.getDocument(source: .server), existing.exists { return }
            throw error
        }
    }

    func setRSVP(_ status: SharedRSVP, tripID: String, memberID: String) async throws {
        try await trips.document(tripID).collection("members").document(memberID)
            .updateData(["status": status.rawValue])
    }

    func updateSportProfile(tripID: String, skiing: String?, snowboarding: String?) async throws {
        var profile: [String: Any] = [
            "skiingLevel": FieldValue.delete(),
            "snowboardingLevel": FieldValue.delete(),
        ]
        if let skiing, let level = SkiLevel(rawValue: skiing) {
            profile["skiingLevel"] = level.rawValue
        }
        if let snowboarding, let level = SkiLevel(rawValue: snowboarding) {
            profile["snowboardingLevel"] = level.rawValue
        }
        try await trips.document(tripID).collection("members").document(userID).updateData(profile)
    }

    private func setMember(in batch: WriteBatch, trip: DocumentReference, status: SharedRSVP, code: String) throws {
        let member = SharedTripMember(id: userID, name: displayName, status: status, inviteCode: code)
        batch.setData(try Firestore.Encoder().encode(member), forDocument: trip.collection("members").document(userID))
    }
}
