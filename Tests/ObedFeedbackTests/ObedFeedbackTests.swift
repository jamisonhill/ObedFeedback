import Foundation
import Testing
@testable import ObedFeedback

/// A stand-in network that records requests and replays scripted responses.
final class MockTransport: FeedbackTransport, @unchecked Sendable {
    enum Reply {
        case status(Int, String = "{}")
        case offline
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [Reply]) {
        self.replies = replies
    }

    func send(_ request: URLRequest) async throws -> (Int, Data) {
        let reply: Reply = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? .status(201) : replies.removeFirst()
        }
        switch reply {
        case .offline: throw URLError(.notConnectedToInternet)
        case let .status(code, body): return (code, Data(body.utf8))
        }
    }
}

private let config = FeedbackConfiguration(appKey: "ofk_test", endpoint: URL(string: "https://example.test/api/v1/reports")!)
private let sample = FeedbackSubmission(type: .bug, description: "It crashed on export", level: "high", appVersion: "1.2 (40)", os: "iOS 26.1", device: "iPhone17,1")

@Suite struct ClientTests {
    @Test func sendsKeyAndSnakeCaseBody() async throws {
        let transport = MockTransport([.status(201)])
        try await FeedbackClient(configuration: config, transport: transport).send(sample)

        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Obed-App-Key") == "ofk_test")
        let json = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: String]
        #expect(json?["type"] == "bug")
        #expect(json?["app_version"] == "1.2 (40)")
        #expect(json?["level"] == "high")
    }

    @Test func mapsServerRejectionToItsMessage() async {
        let transport = MockTransport([.status(400, #"{"error":"Please describe the issue in a few words."}"#)])
        await #expect(throws: FeedbackError.rejected("Please describe the issue in a few words.")) {
            try await FeedbackClient(configuration: config, transport: transport).send(sample)
        }
    }

    @Test func treatsOfflineAndServerErrorsAsRetryable() async {
        for reply in [MockTransport.Reply.offline, .status(503)] {
            await #expect(throws: FeedbackError.temporarilyUnavailable) {
                try await FeedbackClient(configuration: config, transport: MockTransport([reply])).send(sample)
            }
        }
    }
}

@MainActor
@Suite struct OutboxTests {
    @Test func queuesWhenOfflineAndFlushesLater() async throws {
        let transport = MockTransport([.offline, .status(201)])
        let outbox = FeedbackOutbox(client: FeedbackClient(configuration: config, transport: transport), fileURL: nil)

        #expect(try await outbox.submit(sample) == .queued)
        #expect(outbox.pending == [sample])

        await outbox.flush()
        #expect(outbox.pending.isEmpty)
        #expect(transport.requests.count == 2)
    }

    @Test func dropsRejectedReportsDuringFlush() async throws {
        let transport = MockTransport([.offline, .status(401, #"{"error":"Unknown or revoked app key."}"#)])
        let outbox = FeedbackOutbox(client: FeedbackClient(configuration: config, transport: transport), fileURL: nil)
        _ = try await outbox.submit(sample)
        await outbox.flush()
        #expect(outbox.pending.isEmpty)
    }

    @Test func persistsQueueAcrossLaunches() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "outbox-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }

        let first = FeedbackOutbox(client: FeedbackClient(configuration: config, transport: MockTransport([.offline])), fileURL: file)
        _ = try await first.submit(sample)

        let relaunched = FeedbackOutbox(client: FeedbackClient(configuration: config, transport: MockTransport([])), fileURL: file)
        #expect(relaunched.pending == [sample])
    }

    @Test func surfacesRejectionsToTheForm() async {
        let transport = MockTransport([.status(429, #"{"error":"Too many reports."}"#)])
        let outbox = FeedbackOutbox(client: FeedbackClient(configuration: config, transport: transport), fileURL: nil)
        await #expect(throws: FeedbackError.rejected("Too many reports.")) {
            try await outbox.submit(sample)
        }
        #expect(outbox.pending.isEmpty)
    }
}
