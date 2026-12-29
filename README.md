<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://github.com/user-attachments/assets/e18f105c-fc88-4628-9844-2423e4c449d0" width="360">
  <img alt="NetChecker" src="https://github.com/user-attachments/assets/734078db-33b8-41a4-a917-4aec963a0b70" width="360">
</picture>
</p>

# NetChecker

A network inspector that lives inside your iOS or macOS app. It records every HTTP request, lets you share requests with your team, mock responses, and switch servers and feature flags without a rebuild.

Swift 5.9 · iOS 16 · macOS 13 · Swift Package Manager · no dependencies

<p>
<img width="260" alt="Request list" src="Assets/requests.png" />
<img width="260" alt="Three requests selected" src="Assets/selection.png" />
<img width="260" alt="Request details" src="Assets/details.png" />
</p>
<p>
<img width="260" alt="Mocks" src="Assets/mocks.png" />
<img width="260" alt="Servers and feature flags" src="Assets/environment.png" />
<img width="260" alt="Settings" src="Assets/settings.png" />
</p>

## Contents

- [Installation](#installation)
- [Quick start](#quick-start)
- [The inspector](#the-inspector)
- [Environments](#environments)
- [Feature flags](#feature-flags)
- [Mocks](#mocks)
- [Interception](#interception)
- [Access from code](#access-from-code)
- [MCP server for AI tools](#mcp-server-for-ai-tools)
- [Limitations](#limitations)
- [Migrating from 1.x](#migrating-from-1x)

## Installation

In Xcode choose **File → Add Package Dependencies** and enter `https://github.com/shakhzodsunnatov/NetChecker.git`, or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/shakhzodsunnatov/NetChecker.git", from: "2.0.0")
],
targets: [
    .target(name: "YourApp", dependencies: [
        .product(name: "NetCheckerTraffic", package: "NetChecker")
    ])
]
```

## Quick start

Start NetChecker as early as possible. Requests sent before that are not recorded.

```swift
import NetCheckerTraffic
import SwiftUI

@main
struct MyApp: App {
    init() {
        #if DEBUG
        NetChecker.start()
        #endif
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
```

Shake the device to open the inspector. The simulator also gets a floating button.

NetChecker works in release builds too, which is useful for TestFlight. Do not start it in App Store builds: it keeps requests, tokens and responses in memory.

Everything else is optional and goes into one configuration:

```swift
NetChecker.start(NetCheckerConfiguration(
    interceptor: InterceptorConfiguration(ignoreHosts: ["analytics.example.com"]),
    launchers: [.button, .shake],
    environments: [mainAPI],
    featureToggles: flags,
    mocks: [historyMocks]
))
```

`launchers` sets the initial choice, and it can be changed on the device in **Settings**. Pass an empty set to open the inspector only from code with `NetChecker.show()`. To embed it in your own debug menu, use `NetCheckerView()`.

## The inspector

**Requests.** Search covers URLs, statuses, headers and bodies. Filters cover status, method, content type, host and duration. **Select** marks several requests, so you can copy, share or delete them together.

**Sharing.** A request is always shared as a whole, in one format:

```
══════ REQUEST ══════

[POST] https://api.example.com/v1/login

Time: 2026-12-29 09:41:00 | 153 ms

── Headers ──
Content-Type: application/json

── Body ──
{
  "email": "demo@example.com"
}

══════ RESPONSE ══════

Status: 200 | 52 B
...
```

| Action | Result |
|---|---|
| Copy Full API | Plain text |
| Copy for Telegram | The same text as a Telegram code block, ready to paste into a chat |
| Share | System share sheet with the text |
| Share as .txt File | A file, for long responses |

Tokens and passwords are shared as they are. Turn on **Settings → Hide Tokens and Passwords** to replace them with `***`.

**Edit & Retry** changes the URL, method, headers or body of a request, sends it again and opens the new response.

**Create Mock** turns a real response into a mock that you can edit.

## Environments

Describe the servers of an API once and switch between them on the device:

```swift
let mainAPI = EnvironmentGroup(name: "Main API", environments: [
    .production(URL(string: "https://api.example.com")!),
    .staging(URL(string: "https://staging.example.com")!),
    ServerEnvironment(
        name: "Local",
        kind: .local,
        baseURL: URL(string: "https://192.168.1.10:8443")!,
        headers: ["X-Debug": "1"],
        allowsSelfSignedCertificate: true
    )
])
```

Your networking code stays the same: a request to any server of the group goes to the selected one. If the same API answers on other hosts, list them in `additionalHosts`. Servers can also be added on the device.

A token from one server usually does not work on another, so sign the user out after a switch:

```swift
NotificationCenter.default.addObserver(forName: .netCheckerEnvironmentDidChange, object: nil, queue: .main) { _ in
    // Sign out and clear caches
}
```

WebSockets, web views and background downloads are not redirected. Ask for the address yourself:

```swift
let socketURL = EnvironmentStore.resolve(URL(string: "https://api.example.com/socket")!)
```

Keep other values that depend on the server in `variables`, for example `variables: ["statusURL": "https://status.example.com"]`, and read them with `EnvironmentStore.variable("statusURL")`. It returns `nil` until a server is selected. Both methods work on any thread.

## Feature flags

```swift
let flags = [
    FeatureToggle(key: "new_checkout", title: "New checkout", group: "Payments"),
    FeatureToggle(key: "map_clusters", defaultValue: true)
]
```

NetChecker does not replace your flag service, it only overrides its answer:

```swift
func isEnabled(_ key: String) -> Bool {
    FeatureToggleStore.shared.override(for: key) ?? remoteFlags[key] ?? false
}
```

Pass the values from your server to `FeatureToggleStore.shared.setRemoteValues(_:)`, so the inspector shows the original value next to an override. Observe `.netCheckerFeatureToggleDidChange` to update the UI at once.

## Mocks

Keep mocks next to the feature they belong to:

```swift
let historyMocks = MockCollection(id: "history", title: "History", selection: .single, rules: [
    MockRule(name: "Empty", matching: .url("*/v1/history*"), action: .respond(.json("[]"))),
    MockRule(name: "Server error", matching: .url("*/v1/history*"), action: .respond(MockPresets.serverError)),
    MockRule(name: "Offline", matching: .url("*/v1/history*"), action: .error(.noConnection)),
    MockRule(name: "Slow", matching: .url("*/v1/history*"), action: .delay(seconds: 3))
])
```

The rules are off until someone turns them on in the inspector, and the choice is remembered. With `.single` only one rule of the collection works at a time. A rule deleted in the inspector stays deleted after a relaunch; **Restore App Mocks** in the menu brings it back.

One-off mocks from code, for example in UI tests:

```swift
MockEngine.shared.mockJSON(url: "*/v1/users/*", json: #"{"id": 1}"#)
MockEngine.shared.mockError(url: "*/v1/payments*", error: .timeout)
MockEngine.shared.isEnabled = true
```

A rule can also match by method, host, headers or body text, and stop after a number of uses. When several rules match, the highest `priority` wins:

```swift
MockEngine.shared.addRule(MockRule(
    name: "Session expired once",
    priority: 10,
    matching: MockMatching(urlPattern: "*/v1/*", method: .post),
    action: .respond(MockPresets.unauthorized),
    limits: .once()
))
```

## Interception

```swift
var interceptor = InterceptorConfiguration()
interceptor.captureHosts = ["api.example.com"]       // only these hosts
interceptor.ignorePathPatterns = ["/health$"]        // regular expressions
interceptor.maxRecords = 500                         // 1000 by default
interceptor.maxBodySizeToCapture = 1_000_000         // 10 MB by default
interceptor.level = .basic                           // only URLSession.shared; .full covers all sessions
```

To accept a self-signed certificate of a local server:

```swift
TrafficInterceptor.shared.allowSelfSignedCertificates(for: ["localhost"])
```

## Access from code

```swift
var filter = TrafficFilter()
filter.onlyErrors = true
let errors = TrafficStore.shared.records(matching: filter)

let report = FullAPIFormatter.text(for: errors, hidingSecrets: true)
let statistics = TrafficStatistics(from: errors)
```

`TrafficStore.shared.$records` is a Combine publisher with all requests.

## MCP server for AI tools

NetChecker can run an [MCP](https://modelcontextprotocol.io) server, so Claude Code or Cursor can read the traffic of your app, send requests with its session and run actions you register.

```
Claude Code / Cursor  →  netchecker-mcp.js  →  NetChecker in your app, port 9876
```

**1.** Turn the server on in **Settings → AI Tools (MCP)**, or from code:

```swift
var interceptor = InterceptorConfiguration()
interceptor.mcp = MCPConfiguration(enabled: true, token: "any-secret-string")
NetChecker.start(NetCheckerConfiguration(interceptor: interceptor))
```

Anyone in the same network can connect while the server is on, unless you set a `token`.

**2.** Add the bridge to `.mcp.json`. It needs only Node.js:

```json
{
  "mcpServers": {
    "netchecker": {
      "command": "node",
      "args": ["/path/to/netchecker-mcp.js"],
      "env": {
        "NETCHECKER_URL": "http://<DEVICE_IP>:9876",
        "NETCHECKER_TOKEN": "any-secret-string"
      }
    }
  }
}
```

The address is shown in the inspector and in the Xcode console. The simulator does not need it.

| Tool | What it does |
|---|---|
| `netchecker_status` | Checks the connection |
| `netchecker_list`, `netchecker_get_record` | Read recorded requests |
| `netchecker_execute` | Sends a request from the device |
| `netchecker_triggers`, `netchecker_trigger` | List and run the actions of your app |
| `netchecker_log` | Adds a step of the AI tool to the log |
| `netchecker_flow_start`, `netchecker_flow_end` | Group steps into a flow, which can become mocks or a Swift test |
| `netchecker_clear` | Deletes recorded requests |

An action is any code of your app with a name:

```swift
MCPActionRegistry.shared.register(
    tag: "open_profile",
    name: "Open Profile",
    description: "Navigate to a user profile",
    parameters: ["userId"]
) { params in
    let id = params["userId"] ?? "me"
    await AppRouter.shared.push(.profile(id))
    return "Opened profile \(id)"
}
```

## Limitations

- Only `URLSession` is recorded. Alamofire and other libraries built on it work.
- Sessions created before `NetChecker.start()` are not recorded, except `URLSession.shared`.
- WebSockets, `WKWebView`, and background sessions are not recorded.

## Migrating from 1.x

| 1.x | 2.0 |
|---|---|
| `TrafficInterceptor.shared.start()` and `.trafficInspector()` | `NetChecker.start()` |
| `.netChecker(triggerOnShake:presentationStyle:enabled:)` | `.netChecker(_:isEnabled:)` with `launchers` in the configuration |
| `TrafficListView()` | `NetCheckerView()` |
| `Environment`, `EnvironmentGroup(sourcePattern:)`, `addQuickOverride` | `ServerEnvironment`, `EnvironmentGroup(name:environments:additionalHosts:)` |
| `CURLFormatter`, `HARFormatter` | `FullAPIFormatter` |
| `BreakpointEngine` | Removed. Use Edit & Retry or a mock |
| `SSLInspector` and the SSL dashboard | Removed |

`MockEngine`, `MockRule`, `MockMatching` and `TrafficStore` keep their names. `.trafficInspector()` still works but is deprecated.

## Support

Report bugs and ask for features in [GitHub Issues](https://github.com/shakhzodsunnatov/NetChecker/issues).

MIT License.
