import SwiftUI

/// The "Send Feedback" form. Present it in a sheet on iOS, or use
/// `FeedbackWindow` + `FeedbackCommands` on the Mac (Help → Send Feedback…).
///
///     .sheet(isPresented: $showingFeedback) {
///         FeedbackView(outbox: feedbackOutbox)
///     }
public struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss

    private let outbox: FeedbackOutbox
    private let area: String?

    @State private var kind: FeedbackSubmission.Kind = .bug
    @State private var text = ""
    @State private var level = ""
    @State private var email = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var outcome: FeedbackOutbox.SubmitResult?
    @FocusState private var textFocused: Bool

    /// - Parameter area: optional context, such as the screen the user came
    ///   from. It becomes the **[Area]** tag on the REPORTS.md line.
    public init(outbox: FeedbackOutbox, area: String? = nil) {
        self.outbox = outbox
        self.area = area
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool { trimmedText.count >= 5 && !isSending }
    private var asksForEmail: Bool { outbox.client.configuration.asksForEmail }

    public var body: some View {
        NavigationStack {
            Group {
                if let outcome {
                    thanks(outcome)
                } else {
                    form
                }
            }
            .navigationTitle(Text("Send Feedback", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbar }
        }
        .sensoryFeedback(.success, trigger: outcome != nil)
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 380)
        #endif
    }

    // MARK: - Form

    private var form: some View {
        Form {
            Section {
                Picker(selection: $kind) {
                    Label { Text("Bug", bundle: .module) } icon: { Image(systemName: "ladybug") }
                        .tag(FeedbackSubmission.Kind.bug)
                    Label { Text("Feature Request", bundle: .module) } icon: { Image(systemName: "lightbulb") }
                        .tag(FeedbackSubmission.Kind.feature)
                } label: {
                    Text("Type", bundle: .module)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: kind) { level = "" }
            }

            Section {
                // The hint goes in `prompt` (placeholder text inside the box)
                // and the label is hidden. On the Mac, a Form lays a labeled
                // field out as two columns, so a hint passed as the label took
                // the left half and left only the right half for typing.
                TextField(
                    text: $text,
                    prompt: Text(kind == .bug ? "What happened, and what did you expect?" : "What would you like the app to do?", bundle: .module),
                    axis: .vertical
                ) {
                    Text("Description", bundle: .module)
                }
                .labelsHidden()
                .lineLimit(5...12)
                .focused($textFocused)
                .accessibilityLabel(Text("Description", bundle: .module))
            } footer: {
                if kind == .bug {
                    Text("Steps to reproduce help a lot.", bundle: .module)
                }
            }

            Section {
                Picker(selection: $level) {
                    Text("Not Sure", bundle: .module).tag("")
                    if kind == .bug {
                        Text("Minor annoyance", bundle: .module).tag("low")
                        Text("Gets in the way", bundle: .module).tag("medium")
                        Text("Can’t use a feature", bundle: .module).tag("high")
                        Text("Lost data or crashes", bundle: .module).tag("critical")
                    } else {
                        Text("Nice to have", bundle: .module).tag("low")
                        Text("Would use often", bundle: .module).tag("medium")
                        Text("Really need it", bundle: .module).tag("high")
                    }
                } label: {
                    Text(kind == .bug ? "How bad is it?" : "How important is it?", bundle: .module)
                }

                if asksForEmail {
                    // Same as the description: a placeholder, not a left-column label.
                    TextField(text: $email, prompt: Text("Email (optional, for a reply)", bundle: .module)) {
                        Text("Email", bundle: .module)
                    }
                    .labelsHidden()
                    .textContentType(.emailAddress)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                }
            } footer: {
                Text("Your app version, system version, and device model are included. Nothing else about you is sent.", bundle: .module)
            }

            if let errorMessage {
                Section {
                    Label {
                        Text(errorMessage)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(isSending)
        .onAppear { textFocused = true }
    }

    // MARK: - Thanks state

    private func thanks(_ result: FeedbackOutbox.SubmitResult) -> some View {
        ContentUnavailableView {
            Label {
                Text("Thank You", bundle: .module)
            } icon: {
                Image(systemName: result == .sent ? "checkmark.circle" : "tray.and.arrow.up")
            }
        } description: {
            if result == .sent {
                Text("Your feedback was sent.", bundle: .module)
            } else {
                Text("You’re offline, so your feedback will be sent the next time you open the app.", bundle: .module)
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if outcome == nil {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Text("Cancel", bundle: .module) }
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSending {
                    ProgressView().controlSize(.small)
                } else {
                    Button { Task { await send() } } label: { Text("Send", bundle: .module) }
                        .disabled(!canSend)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { Text("Done", bundle: .module) }
            }
        }
    }

    // MARK: - Sending

    private func send() async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }

        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        let submission = FeedbackSubmission(
            type: kind,
            description: trimmedText,
            area: area,
            level: level.isEmpty ? nil : level,
            email: asksForEmail && !trimmedEmail.isEmpty ? trimmedEmail : nil
        )
        do {
            outcome = try await outbox.submit(submission)
        } catch {
            // Rejected by the server — show its explanation and keep the text.
            if case .rejected(let message) = error { errorMessage = message }
        }
    }
}

#if os(macOS)
/// A window scene for the Mac. Add it to your `App` alongside `FeedbackCommands`:
///
///     FeedbackWindow(outbox: feedbackOutbox)
///     ...
///     .commands { FeedbackCommands() }
public struct FeedbackWindow: Scene {
    public static let id = "obed-feedback"
    private let outbox: FeedbackOutbox

    public init(outbox: FeedbackOutbox) {
        self.outbox = outbox
    }

    public var body: some Scene {
        Window(Text("Send Feedback", bundle: .module), id: Self.id) {
            FeedbackView(outbox: outbox)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

/// Adds Help → Send Feedback… to the menu bar.
public struct FeedbackCommands: Commands {
    public init() {}

    public var body: some Commands {
        CommandGroup(after: .help) {
            OpenFeedbackButton()
        }
    }

    private struct OpenFeedbackButton: View {
        @Environment(\.openWindow) private var openWindow
        var body: some View {
            Button { openWindow(id: FeedbackWindow.id) } label: { Text("Send Feedback…", bundle: .module) }
        }
    }
}
#endif

#Preview("Form") {
    FeedbackView(
        outbox: FeedbackOutbox(client: FeedbackClient(configuration: .init(appKey: "preview", asksForEmail: true)), fileURL: nil),
        area: "Settings"
    )
}
