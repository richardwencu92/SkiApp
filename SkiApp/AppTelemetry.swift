import FirebaseAnalytics
import FirebaseCore
import FirebaseCrashlytics
import FirebaseFirestore
import Foundation

enum AppTelemetry {
    enum Operation: String {
        case createTrip = "create_trip"
        case joinTrip = "join_trip"
        case saveTripPlans = "save_trip_plans"
    }

    static func tripCreated() {
        log("trip_created")
    }

    static func inviteJoined(alreadyJoined: Bool) {
        log("invite_join_succeeded", parameters: ["already_joined": alreadyJoined ? 1 : 0])
    }

    static func inviteJoinFailed(_ error: Error) {
        let failure = Failure(error)
        log("invite_join_failed", parameters: ["reason": failure.reason])
        if failure.shouldReport {
            record(.joinTrip, failure: failure)
        }
    }

    static func tripTabOpened(_ tab: TripSection) {
        let name: String
        switch tab {
        case .event: name = "event"
        case .travel: name = "travel"
        case .expenses: name = "expenses"
        case .lodging: name = "lodging"
        case .gear: name = "gear"
        }
        log("trip_tab_opened", parameters: ["trip_tab": name])
    }

    static func recordFailure(_ operation: Operation, error: Error) {
        let failure = Failure(error)
        if failure.shouldReport {
            record(operation, failure: failure)
        }
    }

    private static func log(_ name: String, parameters: [String: Any] = [:]) {
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(name, parameters: parameters)
    }

    private static func record(_ operation: Operation, failure: Failure) {
        guard FirebaseApp.app() != nil else { return }
        // SDK errors can contain document paths or other trip data. Send only fixed categories.
        Crashlytics.crashlytics().record(error: NSError(
            domain: "com.peakplans.telemetry.\(operation.rawValue)",
            code: failure.code,
            userInfo: [NSLocalizedDescriptionKey: failure.reason]
        ))
    }

    private struct Failure {
        let reason: String
        let code: Int
        let shouldReport: Bool

        init(_ error: Error) {
            if let joinError = error as? TripJoinError {
                reason = switch joinError {
                case .invalidCode: "invalid_code"
                case .expired: "invite_expired"
                case .full: "trip_full"
                case .unavailableTextInvite: "text_invite_unavailable"
                case .unavailableEmailInvite: "email_invite_unavailable"
                }
                code = 0
                shouldReport = false
                return
            }

            let underlying = error as NSError
            let firestoreCode = underlying.domain == FirestoreErrorDomain
                ? (error as? FirestoreErrorCode)?.code
                : nil
            reason = switch firestoreCode {
            case .permissionDenied: "permission_denied"
            case .unauthenticated: "signed_out"
            case .unavailable, .deadlineExceeded: "service_unavailable"
            case .cancelled: "cancelled"
            default: error is CancellationError ? "cancelled" : "unexpected"
            }
            code = firestoreCode == nil ? 0 : underlying.code
            shouldReport = reason == "permission_denied" || reason == "unexpected"
        }
    }
}
