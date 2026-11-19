import Foundation

/// Memory only. Concurrent preparation and Share taps await the same request.
@MainActor
final class SessionInvitationLinkCache {
    struct Link {
        let url: URL
        let expiresAt: Date
    }

    private var owner: String?
    private var generation = UUID()
    private var links: [String: Link] = [:]
    private var pending: [String: (id: UUID, task: Task<Link?, Never>)] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func reset(owner: String?) {
        guard self.owner != owner else { return }
        self.owner = owner
        generation = UUID()
        for request in pending.values { request.task.cancel() }
        pending = [:]
        links = [:]
    }

    func url(for id: String, owner: String, fetch: @escaping @MainActor () async -> Link?) async -> URL? {
        reset(owner: owner)
        if let link = links[id], link.expiresAt > now().addingTimeInterval(60) { return link.url }
        let current = generation
        let request: (id: UUID, task: Task<Link?, Never>)
        if let existing = pending[id] {
            request = existing
        } else {
            request = (UUID(), Task { await fetch() })
            pending[id] = request
        }
        let link = await request.task.value
        guard current == generation, !request.task.isCancelled else { return nil }
        if pending[id]?.id == request.id {
            pending[id] = nil
            if let link {
                // Revalidate at least every five minutes; never extend the server expiry.
                links[id] = Link(url: link.url, expiresAt: min(link.expiresAt, now().addingTimeInterval(300)))
            }
        }
        return link?.url
    }
}
