# ObedFeedback

The in-app **Send Feedback** form for Obed Works apps. This repo is the Swift
package, and the [web widget](#web-apps) and [HTTP API](#http-api) cover everything
else. Reports go to
[feedback.obedworks.com](https://feedback.obedworks.com) and become tasks in the
app's `REPORTS.md`, which `/resume-work` brings up.

- Native SwiftUI `Form`: Bug / Feature Request, description, severity or priority, optional email.
- Attaches the app version, OS version and device model automatically.
- Works offline: unsent reports are saved and sent on the next launch.
- No third-party dependencies. iOS 17+ / macOS 14+.

## Which one do I use?

Every Obed Works app ships feedback. All three paths reach the same service.

| App type | Use |
|---|---|
| SwiftUI | This Swift package ([Add it to a SwiftUI app](#add-it-to-a-swiftui-app)) |
| Anything in a browser or webview: React, plain HTML, Astro, Next, Electron, Tauri | [The web widget](#web-apps) |
| Everything else: CLIs, Python, scripts | [The HTTP API](#http-api) |

The `/add-feedback` command picks the right path and wires it up.

## Web apps

Create a key the same way as step 1 below, then add one tag to the root HTML or layout:

```html
<script src="https://feedback.obedworks.com/api/v1/widget.js"
        data-key="ofk_…" data-version="1.2.0" defer></script>
```

| Attribute | Effect |
|---|---|
| `data-key` | Required. The app's key. |
| `data-version` | Optional. The app version shown on reports. |
| `data-button="none"` | Hides the floating Feedback button. Use it when the app has its own link. |
| `data-asks-email` | Shows the optional email field. |

To open the form from your own Settings or Help screen, use either of these. The
area becomes the **[Area]** tag on the `REPORTS.md` line.

```html
<a href="#" data-obed-feedback="Settings">Send Feedback</a>
```

```js
window.ObedFeedback.open({ area: "Settings" });
```

The form matches the Swift one, works in any framework, and adapts to light mode,
dark mode and phones. Reports that can't be sent wait in `localStorage` until the
browser is back online. It sends the app version, operating system and browser,
and never the page URL.

**Content-Security-Policy:** if the app sets one, add
`https://feedback.obedworks.com` to both `script-src` and `connect-src`. `style-src`
needs no change. If `connect-src` is missing it, the form says the person is offline
and the report never arrives.

The script is hosted by the feedback service
(`/Users/jamisonhill/Ai/Personal/apps/feedback/public/widget.js`), so a deploy there updates every web app within an hour.

## HTTP API

```bash
curl -X POST https://feedback.obedworks.com/api/v1/reports \
  -H 'Content-Type: application/json' \
  -H 'X-Obed-App-Key: ofk_…' \
  -d '{"type":"bug","description":"Export fails on large files.","area":"Export","level":"high"}'
```

| Field | Required | Rules |
|---|---|---|
| `type` | Yes | `bug` or `feature` |
| `description` | Yes | 5 to 2000 characters |
| `level` | No | Bug: `low`, `medium`, `high`, `critical`. Feature: `low`, `medium`, `high` |
| `area` | No | Up to 60 characters |
| `app_version` | No | Up to 40 characters |
| `os` | No | Up to 40 characters |
| `device` | No | Up to 60 characters |
| `email` | No | Up to 200 characters. Never written to the repo |

| Status | Meaning | What to do |
|---|---|---|
| 201 | Received: `{"id":"fb-…","received":true}` | Done |
| 400, 401, 429 | Rejected: `{"error":"…"}` | Show the message. Retrying the same report won't help |
| 5xx or no response | Temporary | Keep the report and retry later |

Limits: 5 reports per minute and 20 per day per IP address.

## Add it to a SwiftUI app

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

- **Default (no email field):** declare **Customer Support** (the message) and **Other
  Diagnostic Data** (app version, OS version, device model). Both: App Functionality,
  not linked, not tracking. Add the same two to the app's `PrivacyInfo.xcprivacy`.
  Apple exempts optional feedback forms only if the form also shows the person's name,
  and this one does not. "Not linked" relies on the server erasing the hashed IP
  address after a day.
- **With `asksForEmail: true`:** also declare **Contact Info → Email Address**, and
  mark all of it as linked to the person.

## Development

```bash
swift test                       # Swift Testing: client, outbox, persistence
xcodebuild build -scheme ObedFeedback -destination 'generic/platform=iOS Simulator'
```

Open `Package.swift` in Xcode to see the `FeedbackView` preview.
