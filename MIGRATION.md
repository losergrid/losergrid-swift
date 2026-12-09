# From UsergridSDK

| Historical API | LosergridKit |
|---|---|
| Global Usergrid client | App-scoped `LGClient` actor |
| Completion callbacks | `try await` |
| UsergridEntity | Your `Codable & Sendable` struct, or `LGEntity` for dynamic JSON |
| UsergridQuery | `LGQuery(ql:limit:)` or validated `within` factory |
| Collection paging | `for try await page in client.pages(...)` |
| User login | `login(username:password:)` |
| Device/push methods | Unavailable until server support exists |
| CocoaPods | Swift Package Manager |

This is a new API, not a source-compatible replacement. Import `LosergridKit`.
`query` reads one page; use `pages` for all results. Entity timestamps stay in the server's
wire format; typed models should use epoch milliseconds for created/modified.
URLs are built from individual path segments. Do not supply slash-separated paths.
