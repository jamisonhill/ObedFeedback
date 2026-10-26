# ObedFeedback

The in-app **Send Feedback** form for Obed Works apps. Reports go to
[feedback.obedworks.com](https://feedback.obedworks.com) and become tasks in the
app's `REPORTS.md`, which `/resume-work` brings up.

- Native SwiftUI `Form`: Bug / Feature Request, description, severity or priority, optional email.
- Attaches the app version, OS version and device model automatically.
- Works offline: unsent reports are saved and sent on the next launch.
- No third-party dependencies. iOS 17+ / macOS 14+.

## Add it to an app

1. **Create a key.** On feedback.obedworks.com → **App Keys**, pick the app's
   project and click **Create Key**. Copy the `ofk_…` key.
2. **Add the package.** In Xcode: File → Add Package Dependencies → the local
   folder `/Users/jamisonhill/Ai/Personal/apps/ObedFeedback` (or its GitHub URL).
3. **Wire it up** in your `App`:

```swift
import ObedFeedback
import SwiftUI

@main
struct MyApp: App {
    // One outbox for the whole app. It sends anything queued while offline.
    @State private var feedback = FeedbackOutbox(
        client: FeedbackClient(configuration: .init(appKey: "ofk_…"))
    )

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(feedback)
                .task { await feedback.flush() }
        }
        #if os(macOS)
        .commands { FeedbackCommands() }   // Help → Send Feedback…
        FeedbackWindow(outbox: feedback)
        #endif
    }
}
```

On iOS, add a row to your Settings screen:

```swift
@Environment(FeedbackOutbox.self) private var feedback
@State private var showingFeedback = false

Button("Send Feedback", systemImage: "envelope") { showingFeedback = true }
    .sheet(isPresented: $showingFeedback) {
        FeedbackView(outbox: feedback, area: "Settings")
    }
```

`area` is optional. It becomes the **[Area]** tag on the `REPORTS.md` line, so
passing the screen name helps when you read the report later.

## Privacy label

- **Default (no email field):** reports contain only what the user types plus
  app version, OS version and device model. That's diagnostic data the user
  sends on purpose, so you can keep **Data Not Collected**.
  ⚠️ Confirm this reading against Apple's current App Privacy guidance before
  your first submission.
- **With `asksForEmail: true`:** declare **Contact Info → Email Address**, used
  for **App Functionality**, not linked to tracking.

## Development

```bash
swift test                       # Swift Testing: client, outbox, persistence
xcodebuild build -scheme ObedFeedback -destination 'generic/platform=iOS Simulator'
```

Open `Package.swift` in Xcode to see the `FeedbackView` preview.
