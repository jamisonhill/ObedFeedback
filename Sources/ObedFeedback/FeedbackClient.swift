import Foundation

/// Where and how an app sends feedback. Create one with the app's key from the
/// App Keys page on feedback.obedworks.com.
public struct FeedbackConfiguration: Sendable {
    public var appKey: String
    public var endpoint: URL
    /// Whether the form shows the optional email field. Turning it on means the
    /// App Store privacy label must declare Contact Info → App Functionality.
    public var asksForEmail: Bool

    public init(
        appKey: String,
        endpoint: URL = URL(string: "https://feedback.obedworks.com/api/v1/reports")!,
        asksForEmail: Bool = false
    ) {
        self.appKey = appKey
        self.endpoint = endpoint
        self.asksForEmail = asksForEmail
    }
}

/// One bug report or feature request, as sent to the server.
public struct FeedbackSubmission: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case bug, feature
    }

    public var type: Kind
    public var description: String
    public var area: String?
    public var level: String?
    public var email: String?
    public var appVersion: String?
    public var os: String?
    public var device: String?

    public init(
        type: Kind,
        description: String,
        area: String? = nil,
        level: String? = nil,
        email: String? = nil,
        appVersion: String? = DeviceInfo.appVersion,
        os: String? = DeviceInfo.osVersion,
        device: String? = DeviceInfo.model
    ) {
        self.type = type
        self.description = description
        self.area = area
        self.level = level
        self.email = email
        self.appVersion = appVersion
        self.os = os
        self.device = device
    }

    // The server uses snake_case keys.
    enum CodingKeys: String, CodingKey {
        case type, description, area, level, email
        case appVersion = "app_version"
        case os, device
    }
}

/// What can go wrong when sending, split by whether retrying later could help.
public enum FeedbackError: Error, Equatable, Sendable {
    /// No connection or the server is having trouble. Safe to queue and retry.
    case temporarilyUnavailable
    /// The server rejected the report (bad key, invalid text, rate limit).
    /// Retrying the same report won't help; the message is user-presentable.
    case rejected(String)

    var isRetryable: Bool { self == .temporarilyUnavailable }
}

/// Sends a request and returns the status code and body. Abstracted so tests
/// can stand in for the network.
public protocol FeedbackTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Int, Data)
}

/// The real transport, backed by URLSession.
public struct URLSessionTransport: FeedbackTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

/// Posts submissions to feedback.obedworks.com.
public struct FeedbackClient: Sendable {
    public let configuration: FeedbackConfiguration
    private let transport: any FeedbackTransport

    public init(configuration: FeedbackConfiguration, transport: any FeedbackTransport = URLSessionTransport()) {
        self.configuration = configuration
        self.transport = transport
    }

    /// Sends one submission. Throws `FeedbackError`.
    public func send(_ submission: FeedbackSubmission) async throws(FeedbackError) {
        var request = URLRequest(url: configuration.endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.appKey, forHTTPHeaderField: "X-Obed-App-Key")
        do {
            request.httpBody = try JSONEncoder().encode(submission)
        } catch {
            // Encoding plain strings can't realistically fail; treat it as a rejection.
            throw .rejected(String(localized: "The report couldn’t be prepared."))
        }

        let status: Int
        let body: Data
        do {
            (status, body) = try await transport.send(request)
        } catch {
            // Offline, DNS failure, timeout — all worth retrying later.
            throw .temporarilyUnavailable
        }

        switch status {
        case 200..<300:
            return
        case 500..<600, 0:
            throw .temporarilyUnavailable
        default:
            // 4xx: the server explains why in {"error": "..."}.
            let message = (try? JSONDecoder().decode([String: String].self, from: body))?["error"]
            throw .rejected(message ?? String(localized: "The report couldn’t be sent."))
        }
    }
}
