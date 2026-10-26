import Foundation
import Observation

/// Holds reports that couldn't be sent (usually because the device was offline)
/// and sends them later. Saved to a small JSON file in Application Support, so
/// nothing is lost if the app quits first.
@MainActor
@Observable
public final class FeedbackOutbox {
    public private(set) var pending: [FeedbackSubmission] = []

    public let client: FeedbackClient
    private let fileURL: URL?
    private var isFlushing = false

    /// - Parameter fileURL: where to persist pending reports; `nil` keeps them
    ///   in memory only (used by tests and previews).
    public init(client: FeedbackClient, fileURL: URL? = FeedbackOutbox.defaultFileURL) {
        self.client = client
        self.fileURL = fileURL
        load()
    }

    public static var defaultFileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "ObedFeedback-outbox.json")
    }

    /// Try to send now; if that fails for a retryable reason, keep it for later.
    /// Returns normally when the report was sent or queued; throws only when the
    /// server rejected it (so the form can show why).
    public func submit(_ submission: FeedbackSubmission) async throws(FeedbackError) -> SubmitResult {
        do {
            try await client.send(submission)
            // A successful send is a good moment to deliver anything queued earlier.
            Task { await flush() }
            return .sent
        } catch where error.isRetryable {
            pending.append(submission)
            save()
            return .queued
        }
    }

    public enum SubmitResult: Sendable {
        case sent, queued
    }

    /// Send everything in the queue. Stops at the first connectivity failure;
    /// drops reports the server rejects, since retrying them can't succeed.
    public func flush() async {
        guard !isFlushing, !pending.isEmpty else { return }
        isFlushing = true
        defer { isFlushing = false }

        while let next = pending.first {
            do {
                try await client.send(next)
            } catch where error.isRetryable {
                return // still offline; try again next launch
            } catch {
                // Rejected (e.g. key revoked) — fall through and remove it.
            }
            pending.removeFirst()
            save()
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        // A corrupt file just means starting with an empty queue.
        pending = (try? JSONDecoder().decode([FeedbackSubmission].self, from: data)) ?? []
    }

    private func save() {
        guard let fileURL else { return }
        do {
            if pending.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
            } else {
                try JSONEncoder().encode(pending).write(to: fileURL, options: [.atomic, .completeFileProtection])
            }
        } catch {
            // Disk full or sandbox issue: the report stays in memory for this session.
        }
    }
}
