# Harbor - Context for Agents

Instructions for AI agents working on this repository. To write code that uses Harbor, read the skill of the product it uses: `.agents/skills/harbor/SKILL.md` (REST), `.agents/skills/harbor-jrpc/SKILL.md` (JSON-RPC), `.agents/skills/harbor-websocket/SKILL.md` (WebSocket) or `.agents/skills/harbor-image/SKILL.md` (images), and `.agents/skills/harbor-core/SKILL.md` for what they share (auth, security, retry, logging). To migrate code from Harbor 3, read `.agents/skills/harbor-migration-v3-to-v4/SKILL.md`.

## Integrating Harbor into an app

1. Check the app target, deployment versions and resolved Harbor version. Use the skills from that checkout. For v3 upgrades start with the migration guide.
2. Match the feature to a product in [Choose a product](README.md#choose-a-product). Link only the required products. `HarborJRPC` re-exports `Harbor`. `HarborCore` is internal to the package.
3. Follow the app’s existing configuration and auth provider. Check the product skill for error and cancellation semantics. See [working demos](Example/HarborExample/Views/Features) for UI integration.
4. Build the consuming target and exercise success and failure offline with the product’s testing examples. Report the resolved version, linked products and checks run.

The remaining sections cover development of Harbor itself.

## Overview
Harbor is a lightweight networking library for Swift, built for Swift 6 strict concurrency (Swift 6 language mode, iOS 15+ / macOS 14+). It relies on `async/await` and a global actor (`@HRequestManagerActor`) to provide a thread-safe environment for REST requests, JSON-RPC 2.0 requests, WebSocket connections and remote images. Products: `Harbor` (REST), `HarborJRPC` (depends on and re-exports `Harbor`, since a JSON-RPC call is a REST POST), `HarborWebSocket` and `HarborImage` (loading, caching, processing and showing images, with a SwiftUI view). They share `HarborCore`, an implementation module that is not a product; the only external dependency is [LogBird](https://github.com/javiermanzo/LogBird).

## Design rules
Keep these invariants when changing the library. Their details live in the deep dives listed at the end.

1. **Protocols, not classes.** Requests are `Sendable` structs conforming to one protocol per HTTP method. Every requirement is get-only, so a computed `bodyParameters` keeps a request `Sendable` without `@unchecked`. New requirements need a default implementation in the protocol extension.
2. **Results, not throws.** REST `request()` never throws: GET returns `HResponseWithResult<Model>`, the other methods return `HResponse`. Image loads (`HarborImage.image(for:)`, `data(for:)`) return `HImageResponse` / `HImageDataResponse` too. JSON-RPC `request()` (`async throws`; `requestResult()` doesn't throw), WebSocket (`connect()`, `send`, `ping()` and the `messages` stream throw `HWebSocketError`) and the image utilities that are not loads (`HarborImage.process`, `encode`, `HImageProcessor.process`) are the exceptions: a connection has several failing operations and wrapping each in a `Result` would be noise.
3. **Actor isolation.** Global state lives in `HConfig.shared` (shared by every product), `HRESTConfig.shared` (REST only), `HJRPCRequestManager.config` (JSON-RPC), `HWebSocketConfig.shared` (WebSocket), `HImageConfig.shared` (images) and the `Harbor`, `HarborJRPC`, `HarborWebSocket` and `HarborImage` enums, all isolated to `@HRequestManagerActor`. State read before an `await` is re-checked after it when a concurrent change matters (the cache, auth and mTLS generations). Public configuration is exposed as `static func setX(...)`, not as settable properties (Swift forbids mutating actor-isolated static properties from outside the actor). Response decoding runs off the actor.
4. **No callbacks.** No escaping closures for requests. Cancellation is `Task` cancellation (`.cancelled`); cancelling the task iterating `HWebSocket.messages` closes the connection. **Exception: HarborImage**, where callbacks are optional and always run on the main actor: `onEvent` on `image(for:)` / `data(for:)` (which stay `async`: there is no completion-handler variant, code without an async context opens a `Task`) and the `HImageView` modifiers (`.onSuccess`, `.onFailure`, `.onProgress`). They only report events of the `async` API, which stays the single implementation; `events(for:)` offers the same events as an `AsyncStream`. Don't extend the exception to other products.
5. **Safe by default.** Logged values are redacted, credentials are stripped on cross-origin redirects, no credential (nor a digest of one) ever reaches a cache key or the cache files, mocks are off in release builds, image downloads and decoded pixels are bounded (`setMaxDownloadSizeInMBs`, `setMaxImagePixels`) and SVGs never resolve external references or external entities, and reject entity expansion bombs. Don't weaken these defaults. Cache entries (REST and images) are keyed by URL only, so apps clear the cache (`Harbor.clearAllCache()`, `HarborImage.clearCache()`) when the signed-in account changes.
6. **Public API is documented.** Every public symbol has a DocC `///` comment.

## Code Organization
Every Swift file in `Sources/` follows the same layout:
```swift
{VISIBILITY} {ENTITY}                      // the type: declaration, stored properties, initializers

// MARK: - {Feature}
{VISIBILITY} extension {ENTITY}            // one extension per feature (no conformance)

// MARK: - {Protocol}
extension {ENTITY}: {PROTOCOL}             // one extension per protocol conformance
```
- `{VISIBILITY}` is `public`, `package`, `internal`, `private`, etc., and `{ENTITY}` is `enum`, `struct`, `class`, `actor` or `protocol`. Swift does not allow an access modifier on an extension that declares a conformance: there the conformance takes the lower visibility of the type and the protocol.
- **Modules and where code goes.** `HarborCore` holds what more than one product needs (auth provider and refresh, security, logging and redaction, the `URLSession` pool, retry policy and attempt loop, URL composition, the shared `Harbor.setX(_:)` configuration, shared errors and entities). `Harbor` holds what only REST needs (request protocols and execution, cache, mocks, multipart, `HRESTConfig`, REST-only `Harbor` setters such as `setDefaultCacheType`). `HarborJRPC` depends on `Harbor`; `HarborWebSocket` and `HarborImage` depend only on `HarborCore`, and a new product that does not need REST should do the same. `HarborCore` must never reference a REST type: if shared code needs something REST-specific, pass it in through a neutral type (see `HSessionProfile`) or let the REST side follow a neutral signal (see `HRequestManager.authGeneration`).
- **Visibility.** `HarborCore` internals are `package`, never `public`. What was already public stays public there (`HRetryPolicy`, `HRequestError`, `HAuthProviderProtocol`, `HDebugRequestProtocol`, `HMTLS`, `HURLSessionDelegate`, the shared `Harbor` setters, ...) and is re-exported with `@_exported import HarborCore` by `Harbor`, `HarborWebSocket` and `HarborImage` (and `HarborJRPC` re-exports `Harbor`), so importing the product is enough for users. Imports are per file: every source file that uses Core declares `import HarborCore`. Widen a declaration to `package` only when another module needs it; never to `public` unless it is user-facing API.
- Code outside the actor reads the shared configuration with `await HRequestManagerActor.run { HConfig.shared.x }`: `HConfig` is isolated to the actor and cannot be read directly across modules.
- Conformances live in their own extension (`Error`, `LocalizedError`, `Equatable`, `Hashable`, `Codable`/`HModel`, `CustomStringConvertible`, `URLSessionTaskDelegate`, ...) together with the members that implement them.
- They stay on the declaration: `Sendable`, a raw type (`: String`, `: Int`), a superclass (`: NSObject`) and protocol inheritance (`protocol HGetRequestProtocol: HRequestWithResultProtocol`), because Swift requires them there or they describe the type itself.
- Every extension is preceded by a `// MARK: - {Feature or Protocol}` line followed by a blank line.
- One top-level type or protocol per file, named after it (`HGetRequestProtocol.swift`). Large types are split into `Type+Feature.swift` files (see `HRequestManager+Execution.swift`, `+Auth`, `+Retry`, `+Mock`, `+URLSessionPool`, `+AttemptLoop`, and `+RESTState`, `+RESTSession` for the REST-only parts of a type that lives in `HarborCore`). Small private helper types and wrappers that only make sense next to their type may share its file.
- Shared mutable state stays in the type's main file (stored properties cannot move across files without widening their visibility); code that is not a stored property goes to the extension of its feature. State that only one product needs goes in that product's extension of the type (static stored properties are allowed in extensions, e.g. `HRequestManager+RESTState.swift`), not in the shared declaration.
- Mutable state shared across threads uses `HLockedState` (`Utils/HLockedState.swift`), not a hand-rolled `NSLock`. Build-configuration checks use `HBuild.isDebug` (`Utils/HBuild.swift`) when a value is enough; keep `#if DEBUG` when the code itself must not be compiled in release (e.g. log statements that include error details).
- Source folders: `Sources/HarborCore/{Auth,Config,Debug,Request,Utils}`, `Sources/Harbor/{Cache,Config,Debug,Mock,Request,Utils}`, `Sources/HarborJRPC/{Config,Request}`, `Sources/HarborWebSocket/{Config,Connection,Debug,Request}` and `Sources/HarborImage/{Cache,Config,Debug,Decoding,Encoding,Loader,Mock,Prefetch,Processing,Request,SVG,Views}`; `HarborCore/Harbor.swift` (shared setters), `Harbor/Harbor+REST.swift`, `HarborJRPC.swift`, `HarborWebSocket.swift` and `HarborImage.swift` (`HarborImage+Loading.swift` for the direct calls) hold the public configuration APIs. `.agents/skills/harbor-core/architecture.md` maps the request flow onto these files.

## Testing
- Tests live in `Tests/HarborTests`, `Tests/HarborJRPCTests`, `Tests/HarborWebSocketTests` and `Tests/HarborImageTests`; tests of `HarborCore` internals use `@testable import HarborCore` (REST internals: `@testable import Harbor`), and `HarborWebSocketTests` and `HarborImageTests` never import `Harbor`; shared fixtures are in `Tests/HarborTests/Helpers`, `Tests/HarborTests/Mocks` and `Tests/HarborWebSocketTests/Helpers` (a loopback WebSocket server on `NWProtocolWebSocket` and a raw HTTP responder for rejected handshakes), and `Tests/HarborImageTests/Helpers` (`ImageStubProtocol`, images generated in code instead of binary fixtures, pixel sampling, `EventRecorder`, `ImageTestDefaults`).
- WebSocket and image tests must be `async` methods: `XCTestCase` subclasses isolated to `@HRequestManagerActor` crash on synchronous test methods. Image tests pass a callback with its label (`onEvent:`): with `@testable import`, an unlabeled trailing closure can resolve to an internal overload.
- Harbor's mocks (`HMock`, `HMockSequence`) short-circuit inside the request pipeline and don't use `URLProtocol`. To exercise the real transport, tests install `URLProtocol` stubs through `Harbor.setProtocolClasses(_:)`, a `package` hook of HarborCore that any test target of the package can call (no `@testable` needed; apps can't); see `.agents/skills/harbor/testing.md`.
- Real-service tests run only with `HARBOR_RUN_NETWORK_TESTS=1`; no other test may reach the network.
- Add or update tests for every behavior change. XCTest runs every suite in one process in no guaranteed order: a suite that changes global configuration restores it in `tearDown`, and one that relies on the defaults restores them in `setUp`, with `HarborTestDefaults.restore()` (`Tests/HarborTests/Helpers`).
- `Tests/HarborTests/certificate.p12` (also bundled by the Example App) is a self-signed identity valid until October 2036; re-issue it from the same key so the SPKI pin hardcoded in the tests keeps matching.

## Example App
`Example/HarborExample` showcases every feature (GET, POST incl. `rawBody` and multipart, caching, streaming, JSON-RPC, WebSocket, images, auth with token refresh, retry, mTLS, SSL pinning, mocking). It is built in Swift 6 language mode (`SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`). When modifying it:
- `Example/HarborExample/Views/Home/HomeView.swift` lists the four products. Register REST and image demos in `RESTExamples` or `ImageExamples`. JSON-RPC and WebSocket actions live in their respective sections under `Features/Realtime`. Keep related socket actions together to share the connection. Each `ExampleScreen` owns an `ExampleRunner` supplied through the environment. Wrap image demos in `ImagesView` for mock setup and cache controls.
- Keep UI state in `@State` (or `@StateObject` for classes) to prevent lifecycle reference leaks across SwiftUI render passes.
- Isolate networking calls with `Task { await ... }`. If passing closures to a `Task` inside a SwiftUI View, mark the closure `@Sendable` to detach it from the view's implicit `@MainActor`, and read `@State` values on the main actor before handing them to the closure.
- Read global configuration (like `Harbor.mocksEnabled`) with `await` so it doesn't trigger Main Actor warnings.
- A custom `URLSession` (e.g. with stub `URLProtocol`s in `protocolClasses`) must be created with `delegate: await Harbor.makeURLSessionDelegate()` so pinning, mTLS and the redirect policy stay active.

## CI & Workflow
- Commits follow Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`). Record user-facing changes in the `[Unreleased]` section of `CHANGELOG.md`.
- Everything must build under Swift 6 strict concurrency without warnings: CI builds the package and fails on any compiler `warning:` emitted for files under this repository's `Sources/` (warnings from dependencies are ignored).
- Test every change before pushing it, even refactors that only move code: `swift build` (no warnings under `Sources/`), `swift test` and `xcodebuild test` in the Example App (`CONTRIBUTING.md` has the command).
- Workflows in `.github/workflows/`: `ci.yml` (unit tests with coverage and the Example App tests), `lint.yml` (SwiftLint `--strict`) and `network-tests.yml` (manual/weekly real-service tests).
- When behavior or public API changes, update the docs in the same change: `README.md`, `.agents/skills/` and, for breaking changes, the migration skill.

## Internal deep-dive documentation
Implementation details live in the skills under `.agents/skills/`, one per product plus the shared one:
- `harbor-core/`: `architecture.md` (modules, request and handshake flows, actor model, session management), `auth.md` (provider and `401` flow), `security.md` (pinning, mTLS, redirects, custom sessions), `retry.md` (`HRetryPolicy`), `logging.md` (debug output and redaction).
- `harbor/`: `protocols.md` (every request protocol, default, response and error type), `cache.md` (storage, HTTP freshness semantics, ETags, offline behavior), `testing.md` (mocks and the test suite's `URLProtocol` stubs), `examples/`.
- `harbor-jrpc/examples.md`: the JSON-RPC product (requests, notifications, batch merging and ordering, errors).
- `harbor-websocket/examples.md`: the WebSocket product (`HWebSocketRequestProtocol`, `HWebSocket`, lifecycle, pings, reconnection pattern).
- `harbor-image/`: `reference.md` (every public symbol by role), `examples.md` (requests, direct calls and callbacks, `HImageView`, prefetching, mocks), `processing.md` (processors, custom ones, encoding), `cache.md` (memory and disk layers, keys, policies, offline), `svg.md` (the supported SVG subset and what is rejected).

A skill's `SKILL.md` stays short (rules, a minimal example, gotchas, where to look); details go in its other files. Shared topics live once in `harbor-core/` and are linked from the product skills.
