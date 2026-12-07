# Changelog

## [Unreleased]

### Added
- `cache(maxStale:)` and `requestStream(source:maxStale:)` on GET requests: the cached element may also be a copy that expired no more than `maxStale` seconds ago (`.infinity` for any age), modeled on HTTP's `max-stale` request directive (RFC 9111, section 5.2.1.2). It shows a copy at once while the remote request revalidates it (`If-None-Match` / `If-Modified-Since`) when the server's `stale-while-revalidate` window is shorter than the app wants. Opt-in: `cache()` and `requestStream(source:)` are unchanged. An entry stored `no-cache` or `must-revalidate`, or `Vary: *`, is never returned stale, and only entries the cache still holds qualify (an expired entry without validators is deleted once its windows have passed). Works with `.custom` and `.urlCache`.

## [4.1.0] - 2026-11-27

### Added

**HarborImage** (new product, depends only on `HarborCore`)
- `HImageView`: a SwiftUI view with content-and-placeholder and per-phase (`HImagePhase`: progress, image, error) initializers, modifiers for processors, encoding, cache type and policy, retry policy, downsampling at the displayed size, transitions (`.fade`, `.scale`, `.blur`, `.custom(AnyTransition, animation:)`), animated playback (`HAnimatedImagePlayback`), scale and accessibility label, and optional `.onSuccess`, `.onFailure`, `.onProgress` callbacks. A cached image shows in the first render, without placeholder nor transition.
- Direct calls without a view: `HarborImage.image(for:onEvent:)` and `data(for:onEvent:)` (`async`, never throw, optional callback on the main actor; cancelling the calling task cancels the load) and `events(for:)` (`AsyncStream<HImageEvent>`). Concurrent loads of the same URL share one download, image and byte loads alike; cancelling a caller only cancels the download when no other caller waits for it.
- `HImageRequestProtocol` / `HImageRequest`: path, query and header parameters, `needsAuth` (Harbor's auth provider and `401` refresh), retry policy, timeout, `cacheType`, `cachePolicy`, `cacheKey` and `ignoredQueryParameters` (signed URLs), `processors`, `encoding`, `targetSize` (downsampling while decoding) and `fallbackURLs`. `http(s)`, `data:` and `file:` URLs.
- Processors (`HImageProcessor`, custom ones included): resize (fit, fill, stretch), crop, masks (`HImageMaskShape`: circle, ellipse, rounded rect, capsule, custom path, alpha of another image), border, rotate, flip, padding, blur, tint, grayscale, color adjustments and overlay. `HarborImage.process(_:with:)` runs them on images the app already has.
- `HImageEncoding` (JPEG, PNG, HEIC, with `maxBytes`) for the result and the cached variant, and `HarborImage.encode(_:as:)`.
- Decoding: JPEG, PNG, GIF, WebP, HEIC, AVIF, TIFF, BMP and ICO through ImageIO (EXIF orientation applied, downsampling while decoding; files with several sizes or pages show the largest), animated GIF/APNG/WebP (`HImageAnimation`, frames decoded on demand), SVG with a dependency-free renderer for a documented subset (anything outside it, unsafe content and documents too deep or too costly to render are rejected) and `HImageDecoder` for other formats.
- Memory (decoded, sized by decoded bytes) and disk (LRU, expiration, `Caches/HarborImage`) cache: `HImageCache.Configuration`, `HImageCacheType`, `HImageCachePolicy`, `HarborImage.setCacheConfiguration(_:)`, `setDefaultCacheType(_:)`, `cached(for:)`, `store(_:for:)` and `remove(_:)` (every size and processing of the image), `clearCache(_:)`, `diskCacheSize()`, `diskCacheCount()`. Keys never contain a header or credential; a load in flight when the cache is cleared, the auth provider replaced or the image stored is not stored, and later loads never join it; expired entries are served offline and when a download fails transiently (transport, timeout, `5xx`); `Cache-Control: no-store` is not written to disk.
- `HImagePrefetcher`, `HarborImage.prefetch(_:)` and `View.hImagePrefetch(_:destination:)`; `setDefaultRetryPolicy(_:)` and `registerDecoder(_:)`; limits with `setMaxDownloadSizeInMBs(_:)` (successful responses only), `setMaxImagePixels(_:)` and `setMaxConcurrentDownloads(_:)`; `HImageMock` for previews and tests (debug builds only, answered before the disk cache and the connectivity check).

### Changed
- Example app: the home screen is an index of areas (`ExampleArea`: REST, Data, Auth and resilience, JSON-RPC and WebSocket, Images, Security, Testing and debugging) and each area opens its own screen (`Views/Home/Groups`) with one view per feature (`Views/Features/<Area>/<Feature>Section.swift`), instead of a single long screen built from one view with nine extensions. The console output and the loading flag live in a shared `ExampleRunner` injected through the environment, and the Images demo has one view per section. No behavior change.

## [4.0.0] - 2026-11-19

Upgrading from 3.0.0: items tagged **[Breaking]** need code changes. See the [migration guide](.agents/skills/harbor-migration-v3-to-v4/SKILL.md).

### Added

**Requests**
- `multipartBody: [String: HFormValue]?` (`.text(String)`, `.file(url:mimeType:fileName:)`) and `rawBody: Data?` on body requests. The body is the first non-nil of `rawBody`, `multipartBody` and `bodyParameters` (JSON). File parts are streamed from a temporary file (cancelling the request stops the copy), and text values may span several lines. `rawBody` is sent as `application/json` unless the default headers or `headerParameters` set a `Content-Type` (header names match case-insensitively).
- Per-request `timeoutInterval: TimeInterval?` with `Harbor.setDefaultTimeoutInterval(_:)`, and `Harbor.setDefaultResourceTimeoutInterval(_:)` for the whole-transfer timeout of Harbor's sessions. Timeouts are set on each `URLRequest`, so they also apply to custom sessions.
- `HRetryPolicy` (exponential backoff with jitter, `delay(forRetry:)`) and the `retryPolicy: HRetryPolicy?` request requirement. It retries `retryableStatusCodes` (default 408, 425, 429, 500, 502, 503, 504) and transient `URLError`s; other statuses, non-`URLError` failures, cancellation and certificate errors are never retried. `Retry-After` on 429/503 is honored up to `HRetryPolicy.maxDelay` (60 s); a longer value is not waited for and the request returns `.api` immediately. POST and PATCH (and therefore JSON-RPC calls) are only retried after pre-connection failures unless `retryNonIdempotentRequests` is `true`.
- Default implementations for the optional request properties (`needsAuth`, `retryPolicy`, `pathParameters`, `headerParameters`, `queryParameters`, `timeoutInterval`, `multipartBody`, `rawBody`, `cacheType`).
- `HRequestError` conforms to `LocalizedError` and `Equatable`, and has new cases `certificate`, `noCachedDataFound`, `networkFailure(URLError)`, `cannotConnectToHost` and `unknown(Error)`, mirrored (except `noCachedDataFound`) in `HJRPCRequestError`. **[Breaking]** for exhaustive `switch`es. Descriptions never print an error's `userInfo` (where `URLSession` puts the failing URL).
- `Harbor.setHTTPShouldHandleCookies(_:)` for session-level cookie handling.
- `requestStream(source:)` on GET requests: an `AsyncThrowingStream` that yields at most one cached and one remote model (`HRequestSource`), each tagged with its `HOriginType`. A cached copy that stood in for the network (offline, or `stale-if-error`) is tagged `.cache` and yielded once. It throws if the remote request fails, even after yielding a cached value.

**Caching**
- Multi-layer cache (memory + disk, LRU) `HCache` with `HCache.Configuration` (`expirationTime`, `maxObjectSizeInMBs`, `memoryCacheCapacityInMBs`, `diskCacheCapacityInMBs`; values below 1 MB are clamped to 1; a per-request configuration can raise the shared memory and disk limits, never shrink them; while the default cache type is not `.custom`, the limits are those of the per-request `.custom` configurations) and the `.urlCache`, `.custom` and `.disabled` types, set with `Harbor.setDefaultCacheType(_:)` or the per-request `cacheType`. `TimeInterval` helpers (`.oneMinute` ... `.oneYear`, `.noExpiration`) for expiration times.
- GET requests gain `cache()`, `cachedETag()` and `clearCache()` (all work with `.custom` and `.urlCache`), and `shouldCache(statusCode:)` (default `true`) to keep a non-final success such as `202 Accepted` out of the cache.
- The custom cache honors `Cache-Control` (including `stale-while-revalidate` and `stale-if-error`), `Expires` (an invalid one is already expired), `Age`, `Date` and `Vary`; private-cache semantics apply (`s-maxage` and `proxy-revalidate` are ignored). It revalidates with `If-None-Match` / `If-Modified-Since` and serves the cached body on `304 Not Modified` for the validators it injected (only when the stored `ETag` is the one validated; the 304's directives refresh the entry and `no-store` removes it). Validators you set yourself are kept and a `304` answering them is returned as `.api(statusCode: 304, data:)`. Expired and outdated files are cleaned up in the background; cached bodies are decoded off Harbor's actor.
- `Harbor.clearAllCache()` (`async`) clears the custom cache, `URLCache.shared`, the `URLCache` of the configured `.urlCache` type or custom session, and every `URLCache` a request selected through its own `cacheType`. A response whose request was in flight when `clearAllCache()` or `setAuthProvider(_:)` ran is returned but not cached.
- Cache entries are keyed by the request URL only (path parameters applied, query items sorted). **No credential is ever part of a cache key, not even as a hash:** neither the auth provider's header nor any header Harbor's redaction policy treats as sensitive (`Authorization`, `Proxy-Authorization`, `Cookie`, `X-API-Key`, the keys of `Harbor.updateLogSensitiveKeys(_:)`, ...). Responses for the same URL are therefore shared by every account: **call `Harbor.clearAllCache()` whenever the signed-in account changes** (logout, switching accounts). A token refresh keeps the entries and revalidates them with the new token. A response whose `Vary` names a sensitive header is stored like `Vary: *` (never served without a `304` from the server), so no credential reaches the cache files. A `needsAuth` request sent without a credential is neither cached nor served from cache (`.urlCache` included). `.urlCache` also keys entries by URL only.
- Offline, GET requests fall back to a fresh, `stale-if-error` or `URLCache` response; other requests fail with `.noConnection` only when the network path is unsatisfied. DEBUG and simulator builds assume connectivity by default; `Harbor.setAssumeNetworkAvailableInDebug(false)` restores the check.

**Security**
- `HMTLS(p12FileUrl:hosts:passwordProvider:)` with an `async throws` password provider; the identity is sent with its full certificate chain and only to the given hosts. Failures are reported through `HMTLSError`. `Harbor.clearMTLS()` removes it. The latest `setMTLS(_:)` / `clearMTLS()` call wins: a superseded import changes nothing and throws `CancellationError`.
- SSL pinning with per-host pins (`Harbor.setSSLPinningKeys(_:forHosts:)`) using `base64(SHA256(SPKI))` hashes (RSA of any size, EC P-256/P-384/P-521), and `Harbor.computePin(for:)` to generate them from a certificate. Malformed pins, empty pin lists and hosts that can never match (a scheme, a port, a path, non-ASCII characters) log a security warning.
- `Harbor.makeURLSessionDelegate()` and `HURLSessionDelegate`, so a session passed to `Harbor.setCustomURLSession(_:)` can enforce pinning, mTLS and the redirect policy. A warning is logged, even with logging disabled, when pins or mTLS are configured and the custom session bypasses them, or its delegate predates the last pin or mTLS change.
- `Harbor.setCustomURLSession(nil)` restores Harbor's own sessions, which are cached and reused (up to 4, one per cache/cookie configuration) and rebuilt when a session-affecting setting changes.

**Logging**
- `Harbor.setLoggingEnabled(_:)` (works in release builds), `Harbor.updateLogSensitiveKeys(_:)` and `Harbor.setLogSensitiveValues(_:)`. Sensitive values are redacted by default in headers, query values, path and body fields (also inside logged URLs, whose user info is always hidden), cURL commands, response headers and bodies, WebSocket payloads and `HRequestError.api` descriptions. Logging is on by default in DEBUG builds and off in release. `LogBird` 2.1.0 is integrated behind an internal `HLogger`.
- The cURL command of a debug log includes cookies (redacted by default) only when the session actually sends them.

**JSON-RPC**
- Full JSON-RPC 2.0 support: batches (`HarborJRPC.batch(_:)`, one `HJRPCBatchResponse` per request that is not a notification, in request order, matched by id; `async throws`, an empty batch returns `[]` without a network call, batched requests must share an endpoint and their headers, auth, retry policy and debug settings are merged; a malformed element, or one without the configured `jsonrpc` version, does not fail the others, and duplicate ids are rejected before sending), notifications (`isNotification`, `notify()`), typed parameters (`HJRPCParams`, `.named` / `.positioned`), explicit request ids (`requestID: HJRPCId?`), a per-request `timeoutInterval` and explicit-null results. Parameters JSON cannot represent (e.g. `Double.nan`) throw `.codable`.
- A single-request response must echo the request `id` (`null` is accepted for a request the server could not read); a successful response without an `id` member is `.invalidResponse`.
- `HarborJRPC.configure(url:jrpcVersion:)` for global setup, and `HJRPCRequestProtocol.endpoint: URL?` to send a request to another endpoint.
- `requestResult()` returns the non-throwing `HJRPCResponse`.
- `HJRPCError` gains public `code`, `message`, `data`, `httpStatusCode` (set when an error object arrives with a non-2xx status), `init(code:message:data:httpStatusCode:)`, `standardCode`, `isStandard` and `isServerError`. New public `HJRPCId`, `HJSONValue`, `HJRPCStandardCode` and `HJRPCBatchResponse` (with `id`). `HJRPCRequestError`, `HJRPCError` and `HJRPCBatchResponse` are `Equatable`. `HJSONValue.decimal(Decimal)` carries integers beyond `Int`: exact on iOS 18 / macOS 15 and later, possibly rounded through `Double` on earlier OS versions (also in `HJRPCParams`).
- `HJRPCRequestError` conforms to `LocalizedError` and has new cases `cannotConnectToHost`, `certificate`, `networkFailure`, `invalidResponse`, `idMismatch` and `unknown`. `.invalidRequest` is also returned by `request()` on a notification (nothing is sent).
- `import HarborJRPC` is enough: it re-exports `Harbor`. JSON-RPC debug logs name the app's request type and method.
- Notifications are strict: a non-empty 2xx body that is not a JSON-RPC response throws `.codable`, and an error object throws `.jrpcError`.

**WebSocket**
- New `HarborWebSocket` product: `HWebSocketRequestProtocol` (`url`, `pathParameters`, `queryParameters`, `headerParameters`, `subprotocols`, `needsAuth`, `retryPolicy` for the handshake, `timeoutInterval`, `pingInterval`, `maximumMessageSize`) and `connect()`, which runs the handshake through Harbor's pipeline (connectivity check, auth provider with the `401` refresh flow, default headers, retry policy, SSL pinning, mTLS, custom session, opt-in logging with redaction) and returns an `HWebSocket` actor. Subprotocols are treated as credentials: `sec-websocket-protocol` is a built-in sensitive key (logs print `<redacted>` unless `Harbor.setLogSensitiveValues(true)`) and is stripped from a redirect that leaves the original origin.
- `HWebSocket`: `messages` (`AsyncThrowingStream<HWebSocketMessage, Error>`, finishes on a close frame and throws `.connectionFailed`, `.pingTimeout` or `.messageTooBig` when the connection is lost), `send(_:)` for text and binary, `send(json:encoder:)`, `ping()`, `close(code:reason:)` (reserved codes are sent as `.normalClosure`, reasons cut to 123 bytes), `state` (`HWebSocketState`: `.open` / `.closed(code:reason:)`) and `negotiatedSubprotocol`. Cancelling the task iterating `messages` closes the connection; `send` and `ping()` on a closed (or closing) connection throw `.notConnected`.
- `HWebSocketMessage` (`.text`, `.data`, `decode(_:decoder:)`), `HWebSocketError` (its own error set: `.invalidURL`, `.authProviderNeeded`, `.authNeeded`, `.handshakeFailed(statusCode:)`, `.noConnection`, `.timeout`, `.cannotFindHost`, `.cannotConnectToHost`, `.certificate` while opening; `.notConnected`, `.pingTimeout`, `.messageTooBig`, `.connectionFailed(URLError)`, `.encodingFailed`, `.decodingFailed` once open; `.cancelled`, `.unknown`) and `HarborWebSocket.setDefaultPingInterval(_:)` for keep-alive pings with a pong timeout.
- The Example app gains a WebSocket section against a public echo server.

**HarborCore**
- The infrastructure shared by every product (authentication and token refresh, security, logging and redaction, the `URLSession` pool, retry policy and attempt loop, URL composition, the `Harbor.setX(_:)` configuration and shared errors) moves into a new `HarborCore` implementation module. It is not a product: `Harbor` and `HarborWebSocket` re-export it, so `import Harbor` or `import HarborWebSocket` is enough.
- `HarborWebSocket` depends only on `HarborCore`, so a WebSocket-only app links none of Harbor's cache, mocks, request protocols or multipart code and still configures auth, pinning, mTLS and logging through `Harbor.setX(_:)`.
- Fully qualified names such as `Harbor.HRequestError` become `HarborCore.HRequestError`; unqualified use is unchanged. `HAuthorizationHeader` is `Hashable`.

**Mocking**
- `HMock.headers`, `HMockSequence` with `Harbor.register(mockSequence:)` to script one response per attempt (`HMockSequence.Response(statusCode:jsonResponse:error:delay:headers:)`, in `HMock`'s order), `Harbor.mockCallCount(for:)` (every mocked attempt, retries included), `Harbor.isMockRegistered(for:)`, `Harbor.removeMock(for:)`, `Harbor.setMocksEnabled(_:)` and `Harbor.mocksEnabled`. Mocked attempts carry the auth provider's header, so the cache and the `401` flow behave as for a real response.

**Package and docs**
- AI agent documentation: `AGENTS.md` and one skill per product under `.agents/skills/` (`harbor`, `harbor-jrpc`, `harbor-websocket`), the shared `harbor-core` (configuration, auth, security, retry, logging, architecture) and the v3 to v4 migration skill.
- `network-tests.yml` workflow (manual and weekly) running the real-service tests with `HARBOR_RUN_NETWORK_TESTS=1`.

### Changed

**Requests and errors**
- `headerParameters`, `bodyParameters`, `retryPolicy` and the other request requirements are get-only; implement them as `let` constants or computed properties. `HDebugRequestProtocol.debugType` is get-only and defaults to `.requestAndResponse`. **[Breaking]**
- `retries: Int?` is replaced by `retryPolicy: HRetryPolicy?` on all request protocols. **[Breaking]**
- Error cases are renamed: `apiError` to `api`, `codableError` to `codable`, `noConnectionError` to `noConnection`, `malformedRequestError` to `malformedRequest(reason:)`, `timeoutError` to `timeout`. **[Breaking]**
- Error mapping: `URLError.cannotConnectToHost` maps to `.cannotConnectToHost` (was `.cannotFindHost`); pinning and mTLS rejections and certificate-specific `URLError`s map to `.certificate`; `URLError.secureConnectionFailed` maps to `.networkFailure` and is retried as transient. **[Breaking]**
- `HAuthProviderProtocol.getAuthorizationHeader()` returns `HAuthorizationHeader?`; `nil` sends the request without an authorization header. **[Breaking]**
- On a `401`, Harbor re-sends the request with the provider's current header without calling `authFailed()` when it already differs from the rejected one; otherwise `authFailed()` is called once per request (coalesced across concurrent requests) and the request is re-sent once if the header changed.
- `Harbor.setCustomURLSession(_:)` takes an optional `URLSession` and uses it as-is.
- Only `http` and `https` URLs are accepted (scheme compared case-insensitively); any other scheme, such as `file://`, or a URL without scheme fails with `.malformedRequest(reason:)`. **[Breaking]**
- Mocks are resolved per attempt (retries and sequences interact as expected), and a mock's `error` goes through the retry policy like the real failure. `Harbor.setMocksEnabled(_:)` replaces `setMocksOnlyInDebug(_:)`: mocks are on by default in DEBUG and off in release, and `setMocksEnabled(true)` enables them in release builds. `Harbor.remove(mock:)` is now `Harbor.removeMock(for:)`, taking the request type. **[Breaking]**
- Network monitoring uses `NWPathMonitor` and SHA256 uses `CryptoKit`.

**Security**
- `Harbor.setMTLS(_:)` is `async throws` and takes `HMTLS(p12FileUrl:hosts:passwordProvider:)`, which replaces `HmTLS` and `init(p12FileUrl:password:)`. The PKCS#12 identity is imported into memory only (on macOS 14 and earlier `SecPKCS12Import` has no in-memory option and persists it to the login keychain). **[Breaking]**
- `Harbor.setSSlPinningSHA256(String?)` is replaced by `Harbor.setSSLPinningKeys([String]?)`. Pins must be `base64(SHA256(SPKI))`; old raw-key pins never match. **[Breaking]**

**JSON-RPC**
- `HarborJRPC` is an enum; `setURL(_:)` and `setJRPCVersion(_:)` are replaced by `configure(url:jrpcVersion:)`. **[Breaking]**
- `HJRPCRequestProtocol.parameters` is the typed `HJRPCParams?` instead of `[String: Any]?`, and `headers` is renamed `headerParameters`. **[Breaking]**
- `HJRPCRequestProtocol.request()` is `async throws` and returns the model; use `requestResult()` for the previous `HJRPCResponse`. **[Breaking]**
- JSON-RPC error objects returned with a 4xx/5xx status surface as `.jrpcError` instead of `.api`. **[Breaking]**

**Package**
- The LogBird dependency is `from: "2.1.0"` (was exactly 1.0.0), and the package builds in Swift 6 language mode only. **[Breaking]** for projects still on LogBird 1.x.

### Fixed
- Path and query parameters are percent-encoded (`+` is sent as `%2B`, `/` in path parameters as `%2F`, `..` path segments are rejected), closing a traversal/injection hole.
- A body that cannot be serialized as JSON fails with `.malformedRequest(reason:)` instead of being sent empty.
- Credentials (the auth provider's header and every header named after a sensitive key: `Authorization`, `Cookie`, `Set-Cookie`, `Proxy-Authorization`, `X-API-Key`, `…-Token`, ...) are stripped when a redirect leaves the original origin.
- SSL pin comparison matches the `SubjectPublicKeyInfo` hash format used by OpenSSL instead of raw key bytes; malformed pins are warned about and ignored.
- mTLS attaches intermediate certificates from the PKCS#12 archive, and PKCS#12 parsing failures are reported through `HMTLSError` instead of silently disabling mTLS.
- Debug logs and cURL commands no longer leak credentials. cURL reads cookies and headers from Harbor's actual `URLSession` instead of `URLSession.shared`.
- Auth header injection and the 401 retry no longer mutate the caller's request object.

### Removed
- `bodyType` and `HRequestDataType`: send multipart through `multipartBody`. **[Breaking]**
- `HRequestError.invalidRequest`, which was never produced. **[Breaking]** for exhaustive `switch`es.
- The public `HDebugRequestProtocol` methods `printRequest(urlRequest:)`, `printResponse(httpResponse:data:duration:)` and `printErrorResponse(error:)`: requests conforming to `HDebugRequestProtocol` are logged by Harbor itself. **[Breaking]**
- CocoaPods support: Harbor is distributed through Swift Package Manager only. **[Breaking]**

---

## [3.0.0] - 2024-12-25

### Added
- Implemented LogBird for structured logging (#35).

### Changed
- Moved canceled response case to an error case (#34). **[Breaking]**

---

## [2.0.0] - 2024-11-13

### Added
- Swift 6 `Sendable` compatibility and single `URLSession` enforcement between calls.
- Mock requests functionality for testing.
- Custom `URLSession` configuration support.

### Changed
- Updated repository badges.
- Updated `README.md` documenting the configuration of a custom `URLSession`.

---

## [1.0.1] - 2024-10-28

### Fixed
- Corrected how custom headers are set.
- Set `authFailed` method as `async` to handle it in a safe way.
- Retry request when it receives a 401 status code if new credentials are available.

---

## [1.0.0] - 2024-08-29

### Added
- Default Header Parameters implementation.
- Separated the Service Protocol into different protocols for each HTTP Method.
- Centralized configuration.
- Unit tests.
- mTLS certificate challenge handling.
- mTLS documentation and Table of Contents.
- SSL Pinning support.
- JSON-RPC support.
- Request retry functionality.

### Changed
- Updated error cases.
- Updated Auth Provider.
- Renamed service to request.
- Swift 6 Compatibility improvements.

### Fixed
- `hasNewAuthorizationHeader` issue.
- Debug protocol using JRPC protocol.
- Improved codable error handling.

---

## [0.1.2] - 2024-03-25

### Fixed
- Fixed `compositeUrl` generation.

---

## [0.1.1] - 2024-02-16

### Added
- First release.
