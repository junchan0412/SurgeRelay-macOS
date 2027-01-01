import Foundation

@MainActor
final class PublishReviewTickets {
    private let maximumBytes: Int
    private var values: [UUID: PublishReviewTicket] = [:]

    init(maximumBytes: Int = 64 * 1024 * 1024) { self.maximumBytes = maximumBytes }

    func store(_ ticket: PublishReviewTicket) throws {
        prune()
        let bytes = ticket.files.values.flatMap { $0 }.reduce(0) { $0 + $1.data.count }
        guard bytes <= maximumBytes else {
            throw RelayError.invalidOutput("发布预览内容超过内存预算，请分批发布或缩小文件。")
        }
        while values.count >= 4 || retainedBytes + bytes > maximumBytes {
            guard let oldest = values.min(by: { $0.value.createdAt < $1.value.createdAt })?.key else { break }
            values.removeValue(forKey: oldest)
        }
        values[ticket.token] = ticket
    }

    func consume(_ token: UUID) throws -> PublishReviewTicket {
        prune()
        guard let ticket = values.removeValue(forKey: token) else { throw PreviewContentSaveError.changed }
        return ticket
    }

    func removeAll() { values.removeAll() }

    private var retainedBytes: Int {
        values.values.reduce(0) { total, ticket in
            total + ticket.files.values.flatMap { $0 }.reduce(0) { $0 + $1.data.count }
        }
    }

    private func prune() {
        values = values.filter { $0.value.expiresAt > .now }
    }
}
