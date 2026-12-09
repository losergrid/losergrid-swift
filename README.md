# LosergridKit

Modern Swift 6 client for [Losergrid](https://github.com/losergrid/losergrid).
iOS 17+ and macOS 14+, Swift Package Manager, no dependencies.

```swift
import LosergridKit
let client = try LGClient(baseURL: URL(string: "https://your-server.example")!,
                          organization: "acme", application: "demo")
try await client.login(username: "ada", password: "secret")
struct Place: Codable, Sendable { let uuid: String; let name: String }
let places: [Place] = try await client.query("places")
for try await page in client.pages(["places"], as: Place.self) {
    print(page.entities)
}
```

Add `https://github.com/losergrid/losergrid-swift` as a package dependency
(using a commit revision until the first release), then select `LosergridKit`.

## API

- `query` returns one page's entities; `page` includes the cursor; `pages` lazily fetches pages.
- `save(["places"], value: place, as: Place.self)` creates; pass an entity id and `update: true` to update.
- `delete(["places", id])` deletes.
- `connect(from: ["users", id], relationship: "following", to: ["users", other])` creates an edge; `remove: true` deletes it.
- `feed(owner: id, as: Activity.self)` reads a user feed. Use `save(["users", id, "activities"], value: activity, as: Activity.self)` to post.
- `LGQuery(ql: "name = 'Ada'", limit: 20)` sends raw ql; `LGQuery.within` validates geo coordinates.
- `upload(_:to:contentType:)` uses Losergrid's direct binary PUT. `download` returns binary data.
- `login`, `refresh`, `logout` manage app-user auth. Concurrent refresh callers share one rotation.
- On Apple platforms `LGKeychain` provides explicit token persistence. Save `currentToken()` after rotation; load with `restore`. Delete the Keychain entry on logout.

Tokens stay in memory by default. Use HTTPS in production. Never distribute client secrets in an app.
No automatic retries of writes. Network and decoding errors propagate; server errors use `LGError.http`.
Keychain operations are synchronous; callers choose where to perform them. Persisting tokens is opt-in;
the client does not automatically synchronize a Keychain entry with refresh or logout.

## Development and verification

`swift test` runs protocol-stubbed transport, error, pagination and auth tests.
CI builds on macOS and Linux. Local verification: seven tests passed with Swift 6.4,
and the package compiled for the arm64 iOS 17 simulator target with the Xcode 27 SDK.
Real-server compatibility remains required before a release; stub tests do not prove it.
No push notifications or realtime subscription API is exposed: Losergrid currently has
no corresponding implementation. NATS is server-side infrastructure.

## Provenance and migration

This repository imports the full history of [apache/usergrid-swift](https://github.com/apache/usergrid-swift).
The modern implementation lives in `Sources/LosergridKit`; historical Swift 3 sources,
Xcode projects, samples and tests remain for reference, outside the package targets.
The historical CocoaPods manifest and Travis configuration are not supported build paths.
See [MIGRATION.md](MIGRATION.md). Original documentation is in [README-usergrid.md](README-usergrid.md).
Apache License 2.0; see LICENSE and NOTICE. This project is independent of the Apache Software Foundation.
