import FirebaseFirestore
import Foundation
import ImageIO
import UIKit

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
    var cover: String? = nil
    var finalizedCosts: FinalizedTripCosts? = nil

    var previewID: UUID { UUID(uuidString: id) ?? SharedTripPlanning.personID(id) }

    var preview: SkiTrip {
        SkiTrip(id: previewID, name: name, resort: resort, startDate: startDate, endDate: endDate, notes: notes, capacity: capacity, finalizedCosts: finalizedCosts)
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

    // Keep the existing wire value readable by earlier app builds.
    static let choices: [Self] = [.going, .invited, .declined]

    var title: String {
        switch self {
        case .invited: "Maybe"
        case .going: "Going"
        case .declined: "Can’t go"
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
    var photoThumbnail: Data? = nil
    var profileStatus: String? = nil
}

enum TripInviteCode {
    private static let alphabet = Array("23456789abcdefghijkmnpqrstuvwxyz")

    static func generateToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<12).map { _ in alphabet[Int.random(in: alphabet.indices, using: &generator)] })
    }

    static func displayed(token: String, isText: Bool) -> String {
        let chars = Array(token.uppercased())
        let grouped = stride(from: 0, to: chars.count, by: 4).map { start in
            String(chars[start..<min(start + 4, chars.count)])
        }.joined(separator: "-")
        return isText ? "T-\(grouped)" : grouped
    }

    static func documentID(from enteredCode: String) -> String? {
        let entered = enteredCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isText = entered.hasPrefix("t-")
        let token = (isText ? String(entered.dropFirst(2)) : entered).replacingOccurrences(of: "-", with: "")
        let isShort = token.count == 12 && token.allSatisfy { alphabet.contains($0) }
        let isLegacy = token.range(of: #"^[a-z0-9]{32}$"#, options: .regularExpression) != nil
        guard isShort || isLegacy else { return nil }
        return isText ? "t-\(token)" : token
    }
}

struct TripInviteLink: Identifiable {
    static let host = "skiapp-6456f.web.app"
    let code: String
    var id: String { code }

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host == Self.host,
              components.port == nil, components.user == nil, components.password == nil,
              components.path == "/join", components.query == nil,
              let fragment = components.fragment,
              let code = TripInviteCode.documentID(from: fragment) else { return nil }
        self.code = code
    }

    static func url(for code: String) -> URL? {
        guard let code = TripInviteCode.documentID(from: code) else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = host
        url.path = "/join"
        url.fragment = code
        return url.url
    }
}

struct TripJoinResult {
    let tripID: String
    let alreadyJoined: Bool
}

enum TripJoinError: Error {
    case invalidCode
    case expired
    case full
    case unavailableTextInvite
    case unavailableEmailInvite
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

    func watchCommunalItems(tripID: String, onChange: @escaping (Result<[CommunalItem], Error>) -> Void) -> ListenerRegistration {
        trips.document(tripID).collection("communalItems").addSnapshotListener { snapshot, error in
            onChange(Result {
                if let error { throw error }
                return try (snapshot?.documents ?? []).map { try $0.data(as: CommunalItem.self) }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            })
        }
    }

    func saveCommunalItem(_ change: CommunalItemChange, tripID: String) async throws {
        let items = trips.document(tripID).collection("communalItems")
        switch change {
        case .add(let item):
            try await items.document(item.id).setData(Firestore.Encoder().encode(item))
        case .edit(let item, let original):
            if item.name != original.name {
                try await items.document(item.id).updateData(["name": item.name])
            }
        case .remove(let id):
            try await items.document(id).delete()
        }
    }

    func watchExpenses(tripID: String, onChange: @escaping (Result<[TripExpense], Error>) -> Void) -> ListenerRegistration {
        trips.document(tripID).collection("expenses").addSnapshotListener { snapshot, error in
            onChange(Result {
                if let error { throw error }
                return try (snapshot?.documents ?? []).map { try $0.data(as: TripExpense.self) }
            })
        }
    }

    func saveExpense(_ expense: TripExpense, tripID: String, change: TripExpenseChange) async throws {
        let ref = trips.document(tripID).collection("expenses").document(expense.id)
        switch change {
        case .add:
            try await ref.setData(Firestore.Encoder().encode(expense))
        case .edit:
            try await ref.updateData([
                "title": expense.title, "cents": expense.cents,
                "splitIDs": expense.splitIDs,
                "category": (expense.category ?? .other).rawValue,
            ])
        case .remove:
            try await ref.delete()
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

    func watchMyRSVP(tripID: String, onChange: @escaping (Result<SharedRSVP?, Error>) -> Void) -> ListenerRegistration {
        trips.document(tripID).collection("members").document(userID).addSnapshotListener { snapshot, error in
            onChange(Result {
                if let error { throw error }
                guard let snapshot, snapshot.exists else { return nil }
                return try snapshot.data(as: SharedTripMember.self).status
            })
        }
    }

    func create(_ draft: SharedTrip, coverEdit: TripCoverEdit? = nil) async throws -> SharedTrip {
        var trip = draft
        let ref = trips.document(trip.id)
        let batch = db.batch()
        if let coverEdit {
            trip.cover = try applyCover(coverEdit, to: ref, batch: batch, replacing: false)
        }
        batch.setData(try Firestore.Encoder().encode(trip), forDocument: ref)
        try setMember(in: batch, trip: ref, status: .going, code: "")
        try await batch.commit()
        return trip
    }

    func update(_ trip: SharedTrip, coverEdit: TripCoverEdit? = nil) async throws {
        let ref = trips.document(trip.id)
        let batch = db.batch()
        var changes = trip.details
        if let coverEdit {
            if let reference = try applyCover(coverEdit, to: ref, batch: batch, replacing: true) {
                changes["cover"] = reference
            } else {
                changes["cover"] = FieldValue.delete()
            }
        }
        batch.updateData(changes, forDocument: ref)
        try await batch.commit()
    }

    func loadCover(tripID: String, reference: String) async throws -> Data? {
        let snapshot = try await coverDocument(for: trips.document(tripID)).getDocument()
        guard snapshot.get("version") as? String == reference else { return nil }
        return snapshot.get("jpeg") as? Data
    }

    private func applyCover(_ edit: TripCoverEdit, to trip: DocumentReference, batch: WriteBatch, replacing: Bool) throws -> String? {
        let photo = coverDocument(for: trip)
        let jpeg: Data
        switch edit {
        case .upload(let data):
            jpeg = data
        case .stock(let artwork):
            guard let data = artwork.jpeg, data.count <= TripCoverEdit.maxUploadBytes else {
                throw CocoaError(.fileReadCorruptFile)
            }
            jpeg = data
        case .resortPhoto:
            if replacing { batch.deleteDocument(photo) }
            return nil
        }

        let version = "upload:\(UUID().uuidString.lowercased())"
        batch.setData(["version": version, "jpeg": jpeg], forDocument: photo)
        return version
    }

    private func coverDocument(for trip: DocumentReference) -> DocumentReference {
        trip.collection("covers").document("image")
    }

    func finalizeCosts(tripID: String) async throws {
        let trip = trips.document(tripID)
        let plan = planningDocument(tripID)
        _ = try await db.runTransaction { transaction, errorPointer in
            do {
                let current = try transaction.getDocument(trip).data(as: SharedTrip.self)
                let plan = try transaction.getDocument(plan).data(as: SharedTripPlanning.self)
                let costs = try FinalizedTripCosts(
                    participantCount: current.memberIDs.count,
                    lodgingCents: plan.lodging?.costCents,
                    carCents: TripCost.sumCents(plan.cars.values.flatMap { $0 }.compactMap(\.costCents))
                )
                guard current.organizerID == self.userID, costs.hasCosts else {
                    throw TripCost.FinalizationError.unavailable
                }
                transaction.updateData(["finalizedCosts": try Firestore.Encoder().encode(costs)], forDocument: trip)
            } catch {
                errorPointer?.pointee = error as NSError
            }
            return nil
        }
    }

    func delete(_ trip: SharedTrip) async throws {
        // Remove the trip from every member's query in a single write.
        try await trips.document(trip.id).updateData([
            "deletedAt": FieldValue.serverTimestamp(),
            "memberIDs": [String](),
        ])
    }

    func leave(tripID: String) async throws {
        try await removeMember(tripID: tripID, memberID: userID)
    }

    private func removeMember(tripID: String, memberID uid: String) async throws {
        let trip = trips.document(tripID)
        let member = trip.collection("members").document(uid)
        let planning = planningDocument(tripID)
        _ = try await db.runTransaction { transaction, errorPointer in
            do {
                let snapshot = try transaction.getDocument(trip)
                guard (snapshot.get("memberIDs") as? [String])?.contains(uid) == true else { return nil }
                let hasPlanning = try transaction.getDocument(planning).exists
                if hasPlanning {
                    var changes: [AnyHashable: Any] = [
                        "revision": FieldValue.increment(Int64(1)),
                    ]
                    for field in ["flights", "cars", "roomClaims", "carClaims", "gear", "gearClaims"] {
                        changes[FieldPath([field, uid])] = FieldValue.delete()
                    }
                    transaction.updateData(changes, forDocument: planning)
                }
                transaction.updateData(["memberIDs": FieldValue.arrayRemove([uid])], forDocument: trip)
                transaction.deleteDocument(member)
            } catch {
                errorPointer?.pointee = error as NSError
            }
            return nil
        }
    }

    func invite(email: String, tripID: String) async throws -> String {
        let token = TripInviteCode.generateToken()
        try await invites.document(token).setData([
            "tripID": tripID,
            "email": email.lowercased(),
            "expiresAt": Date.now.addingTimeInterval(6 * 24 * 60 * 60)
        ])
        return TripInviteCode.displayed(token: token, isText: false)
    }

    func textInvite(tripID: String) async throws -> String {
        let token = TripInviteCode.generateToken()
        let code = "t-\(token)"
        try await db.collection("tripTextInvites").document(code).setData([
            "tripID": tripID,
            "expiresAt": Date.now.addingTimeInterval(6 * 24 * 60 * 60),
        ])
        return TripInviteCode.displayed(token: token, isText: true)
    }

    func join(code enteredCode: String) async throws -> TripJoinResult {
        guard let code = TripInviteCode.documentID(from: enteredCode) else {
            throw TripJoinError.invalidCode
        }
        let isTextInvite = code.hasPrefix("t-")
        let inviteRef = (isTextInvite ? db.collection("tripTextInvites") : invites).document(code)
        let unavailable: TripJoinError = isTextInvite ? .unavailableTextInvite : .unavailableEmailInvite
        let invite: DocumentSnapshot
        do {
            invite = try await inviteRef.getDocument(source: .server)
        } catch where (error as? FirestoreErrorCode)?.code == .permissionDenied {
            let expired = try? await inviteRef.collection("status").document("expired").getDocument(source: .server)
            throw expired == nil ? unavailable : TripJoinError.expired
        }
        guard let id = invite.get("tripID") as? String else {
            throw unavailable
        }

        if let existing = try? await trips.document(id).getDocument(source: .server), existing.exists {
            return TripJoinResult(tripID: id, alreadyJoined: true)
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
            if let existing = try? await ref.getDocument(source: .server), existing.exists {
                return TripJoinResult(tripID: id, alreadyJoined: true)
            }
            if (error as? FirestoreErrorCode)?.code == .permissionDenied {
                let full = try? await inviteRef.collection("status").document("full").getDocument(source: .server)
                throw full == nil ? unavailable : TripJoinError.full
            }
            throw error
        }
        TripHomeReminder.activate(tripID: id, userID: userID)
        return TripJoinResult(tripID: id, alreadyJoined: false)
    }

    func setRSVP(_ status: SharedRSVP, tripID: String, memberID: String) async throws {
        if status == .declined {
            try await removeMember(tripID: tripID, memberID: memberID)
            return
        }
        try await trips.document(tripID).collection("members").document(memberID)
            .updateData(["status": status.rawValue])
    }

    func syncMemberProfile(tripIDs: [String], photo: Data, canRemovePhoto: Bool, profileStatus: String?) async {
        let thumbnail = Self.makeProfileThumbnail(photo)
        for id in tripIDs {
            guard !Task.isCancelled else { return }
            let ref = trips.document(id).collection("members").document(userID)
            do {
                let member = try await ref.getDocument()
                guard !Task.isCancelled, member.exists else { continue }
                var changes: [String: Any] = [:]
                if (member.get("name") as? String) != displayName { changes["name"] = displayName }
                let previousPhoto = member.get("photoThumbnail") as? Data
                if let thumbnail, thumbnail != previousPhoto {
                    changes["photoThumbnail"] = thumbnail
                } else if canRemovePhoto, previousPhoto != nil {
                    changes["photoThumbnail"] = FieldValue.delete()
                }
                if let profileStatus, (member.get("profileStatus") as? String ?? "") != profileStatus {
                    let value: Any = profileStatus.isEmpty ? FieldValue.delete() : profileStatus
                    // A rejected status update should not prevent name and photo updates.
                    try? await ref.updateData(["profileStatus": value])
                }
                if !Task.isCancelled, !changes.isEmpty { try await ref.updateData(changes) }
            } catch {
                // A trip can be removed while its member profiles are syncing.
                continue
            }
        }
    }

    private static func makeProfileThumbnail(_ photo: Data) -> Data? {
        guard !photo.isEmpty,
              let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 96,
              ] as CFDictionary),
              let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.72),
              jpeg.count <= 16_384 else { return nil }
        return jpeg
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
