import Foundation

struct PublishReviewScope: Decodable, Sendable {
    var moduleIDs: Set<UUID>?
    var scope: String?
    var retryAttemptID: UUID?
}

struct PublishReviewPayload: Encodable {
    var token: UUID
    var moduleIDs: Set<UUID>
    var scope: String
    var previews: [PublishPreview]
    var expiresAt: Date
}

struct PublishConfirmationResult: Encodable {
    var ok: Bool
    var message: String
    var attempt: SelectedPublishAttempt?
}

struct PublishReviewTicket {
    var token = UUID()
    var createdAt = Date.now
    var scope: String
    var moduleIDs: Set<UUID>
    var retryAttemptID: UUID?
    var generation: Int
    var settings: AppSettings
    var files: [PublishDestination: [PublishFile]]
    var previews: [PublishPreview]
    var pathPlan: GitHubPublishedPathPlan?
    var gitHubHead: String?
    var localHashes: [String: String]

    var expiresAt: Date { createdAt.addingTimeInterval(300) }
    var payload: PublishReviewPayload {
        PublishReviewPayload(token: token, moduleIDs: moduleIDs, scope: scope, previews: previews, expiresAt: expiresAt)
    }
}
