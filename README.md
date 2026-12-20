<p align="center" width="100%">
    <img width="40%" src="https://raw.githubusercontent.com/javiermanzo/Harbor/main/Resources/Harbor.png"> 
</p>

![Release](https://img.shields.io/github/v/release/javiermanzo/Harbor?style=flat-square)
![CI](https://img.shields.io/github/actions/workflow/status/javiermanzo/Harbor/ci.yml?style=flat-square)
[![Swift](https://img.shields.io/badge/Swift-6.0-orange?style=flat-square)](https://img.shields.io/badge/Swift-6.0-orange?style=flat-square)
[![Platforms](https://img.shields.io/badge/Platforms-macOS_iOS-yellowgreen?style=flat-square)](https://img.shields.io/badge/Platforms-macOS_iOS-yellowgreen?style=flat-square) 
[![Swift Package Manager](https://img.shields.io/badge/Swift_Package_Manager-compatible-orange?style=flat-square)](https://swiftpackageindex.com/javiermanzo/Harbor)

**Harbor is a Swift 6 networking library for iOS and macOS.** Define each request as a small `Sendable` struct. Configure authentication, retries and logging once and reuse them across API calls, WebSocket handshakes and image downloads.

[Install with Swift Package Manager](#installation) · [Make your first request](#making-requests) · [Explore the example app](#example-app) · [Integrate with a coding agent](#ai-assistant-skills)

## Choose a product

| Add this product | When you need to… | Integration guide |
| --- | --- | --- |
| [`Harbor`](#basic-usage) | Make typed REST requests, upload files, stream cached and fresh responses or mock an endpoint. | [REST](.agents/skills/harbor/SKILL.md) |
| [`HarborJRPC`](#json-rpc) | Send JSON-RPC 2.0 calls, notifications or batches and match replies by ID. | [JSON-RPC](.agents/skills/harbor-jrpc/SKILL.md) |
| [`HarborWebSocket`](#websocket) | Exchange messages over a persistent connection with async iteration and keep-alive pings. | [WebSocket](.agents/skills/harbor-websocket/SKILL.md) |
| [`HarborImage`](#images) | Display remote images in SwiftUI, fetch bytes, process images or prefetch them for offline use. | [Images](.agents/skills/harbor-image/SKILL.md) |

Harbor uses `async/await` under Swift 6 strict concurrency. REST and image loads return typed responses. JSON-RPC also offers a throwing API, and WebSocket operations throw `HWebSocketError`.

## Table of Contents
- [Requirements](#requirements)
- [Installation](#installation)
- [Basic Usage](#basic-usage)
  - [Request Protocols](#request-protocols)
  - [Making Requests](#making-requests)
  - [Requests with a Body](#requests-with-a-body)
  - [Handling Errors](#handling-errors)
  - [Cancelling Requests](#cancelling-requests)
- [Advanced Usage](#advanced-usage)
  - [Configuration](#configuration)
  - [Authentication](#authentication)
  - [Retry Policies](#retry-policies)
  - [Security (mTLS & SSL Pinning)](#security-mtls--ssl-pinning)
  - [Custom URLSession](#custom-urlsession)
  - [Advanced Caching](#advanced-caching)
  - [Multipart Requests](#multipart-requests)
  - [Streaming Requests](#streaming-requests)
  - [JSON-RPC](#json-rpc)
  - [WebSocket](#websocket)
  - [Images](#images)
  - [Debugging & Logging](#debugging--logging)
  - [Mocking](#mocking)
- [Example app](#example-app)
- [AI Assistant Skills](#ai-assistant-skills)
- [Contributing](#contributing)
- [License](#license)

---

## Requirements
- Swift 6.0+ (Xcode 16+)
- iOS 15.0+ / macOS 14.0+

## Installation

### Swift Package Manager
Add the following to your `Package.swift` file:

```swift
dependencies: [
    .package(url: "https://github.com/javiermanzo/Harbor.git", from: "4.1.0")
]
```

Then add the products you need to your target:

```swift
.target(
    name: "MyApp",
    dependencies: [
        .product(name: "Harbor", package: "Harbor"),
        .product(name: "HarborJRPC", package: "Harbor"),      // Only if you need JSON-RPC support
        .product(name: "HarborWebSocket", package: "Harbor"), // Only if you need WebSocket support
        .product(name: "HarborImage", package: "Harbor")      // Only if you need image loading
    ]
)
```

`HarborWebSocket` and `HarborImage` do not need `Harbor`: they carry the shared configuration (`Harbor.setAuthProvider(_:)`, SSL pinning, mTLS, logging, retry policy) and link none of the REST code (cache, mocks, request protocols). Add `Harbor` only if you also make REST requests.

---

## Basic Usage

Harbor is protocol-oriented: you declare each request as a `struct` conforming to the protocol of its HTTP method. Requests are `Sendable` values, so they can be created anywhere and sent from any concurrency context.

### Request Protocols

| Protocol | Method | `request()` returns |
| --- | --- | --- |
| `HGetRequestProtocol` | GET | `HResponseWithResult<Model>` |
| `HPostRequestProtocol` | POST | `HResponse` |
| `HPutRequestProtocol` | PUT | `HResponse` |
| `HPatchRequestProtocol` | PATCH | `HResponse` |
| `HDeleteRequestProtocol` | DELETE | `HResponse` |

Every requirement except `url` (plus the `Model` of a GET and `bodyParameters` for body requests) has a default: `needsAuth` (`false`), `retryPolicy` (`nil`), `pathParameters`, `headerParameters`, `queryParameters`, `cacheType`, `timeoutInterval`, `multipartBody`, `rawBody` (all `nil`). All requirements are get-only, so you can implement them as `let` constants or computed properties. The `url` must use the `http` or `https` scheme; anything else (such as `file://`) fails with `.malformedRequest(reason:)`.

### Making Requests

A GET request declares its `url` and the `Model` it decodes to. `request()` never throws: it returns an `HResponseWithResult<Model>` that is either `.success(model)` or `.error(HRequestError)`.

```swift
import Harbor

struct User: Codable, Sendable {
    let id: Int
    let name: String
}

struct GetUserRequest: HGetRequestProtocol {
    typealias Model = User

    let userId: Int

    let url = "https://api.example.com/users/{id}"
    var pathParameters: [String: String]? { ["id": String(userId)] }
    var queryParameters: [String: String]? { ["include": "profile"] }
}

func loadUser() async {
    switch await GetUserRequest(userId: 1).request() {
    case .success(let user):
        print(user.name)
    case .error(let error):
        print("Error: \(error.localizedDescription)")
    }
}
```

Path parameters replace `{name}` placeholders and are percent-encoded (`/` becomes `%2F`, so a value always stays inside one path segment; `..` segments are rejected). Query values are strictly percent-encoded (`+` is sent as `%2B`) and sorted, so the same request always produces the same URL.

To decode with a custom decoder, override `parseData(data:model:)`; the same method is used for cached bodies.

### Requests with a Body

POST, PUT and PATCH requests provide `bodyParameters` (JSON by default). Their `request()` returns an `HResponse` (`.success` or `.error(HRequestError)`).

```swift
struct CreateUserRequest: HPostRequestProtocol {
    let name: String

    let url = "https://api.example.com/users"
    var bodyParameters: [String: Any]? {
        ["name": name, "role": "admin"]
    }
}

func createUser() async {
    if case .error(let error) = await CreateUserRequest(name: "Jane").request() {
        print("Failed: \(error)")
    }
}
```

`bodyParameters` is a get-only requirement: a computed property keeps the request a plain `Sendable` struct (a stored `[String: Any]` would require `@unchecked Sendable`). A body that `JSONSerialization` cannot encode fails with `HRequestError.malformedRequest(reason:)` instead of being sent empty.

The body is the first non-nil of `rawBody`, `multipartBody` and `bodyParameters`. To send pre-encoded data (for example an `Encodable` model) use `rawBody`, which is sent as-is with `Content-Type: application/json` unless the default headers or `headerParameters` set a `Content-Type` (header names match case-insensitively, so `content-type` also replaces it):

```swift
struct UpdateUserRequest: HPutRequestProtocol {
    let user: User

    var url: String { "https://api.example.com/users/\(user.id)" }
    var bodyParameters: [String: Any]? { nil }
    var rawBody: Data? { try? JSONEncoder().encode(user) }
}
```

### Handling Errors

`HRequestError` is `Equatable` and covers HTTP and transport failures:

```swift
func handle(_ error: HRequestError) {
    switch error {
    case .api(let statusCode, let data):
        print("HTTP \(statusCode), \(data.count) bytes")
    case .noConnection, .timeout, .cannotFindHost, .cannotConnectToHost:
        print("Network problem: \(error.localizedDescription)")
    case .certificate:
        print("TLS or SSL pinning validation failed")
    case .authNeeded, .authProviderNeeded:
        print("Authentication required")
    case .codable(let modelName, let underlying):
        print("Could not decode \(modelName): \(underlying)")
    case .malformedRequest(let reason):
        print("Invalid request: \(reason ?? "-")")
    case .cancelled:
        break
    case .networkFailure(let urlError):
        print("URLError \(urlError.code)")
    case .unknown(let underlying):
        print("Unexpected: \(underlying)")
    case .invalidHttpResponse, .noCachedDataFound:
        print(error.localizedDescription)
    }
}
```

### Cancelling Requests

Requests follow structured concurrency: cancel the `Task` that awaits them and the request finishes with `HRequestError.cancelled`.

```swift
let task = Task {
    await GetUserRequest(userId: 1).request()
}

// Somewhere else:
task.cancel()
```

---

## Advanced Usage

### Configuration

Global configuration lives in the `Harbor` enum, isolated to `@HRequestManagerActor`, so every setter is called with `await`. Authentication, default headers, timeouts, cookies, SSL pinning, mTLS, the custom `URLSession` and logging are shared: configure them once and `Harbor`, `HarborJRPC` and `HarborWebSocket` all follow them. Retry policies are set per request.

```swift
// Headers sent with every request
await Harbor.setDefaultHeaderParameters(["X-Client-Version": "1.0.0"])

// Idle timeout per request (default 15 seconds). A request can override it with `timeoutInterval`.
await Harbor.setDefaultTimeoutInterval(30)

// Maximum duration of a whole transfer in sessions built by Harbor (default nil: system default of 7 days)
await Harbor.setDefaultResourceTimeoutInterval(300)

// Let requests use the shared cookie storage (default false)
await Harbor.setHTTPShouldHandleCookies(true)
```

Harbor builds its own `URLSession`s and keeps up to four of them alive, one per cache/cookie configuration, so connections are reused. They are rebuilt when a session-affecting setting (timeouts, cookies, mTLS, SSL pinning) changes.

**Connectivity:** a request fails fast with `.noConnection` only when the network path is unsatisfied. In that case GET requests return a cached response instead when one is usable (a fresh entry, an entry within its `stale-if-error` window, or a `URLCache` response); other network errors fall back to `stale-if-error` content only. For `needsAuth` requests the lookup uses the credential remembered from the last successful online request for that URL, without calling the auth provider; when nothing is remembered the provider is asked for its current header. The entry stored without credentials is never served. In DEBUG and simulator builds network availability is assumed; call `await Harbor.setAssumeNetworkAvailableInDebug(false)` to exercise offline flows.

### Authentication

Harbor injects authorization headers and handles 401 refresh flows through `HAuthProviderProtocol`.

```swift
actor MyAuthProvider: HAuthProviderProtocol {
    private var token = "my-token"

    func getAuthorizationHeader() async -> HAuthorizationHeader? {
        // Returning nil sends the request without an authorization header.
        HAuthorizationHeader(key: "Authorization", value: "Bearer \(token)")
    }

    func authFailed() async {
        // Called once per request when a 401 cannot be recovered with the current header.
        // Refresh the token here; Harbor re-sends the request if the header changed.
        token = "refreshed-token"
    }
}

func configureAuth() async {
    await Harbor.setAuthProvider(MyAuthProvider())
}
```

Set `needsAuth` to `true` on the requests that must carry the header:

```swift
struct SecretData: Codable, Sendable {
    let value: String
}

struct SecureRequest: HGetRequestProtocol {
    typealias Model = SecretData
    let url = "https://api.example.com/secret"
    let needsAuth = true
}
```

On a 401, Harbor asks the provider for its current header. If it already differs from the rejected one (another request's refresh finished meanwhile), the request is sent again with it without calling `authFailed()`. Otherwise Harbor calls `authFailed()` exactly once per request (concurrent requests rejected with the same credential share a single call) and, if the provider then returns a different header, sends the request once more with it. When no re-send is possible, or the re-sent request is rejected again, the request fails with `.authNeeded`; by then `authFailed()` has been called exactly once. A request cancelled while it waits for `authFailed()` stops waiting and fails with `.cancelled`, and replacing the provider (e.g. on logout) while a refresh runs makes the waiting requests give up instead of retrying with the old provider's header. A `401` on a request without `needsAuth` is `.authNeeded` too (the provider is not consulted and the body is not returned).

Cached responses are keyed by URL only, with both `.custom` and `.urlCache`: no credential is ever part of a cache key, not even as a hash. Neither the auth provider's header nor any header Harbor treats as sensitive (`Authorization`, `Proxy-Authorization`, `Cookie`, `X-API-Key`, the keys added with `Harbor.updateLogSensitiveKeys(_:)`, ...) separates entries, so **responses for the same URL are shared by every account: call `await Harbor.clearAllCache()` whenever the signed-in account changes (logout, switching accounts)**, or the next account can read the previous one's responses. A response whose `Vary` names a sensitive header (`Vary: Authorization`, `Vary: Cookie`) is stored like `Vary: *`: it is never served without asking the server, and the stored body is only used when the server answers its validators with `304 Not Modified`. A `needsAuth` request sent without a credential (the provider returned `nil`) is neither cached nor served from cache. Replacing the provider does not delete existing entries. A response whose request was in flight when `Harbor.clearAllCache()` or `Harbor.setAuthProvider(_:)` ran is still returned to its caller, but it is not written to the cache nor remembered for offline lookups.

### Retry Policies

Set `retryPolicy` to retry transient failures with exponential backoff and jitter.

```swift
struct Feed: Codable, Sendable {
    let items: [String]
}

struct ResilientRequest: HGetRequestProtocol {
    typealias Model = Feed
    let url = "https://api.example.com/feed"
    let retryPolicy: HRetryPolicy? = HRetryPolicy(maxRetries: 3, baseDelay: 0.5)
}
```

What is retried:
- HTTP statuses in `retryableStatusCodes` (default 408, 425, 429, 500, 502, 503, 504). Other statuses such as 400, 404 or 422 return immediately.
- Transient `URLError`s (timeouts, lost connection, failed secure connection, no network, host not found or unreachable). Cancellation, certificate (`.certificate`) and malformed-URL errors, and non-network errors, are never retried.
- A `Retry-After` header on 429/503 responses (seconds or HTTP date) replaces the backoff when it is at most `HRetryPolicy.maxDelay` (60 seconds). A longer `Retry-After` is not waited for: the request returns `.api(429/503)` immediately.
- POST and PATCH are not idempotent, so they are only retried after a failure that happened before the request reached the server (host not found, connection refused, no network), unless you opt in with `retryNonIdempotentRequests: true`.

```swift
struct SubmitOrderRequest: HPostRequestProtocol {
    let url = "https://api.example.com/orders"
    var bodyParameters: [String: Any]? { ["sku": "A-1"] }
    // The endpoint is idempotent (deduplicated by the server), so 5xx responses are retried too.
    let retryPolicy: HRetryPolicy? = HRetryPolicy(maxRetries: 2,
                                                  retryableStatusCodes: [502, 503, 504],
                                                  retryNonIdempotentRequests: true)
}
```

### Security (mTLS & SSL Pinning)

#### SSL Pinning
Pins are `base64(SHA256(SubjectPublicKeyInfo))` hashes (RSA keys of any size and EC P-256, P-384 and P-521 keys). Generate them with `Harbor.computePin(for:)` or OpenSSL:

```bash
openssl x509 -in cert.pem -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | openssl base64
```

```swift
func configurePinning() async {
    // Include a backup pin to survive key rotation.
    let pins = ["YLh1dUR9y6Kja30RrAn7JKnbQG/uEtLMkBgFF2Fuihg=", "Vjs8r4z+80wjNcr1YKepWQboSIRi63WsWXhIMN+eWys="]

    // Apply to every host
    await Harbor.setSSLPinningKeys(pins)

    // Or scope pins to specific hosts (they take precedence over the global pins)
    await Harbor.setSSLPinningKeys(pins, forHosts: ["api.example.com"])
}
```

A failed pin, a rejected client identity or a certificate-specific TLS error (untrusted, expired or unknown-root server certificate) fails the request with `HRequestError.certificate`. A generic `URLError.secureConnectionFailed` is reported as `.networkFailure` and treated as a transient failure.

Hosts must be bare host names (`api.example.com`, punycode for internationalized names), matched exactly: a value with a scheme, a port, a path or non-ASCII characters can never match, so it logs a security warning and is ignored. An empty pin list rejects every connection it applies to (pass `nil` to stop pinning).

#### mTLS
The client identity is extracted from a PKCS#12 archive off the actor. The password provider is called once, when the identity is extracted, and the password is not retained. Scope the identity to the hosts that request it so it is never offered to other servers.

```swift
func configureMTLS(certURL: URL) async throws {
    let mTLS = HMTLS(p12FileUrl: certURL, hosts: ["api.example.com"]) {
        "myPassword" // e.g. read it from the keychain
    }
    try await Harbor.setMTLS(mTLS) // throws HMTLSError if the identity cannot be extracted

    // To disable it again:
    // await Harbor.clearMTLS()
}
```

The identity is imported into memory only on iOS and on macOS 15 and later; on macOS 14, `SecPKCS12Import` persists it to the login keychain. The latest `setMTLS(_:)` or `clearMTLS()` call wins: an import still waiting for its password when a later call arrives changes nothing and throws `CancellationError`.

#### Redirects
When a redirect leaves the original origin (scheme, host or port), Harbor strips credentials from the redirected request: the auth provider's header and every header named after a sensitive key (`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`, `X-API-Key`, `Sec-WebSocket-Protocol`, any `…-Token`, `…-Secret`, ...).

### Custom URLSession

`Harbor.setCustomURLSession(_:)` makes Harbor use your session as-is (pass `nil` to restore the default). SSL pinning, mTLS and redirect credential stripping are implemented by Harbor's session delegate, so **they are not applied to a custom session unless it uses the delegate returned by `Harbor.makeURLSessionDelegate()`** (or your own delegate forwards to it). Harbor logs a warning when pins or mTLS are configured and the custom session bypasses them, and when its delegate was created before the last pin or mTLS change.

```swift
func configureCustomSession() async {
    // Configure pins and mTLS first: the delegate captures the configuration when it is created.
    let delegate = await Harbor.makeURLSessionDelegate()
    let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
    await Harbor.setCustomURLSession(session)
}
```

Per-request and default timeouts still apply to a custom session (they are set on each `URLRequest`); its cache, cookie and resource-timeout settings are its own.

### Advanced Caching

By default Harbor uses `.urlCache` (`URLCache.shared` with the protocol cache policy). Switch to Harbor's custom memory + disk cache for full control:

```swift
func configureCache() async {
    let config = HCache.Configuration(
        expirationTime: .oneHour,
        maxObjectSizeInMBs: 10,
        memoryCacheCapacityInMBs: 100,
        diskCacheCapacityInMBs: 500
    )
    await Harbor.setDefaultCacheType(.custom(config))
}
```

The custom cache:
- honors `Cache-Control` (`no-store`, `no-cache`, `must-revalidate`, `max-age`, `stale-while-revalidate`, `stale-if-error`), `Expires` (an invalid one, such as `0`, means already expired), `Age`, `Date` and `Vary` (Vary'd header values are stored hashed on disk); a `no-store` response, or a body larger than `maxObjectSizeInMBs`, also evicts the previous entry for that key;
- revalidates stored entries with `If-None-Match` / `If-Modified-Since` and serves the cached body on `304 Not Modified`, refreshing it with the 304's headers (a `no-store` 304 removes it). A 304 without a usable cached body, or validating another `ETag` than the stored one, triggers one unconditional refetch. A validator you set yourself in `headerParameters` is kept, Harbor does not inject its own, and a 304 answering it is returned to you as `.api(statusCode: 304, data:)`;
- keeps expired entries without validators while their `stale-if-error` window still allows serving them;
- ignores the shared-cache-only directives `s-maxage` and `proxy-revalidate` (it is a private cache);
- evicts least-recently-used entries when the disk capacity is exceeded (the directory is shared: a per-request configuration can raise the capacity, never shrink it);
- keys entries by URL only: no credential (the auth provider's header, or a sensitive header such as `Authorization`, `Cookie` or `X-API-Key`) is part of the key, and a `Vary` naming a sensitive header is handled like `Vary: *`. Entries are shared by every account, so **call `await Harbor.clearAllCache()` when the signed-in account changes** (see [Authentication](#authentication)).

A GET request can keep a success status out of the cache by overriding `shouldCache(statusCode:)` (for example to return `false` for a `202 Accepted`, so it doesn't replace the good copy).

Override the cache per request with `.custom(...)`, `.urlCache(urlCache:requestCachePolicy:)` or `.disabled`:

```swift
struct CachedRequest: HGetRequestProtocol {
    typealias Model = User
    let url = "https://api.example.com/user"
    let cacheType: HCache.CacheType? = .custom(HCache.Configuration(expirationTime: .oneDay))
}
```

Read or clear the cache directly:

```swift
func inspectCache() async {
    let request = GetUserRequest(userId: 1)

    // Cached ETag, if any
    let eTag = await request.cachedETag()

    // Cached model, unless the entry is stale; no network call
    let cachedUser = await request.cache()

    // Remove this request's entry
    await request.clearCache()

    // Remove everything (custom cache, URLCache.shared and configured URLCaches). Call it
    // whenever the signed-in account changes: entries are keyed by URL, never by credential.
    await Harbor.clearAllCache()

    print(eTag ?? "-", cachedUser?.name ?? "-")
}
```

With `.urlCache`, `cache()` and the cached element of `requestStream(source: .cacheAndRemote)` serve the stored response unless it is explicitly stale (`no-cache` / `no-store`, an elapsed `max-age` / `Expires` lifetime after `Age` and `stale-while-revalidate` are accounted for, or an elapsed `Last-Modified` heuristic when `Date` is present). Responses without freshness headers are served.

### Multipart Requests

Provide `multipartBody` with `HFormValue` values. Text fields use `.text`, files use `.file(url:mimeType:fileName:)`; file parts are streamed from a temporary file instead of being loaded into memory.

```swift
struct UploadAvatarRequest: HPostRequestProtocol {
    let imageURL: URL

    let url = "https://api.example.com/upload"
    var bodyParameters: [String: Any]? { nil }
    var multipartBody: [String: HFormValue]? {
        [
            "username": .text("Javier"),
            "avatar": .file(url: imageURL, mimeType: "image/png", fileName: "avatar.png")
        ]
    }
}
```

### Streaming Requests

`requestStream(source:)` returns an `AsyncThrowingStream` that yields the cached model and/or the remote model, each tagged with its origin. It yields at most one cached element and one remote element. An answer served from the cache because the network could not answer (offline, or `stale-if-error` after a failing server) is tagged `.cache`: it is the device's copy, not the server's word.

```swift
func streamUser() async {
    do {
        for try await (user, origin) in GetUserRequest(userId: 1).requestStream(source: .cacheAndRemote) {
            print("\(origin == .cache ? "Cached" : "Fresh"): \(user.name)")
        }
    } catch {
        print("Remote request failed: \(error)")
    }
}
```

Sources: `.cacheOnly` (throws `HRequestError.noCachedDataFound` on a miss), `.remoteOnly` and `.cacheAndRemote` (yields the cached value first when present, then the remote one; throws if the remote request fails). Cancelling the consuming task cancels the request.

### JSON-RPC

The `HarborJRPC` product implements JSON-RPC 2.0, including batches and notifications. Requests use the same transport as Harbor (auth provider, mTLS, pinning, logging), and `import HarborJRPC` also brings `Harbor`.

```swift
import HarborJRPC

func configureRPC() async {
    await HarborJRPC.configure(url: URL(string: "https://rpc.example.com")!, jrpcVersion: "2.0")
}

struct BlockNumberRequest: HJRPCRequestProtocol {
    typealias Model = String
    let method = "eth_blockNumber"
}

struct GetBalanceRequest: HJRPCRequestProtocol {
    typealias Model = String
    let address: String

    let method = "eth_getBalance"
    var parameters: HJRPCParams? { .positioned([address, "latest"]) }

    // JSON-RPC calls are POSTs: read-only methods must opt in to be retried after a timeout or a 5xx.
    let retryPolicy: HRetryPolicy? = HRetryPolicy(maxRetries: 3, retryNonIdempotentRequests: true)
}

func readChain() async throws {
    // request() throws an HJRPCRequestError; requestResult() returns HJRPCResponse<Model> instead.
    let blockNumber = try await BlockNumberRequest().request()

    do {
        let balance = try await GetBalanceRequest(address: "0x0000000000000000000000000000000000000000").request()
        print(blockNumber, balance)
    } catch HJRPCRequestError.jrpcError(let rpcError) {
        // Error objects are surfaced even when the server answers with a 4xx/5xx status
        // (except a 401, which goes through the auth flow and ends in .authNeeded).
        print(rpcError.code, rpcError.message, rpcError.httpStatusCode ?? 200)
    }
}
```

Batches send several requests in one HTTP call. `HarborJRPC.batch(_:)` is `async throws`: it throws when the batch as a whole fails, and returns one `HJRPCBatchResponse` per request that is not a notification, **in request order** (Harbor matches the server's answers by id, so ids must be unique; results as `HJSONValue`). A request the server did not answer is an `.error` with `.invalidResponse`, and answers matching no request (such as an error with a `null` id) come last. An empty batch returns `[]` without a network call. As with a single call, every element of a 2xx response must carry the configured `jsonrpc` version; an element that does not is an `.error` with `.invalidResponse` and does not fail the rest of the batch.

```swift
func batchCalls() async throws {
    let responses = try await HarborJRPC.batch([BlockNumberRequest(), GetBalanceRequest(address: "0x0")])
    for response in responses {
        switch response {
        case .success(let id, let result):
            print(id?.description ?? "-", result)
        case .error(let id, let error):
            print(id?.description ?? "-", error.localizedDescription)
        }
    }
}
```

Other details:
- Parameters are `.named([String: any Encodable & Sendable])` or `.positioned([any Encodable & Sendable])`. A value JSON cannot represent (e.g. `Double.nan`) fails with `HJRPCRequestError.codable` instead of being sent as `null`.
- Set `endpoint: URL?` on a request to call another endpoint than the configured one.
- Notifications set `isNotification = true` and are sent with `notify()`; `request()` on one fails with `.invalidRequest` without sending it.
- `timeoutInterval` overrides Harbor's default for a call (a batch uses the longest of its requests, counting those without one at the default).
- `HJRPCRequestError` is `Equatable`, and debug logs name your request type and method.
- Integers beyond `Int` decode as `HJSONValue.decimal`. Their digits are exact on iOS 18 / macOS 15 and later (swift-foundation `JSONDecoder`); on earlier OS versions they may be rounded through `Double`. The same applies to big integers passed in `HJRPCParams`.

### WebSocket

The `HarborWebSocket` product opens WebSocket connections (RFC 6455) on `URLSessionWebSocketTask`. The handshake goes through Harbor's pipeline (auth provider with the `401` refresh flow, default headers, retry policy, mTLS, pinning, custom session, logging); the open connection is an actor that streams messages and sends yours.

```swift
import HarborWebSocket

struct ChatSocket: HWebSocketRequestProtocol {
    let url = "wss://chat.example.com/rooms/{room}"
    let pathParameters: [String: String]?
    let needsAuth = true
    let subprotocols = ["chat.v2"]            // Sec-WebSocket-Protocol
    let pingInterval: TimeInterval? = 30      // keep-alive; a missing pong closes the connection

    init(room: String) {
        pathParameters = ["room": room]
    }
}

struct ChatEvent: Codable, Sendable {
    let user: String
    let text: String
}

func chat() async throws {
    // connect() throws an HWebSocketError when the handshake fails.
    let socket = try await ChatSocket(room: "swift").connect()

    try await socket.send("hello")                                  // text
    try await socket.send(Data([0x01]))                             // binary
    try await socket.send(json: ["room": "swift"])                  // JSON as text

    // Ends when the connection closes: normally after a close frame (see `state`),
    // throwing when the connection is lost without one.
    do {
        for try await message in socket.messages {
            let event = try message.decode(ChatEvent.self)
            print(event.user, event.text)
        }
    } catch {
        await socket.close()   // leaving the loop by throw/break does not close the connection
        throw error
    }
}
```

Other details:
- Every requirement except `url` has a default: `pathParameters`, `queryParameters`, `headerParameters`, `subprotocols`, `needsAuth`, `retryPolicy` (handshake only; connections are never reconnected automatically), `timeoutInterval` (handshake), `pingInterval` (or `HarborWebSocket.setDefaultPingInterval(_:)`) and `maximumMessageSize`.
- `state` is `.open` or `.closed(code:reason:)`. Messages are read continuously and buffered (without limit) until iterated; iterate `messages` from one place. Cancelling the iterating task closes the connection with `.goingAway`; leaving the loop any other way does not. Call `close()` when done: a connection stays open until either side closes it. `close(code:reason:)` sends reserved codes as `.normalClosure` and cuts the reason to the 123 bytes a close frame allows.
- `ping()` waits for the pong for the connection's ping interval (10 seconds without one); `send` and `ping()` on a closed connection, or racing its close, throw `.notConnected`.
- `HWebSocketError` is the WebSocket's own error set, split by the life of a connection. Opening: `.invalidURL(reason:)`, `.authProviderNeeded`, `.authNeeded`, `.handshakeFailed(statusCode:)`, `.noConnection`, `.timeout`, `.cannotFindHost`, `.cannotConnectToHost`, `.certificate`. Open: `.notConnected`, `.pingTimeout`, `.messageTooBig`, `.connectionFailed(URLError)` (any connection lost without a close frame, including the POSIX errors `URLSession` reports for a dropped socket), `.encodingFailed` and `.decodingFailed`. Any time: `.cancelled`, `.unknown`. `messages` throws only `.connectionFailed`, `.pingTimeout` and `.messageTooBig`. `connect()`, `send`, `ping()` and `decode(_:)` use typed throws.
- `HMock` does not apply to WebSocket connections; test against a loopback server (see `.agents/skills/harbor-websocket/examples.md`).

### Images

The `HarborImage` product loads, caches, processes and shows images. Downloads go through Harbor's pipeline (auth provider with the `401` refresh flow, default headers, retry policy, mTLS, pinning, redirect policy, custom session); images are cached in memory (decoded) and on disk.

```swift
import HarborImage

// SwiftUI
HImageView(url: "https://cdn.example.com/a.jpg") { image in
    image.resizable().scaledToFill()
} placeholder: {
    ProgressView()
}
.processors([.resize(to: CGSize(width: 240, height: 240), mode: .fill), .mask(.circle)])
.downsampling(to: CGSize(width: 80, height: 80))      // decode at the displayed size
.transition(.fade())                                  // or .scale, .blur, .custom(AnyTransition, animation:)
.onSuccess { result in print(result.source) }         // optional callbacks, main actor

// One closure per phase (progress, image, error)
HImageView(request: AvatarRequest(userId: 7)) { phase in
    switch phase {
    case .empty(let progress): ProgressView(value: progress ?? 0)
    case .success(let image): image.resizable().scaledToFit()
    case .failure(let error): Text(error.localizedDescription)
    }
}
```

Without a view, with `async/await` (from code without an async context, open a `Task`; cancelling it cancels the load):

```swift
let response = await HarborImage.image(for: HImageRequest(url: url))            // never throws
let response = await HarborImage.image(for: request, onEvent: { event in ... }) // optional callback, main actor
```

Processing and compression, also available on images you already have:

```swift
HImageRequest(url: url,
              processors: [.crop(size: CGSize(width: 800, height: 800)), .roundedCorners(32), .border(width: 4, color: .white)],
              encoding: .jpeg(quality: 0.8, maxBytes: 150_000))

let thumbnail = try await HarborImage.process(photo, with: [.resize(to: CGSize(width: 512, height: 512)), .grayscale])
let upload = try await HarborImage.encode(photo, as: .heic(quality: 0.7))
```

Other details:
- Requests conform to `HImageRequestProtocol` (only `url` is required) or use `HImageRequest`. Concurrent loads of the same image share one download; cancelling one caller does not cancel the others.
- Built-in processors: resize (`.fit`, `.fill`, `.stretch`), crop, masks (circle, ellipse, rounded rect, capsule, custom path, alpha of another image), border, rotate, flip, padding, blur, tint, grayscale, brightness/contrast/saturation and overlay. Conform to `HImageProcessor` to add your own; its `identifier` is part of the cache key.
- Formats are detected from the bytes: JPEG, PNG, GIF, WebP, HEIC, AVIF, TIFF, BMP, ICO and SVG (own renderer for a documented subset; anything outside it fails with `.unsupportedFormat` instead of rendering wrong). GIF, APNG and animated WebP play in `HImageView`. Register an `HImageDecoder` for other formats. Encoding produces JPEG, PNG or HEIC (WebP is decode-only).
- Cache: `HarborImage.setCacheConfiguration(_:)`, `HImageCacheType` (`.memoryAndDisk`, `.memoryOnly`, `.diskOnly`, `.disabled`), `HImageCachePolicy` (`.useCache`, `.reloadIgnoringCache`, `.returnCacheDontLoad`), `ignoredQueryParameters` / `cacheKey` for signed URLs, offline fallback to expired entries. Keys never contain credentials: **call `HarborImage.clearCache()` when the signed-in account changes.**
- `HImagePrefetcher` and `.hImagePrefetch(_:)` warm the cache; `setMaxDownloadSizeInMBs(_:)` and `setMaxImagePixels(_:)` bound downloads and decoded pixels; `HImageMock` serves canned images in debug builds.
- See `.agents/skills/harbor-image/` for the full reference.

### Debugging & Logging

Harbor logs through [LogBird](https://github.com/javiermanzo/LogBird). Logging is enabled by default in DEBUG builds and disabled in release; `setLoggingEnabled(true)` turns it on in release builds too. Security warnings (such as a custom session bypassing SSL pinning) are always logged.

Requests opt into request/response logging, including a replayable cURL command, by conforming to `HDebugRequestProtocol`:

```swift
struct DebugUserRequest: HGetRequestProtocol, HDebugRequestProtocol {
    typealias Model = User
    let url = "https://api.example.com/users/1"
    let debugType: HDebugRequestType = .requestAndResponse // .none, .request, .response
}

func configureLogging() async {
    await Harbor.setLoggingEnabled(true)

    // Extend the sensitive keys (also .set, .reset, .clear)
    await Harbor.updateLogSensitiveKeys(.add(["signature", "otp"]))
}
```

Every logged value goes through one redaction policy: request and response headers, query values, path/query/body parameters (also inside the logged URL, together with its user info and fragment), cURL commands, response bodies and `HRequestError.api` descriptions; error descriptions never include an error's `userInfo`. Sensitive keys (`authorization`, `cookie`, `set-cookie`, `x-api-key`, `password`, `token`, `secret`, `sec-websocket-protocol`, the auth provider's header, plus the keys configured with `updateLogSensitiveKeys(_:)`) are printed as `<redacted>`. Matching is case-insensitive and ignores separators. `await Harbor.setLogSensitiveValues(true)` disables redaction (for local debugging only).

The cURL command only includes stored cookies (redacted by default) when the session sends them: with Harbor's own sessions that is when `Harbor.setHTTPShouldHandleCookies(true)` is on, reading `HTTPCookieStorage.shared`; with a custom session, according to its configuration. An explicit `Cookie` header is printed otherwise.

### Mocking

Mocks are resolved inside Harbor's request pipeline: when mocks are enabled and a mock is registered for a request type, each attempt returns the mock instead of hitting the network, still going through status handling, retries, the `401` refresh flow, caching and decoding. Mocked requests skip the connectivity check and never fail with `.authProviderNeeded`; they do carry the provider's header when `needsAuth` is set. Production code needs no changes. Mocks apply to REST requests only.

```swift
func registerMocks() async {
    // Mocks are on in DEBUG builds and off in release by default; turn them on or off with:
    await Harbor.setMocksEnabled(true)

    let mock = HMock(
        request: GetUserRequest.self,
        statusCode: 200,
        jsonResponse: #"{"id": 1, "name": "Mocked User"}"#,
        delay: 1.5, // simulate network latency
        headers: ["Cache-Control": "max-age=60"]
    )
    await Harbor.register(mock: mock)

    // Simulate an error
    await Harbor.register(mock: HMock(request: SecureRequest.self, statusCode: 401, error: .authNeeded))

    // Script a sequence: first a 503, then a success (the last response repeats)
    await Harbor.register(mockSequence: HMockSequence(request: ResilientRequest.self, responses: [
        .init(statusCode: 503),
        .init(statusCode: 200, jsonResponse: #"{"items": []}"#)
    ]))

    // Every mocked attempt (retries included) since the last removeAllMocks()
    let calls = await Harbor.mockCallCount(for: ResilientRequest.self)
    let registered = await Harbor.isMockRegistered(for: ResilientRequest.self)
    print(calls, registered)

    await Harbor.removeMock(for: ResilientRequest.self)

    await Harbor.removeAllMocks()
}
```

---

## Example app

Open [HarborExample.xcodeproj](Example/HarborExample.xcodeproj) in Xcode and run the HarborExample scheme. Choose a library on the first screen. Try [REST](Example/HarborExample/Views/Home/RESTExamples.swift) or [image demos](Example/HarborExample/Views/Home/ImageExamples.swift) individually, run an Ethereum batch or connect to the WebSocket echo server. Each demo has its own output console. Live examples need a network connection.

## AI Assistant Skills

Point your agent at the Harbor checkout matching the version in your app’s `Package.resolved`. In checkouts that include agent skills, look under `.agents/skills/`. Keep the directory structure so links between guides work.

For example, give your agent this request:

> Add an authenticated GET request for the profile endpoint. Read Harbor’s AGENTS.md, then the harbor and harbor-core skills. Follow the app’s existing dependency and authentication patterns. Show the files you changed and verify decoding and error handling with offline tests.

- [**AGENTS.md**](AGENTS.md): instructions for working on this repository (design rules, code organization, testing, CI).
- One skill per product, so an assistant only loads what the code uses:
  - [**harbor**](.agents/skills/harbor/SKILL.md): REST requests, with deep dives on request protocols, caching and testing, and copy-ready examples.
  - [**harbor-jrpc**](.agents/skills/harbor-jrpc/SKILL.md): JSON-RPC 2.0 calls, notifications and batches.
  - [**harbor-websocket**](.agents/skills/harbor-websocket/SKILL.md): WebSocket connections, pings, reconnection and testing.
  - [**harbor-image**](.agents/skills/harbor-image/SKILL.md): images, with deep dives on processing, the cache and the SVG subset.
- [**harbor-core**](.agents/skills/harbor-core/SKILL.md): what every product shares (global configuration, authentication and token refresh, SSL pinning, mTLS, custom sessions, retry policy, logging and redaction) and the architecture.
- [**harbor-migration-v3-to-v4**](.agents/skills/harbor-migration-v3-to-v4/SKILL.md): the v3 → v4 migration guide, listing every breaking change and how to refactor it.

---

## Contributing

We welcome contributions! Please see [CONTRIBUTING.md](CONTRIBUTING.md) for details on how to get started.

## License

Harbor is available under the MIT license. See the [LICENSE.md](LICENSE.md) file for more info.
