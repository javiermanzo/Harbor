//
//  HGetRequestProtocol+Cache.swift
//  Harbor
//
//  Created by Javier Manzo on 08/07/2025.
//

import Foundation
import HarborCore

// MARK: - Public Cache API

public extension HGetRequestProtocol {

    /// Returns the cached response of this request, decoded with `parseData(data:model:)`,
    /// without touching the network.
    ///
    /// - `.custom`: only an entry that is still fresh (or within its `stale-while-revalidate`
    ///   window) is returned.
    /// - `.urlCache`: the stored 2xx response is returned unless its headers mark it as
    ///   explicitly stale (`no-cache` / `no-store`, an elapsed `max-age` or
    ///   `Expires`, or an elapsed `Last-Modified` heuristic); a response without freshness
    ///   headers is served. The check is skipped when the cache policy prefers cached data
    ///   (`.returnCacheDataElseLoad`, `.returnCacheDataDontLoad`).
    /// - `.disabled`: always `nil`.
    ///
    /// Entries are keyed by URL only: no credential (the auth provider's header, or a sensitive
    /// header such as `Authorization`, `Cookie` or `X-API-Key`) is part of the key, so the entry
    /// returned may have been stored with another credential. Call `Harbor.clearAllCache()`
    /// when the signed-in account changes. A request that needs auth returns `nil` while the
    /// auth provider issues no credential.
    /// - Returns: The cached model, or `nil` when there is no usable entry or it cannot be decoded.
    func cache() async -> Model? {
        await cachedModel(authHeader: nil)
    }

    /// Returns the cached response of this request like `cache()`, also when it expired no more than
    /// `maxStale` seconds ago (the `max-stale` request directive, RFC 9111 section 5.2.1.2), without
    /// touching the network. Use it to show a copy at once while the request revalidates it, when the
    /// server's `stale-while-revalidate` window is shorter than the app wants to show copies for.
    ///
    /// - `.custom`: an entry fresh, within its `stale-while-revalidate` window, or expired for at most
    ///   `maxStale` seconds. An entry stored `no-cache` or `must-revalidate` is never returned stale,
    ///   whatever `maxStale` says, and neither is a `Vary: *` entry. Only entries the cache still holds
    ///   qualify: an expired entry without validators is deleted once its `stale-while-revalidate` and
    ///   `stale-if-error` windows have passed.
    /// - `.urlCache`: the stored 2xx response, unless it is `no-cache` / `no-store`, or its age is past
    ///   its lifetime by more than `maxStale` (`must-revalidate` responses get no extra time).
    /// - `.disabled`: always `nil`.
    ///
    /// The rest is `cache()`'s: no credential selects the entry, and a request that needs auth
    /// returns `nil` while the auth provider issues no credential.
    /// - Parameter maxStale: How long past its freshness lifetime the copy is still returned, in
    ///   seconds; `.infinity` for any age. Negative values count as `0`.
    /// - Returns: The cached model, or `nil` when there is no such entry or it cannot be decoded.
    func cache(maxStale: TimeInterval) async -> Model? {
        await cachedModel(authHeader: nil, maxStale: max(maxStale, 0))
    }

    /// Returns the `ETag` stored with the cached response of this request, if any, so you can
    /// send your own conditional request. Works with the `.custom` and `.urlCache` cache types. For requests that need auth, the
    /// credential is resolved from the configured auth provider.
    func cachedETag() async -> String? {
        switch await effectiveCacheType() {
        case .custom:
            guard let lookup = await cacheLookup(authHeader: nil) else { return nil }
            return await HCache.Manager.shared.getValidators(forKey: lookup.key, requestHeaders: lookup.requestHeaders).etag

        case .urlCache(let urlCache, _):
            guard let urlRequest = await urlRequest(),
                  let cached = urlCache.cachedResponse(for: urlRequest),
                  let httpResponse = cached.response as? HTTPURLResponse else { return nil }
            return httpResponse.value(forHTTPHeaderField: "ETag")

        case .disabled:
            return nil
        }
    }

    /// Removes the cached response of this request (the entry of its URL, whatever credential
    /// it was stored with). Works with the `.custom` and `.urlCache` cache types; use
    /// `Harbor.clearAllCache()` to remove everything.
    func clearCache() async {
        switch await effectiveCacheType() {
        case .urlCache(let urlCache, _):
            // Remove from URLCache
            guard let urlRequest = await urlRequest() else { return }
            urlCache.removeCachedResponse(for: urlRequest)

        case .custom:
            // Remove from custom cache
            guard let url = compositeURL() else { return }
            await HCache.Manager.shared.removeCachedData(for: HCache.Manager.cacheKey(for: url))

        case .disabled:
            break
        }
    }
}

// MARK: - Cache Lookup

extension HGetRequestProtocol {
    /// Implementation of `cache()` for a known authorization header.
    ///
    /// For `.custom`, only entries that are still fresh (or within their
    /// `stale-while-revalidate` window) are returned. For `.urlCache`, the stored 2xx response
    /// is returned unless its headers mark it as explicitly stale (see
    /// `HCache.Manager.isFresh(urlCacheResponse:now:)`): `Cache-Control: no-cache` /
    /// `no-store`, an elapsed explicit lifetime (`max-age`, `Expires`) or an
    /// elapsed `Last-Modified` heuristic. A response without freshness information is served
    /// as stored. The check is skipped when the cache policy explicitly prefers cached data
    /// (`.returnCacheDataElseLoad`, `.returnCacheDataDontLoad`).
    ///
    /// Entries are keyed by URL only, never by credential (see `cacheLookup`).
    /// - Parameters:
    ///   - authHeader: The authorization header sent with the request. When nil and the request
    ///     needs auth, the header is resolved from the configured auth provider: a request that
    ///     needs auth has no lookup without a credential.
    ///   - maxStale: How long past its freshness lifetime an entry is still returned
    ///     (`cache(maxStale:)`), or `nil` for `cache()`'s rules.
    /// - Returns: The cached model if found and valid, `nil` otherwise.
    func cachedModel(authHeader: HAuthorizationHeader?, maxStale: TimeInterval? = nil) async -> Model? {
        let effectiveCacheType = await effectiveCacheType()

        switch effectiveCacheType {
        case .custom(let config):
            guard let lookup = await cacheLookup(authHeader: authHeader) else { return nil }
            return await HCache.Manager.shared.getCachedData(forKey: lookup.key, config: config, requestHeaders: lookup.requestHeaders, maxStale: maxStale, decode: cacheDecoder())

        case .urlCache(let urlCache, let requestPolicy):
            // Like `.custom`: a request that needs auth has no lookup without a credential.
            if needsAuth, await resolveAuthHeader(authHeader) == nil { return nil }
            guard let urlRequest = await urlRequest(),
                  let cached = urlCache.cachedResponse(for: urlRequest),
                  let httpResponse = cached.response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResponse.statusCode) else { return nil }

            let prefersCachedData = requestPolicy == .returnCacheDataElseLoad || requestPolicy == .returnCacheDataDontLoad
            if !prefersCachedData {
                guard await HCache.Manager.isFresh(urlCacheResponse: httpResponse, maxStale: maxStale) else { return nil }
            }
            return decodeURLCacheBody(cached.data, in: urlCache, for: urlRequest)

        case .disabled:
            return nil
        }
    }

    /// Saves response data to cache for this request.
    /// Only works with custom cache type. For URLCache, the system handles caching automatically.
    /// - Parameters:
    ///   - data: The response data to cache.
    ///   - response: The HTTP response containing cache headers (optional).
    ///   - authHeader: The authorization header the request was sent with. It is never part
    ///     of the key nor resolved again from the provider: a request that needs auth but was
    ///     sent without a header is not cached.
    ///   - sentHeaders: The headers the request was sent with, which select the `Vary`
    ///     variant (see `cacheLookup`), or `nil` to derive them from the current configuration.
    ///   - isCurrent: Evaluated on the actor right before the entry is written: `false` (a
    ///     `clearAllCache()` or `setAuthProvider(_:)` ran since the request started) skips it.
    func saveCache(_ data: Data, response: HTTPURLResponse?, authHeader: HAuthorizationHeader?, sentHeaders: [String: String]? = nil, isCurrent: @escaping @HRequestManagerActor @Sendable () -> Bool = { true }) async {
        if case .custom(let config) = await effectiveCacheType(),
           let lookup = await cacheLookup(authHeader: authHeader, resolvingAuthHeader: false, sentHeaders: sentHeaders) {
            await HCache.Manager.shared.storeData(data, forKey: lookup.key, config: config, response: response, requestHeaders: lookup.requestHeaders, isCurrent: isCurrent)
        }
    }

    /// Returns the cached body to satisfy a `304 Not Modified` response and refreshes the
    /// stored entry (timestamp, expiration and validators) from the revalidation headers.
    /// When `parseData(data:model:)` cannot decode the cached body, `nil` is returned (the
    /// entry is kept, as another request type may share the URL), so the caller can fetch the
    /// full representation.
    /// A `304` only validates an entry stored with the `ETag` it carries, or else the one the
    /// request sent in `If-None-Match` (weak comparison): an entry replaced meanwhile by
    /// another representation is neither served nor refreshed.
    /// - Parameters:
    ///   - response: The 304 response whose headers refresh the stored entry (new validators,
    ///     `Cache-Control`, `Expires`). Headers it omits keep the stored values.
    ///   - authHeader: The authorization header the request was sent with (never resolved again).
    ///   - sentHeaders: The headers the request was sent with (see `saveCache`).
    /// - Returns: The cached model, or `nil` when no revalidatable entry exists or it cannot be decoded.
    func revalidatedCache(response: HTTPURLResponse?, authHeader: HAuthorizationHeader?, sentHeaders: [String: String]? = nil) async -> Model? {
        switch await effectiveCacheType() {
        case .custom(let config):
            let validatedETag = response?.value(forHTTPHeaderField: "ETag")
                ?? sentHeaders?.first { $0.key.caseInsensitiveCompare("If-None-Match") == .orderedSame }?.value
            guard let lookup = await cacheLookup(authHeader: authHeader, resolvingAuthHeader: false, sentHeaders: sentHeaders),
                  let model = await HCache.Manager.shared.getRevalidatableCachedData(forKey: lookup.key,
                                                                                    requestHeaders: lookup.requestHeaders,
                                                                                    validatedETag: validatedETag,
                                                                                    decode: cacheDecoder()) else { return nil }
            await HCache.Manager.shared.refreshEntry(forKey: lookup.key, response: response, config: config,
                                                     requestHeaders: lookup.requestHeaders, validatedETag: validatedETag)
            return model

        case .urlCache(let urlCache, _):
            guard let urlRequest = await urlRequest(),
                  let cached = urlCache.cachedResponse(for: urlRequest),
                  let httpResponse = cached.response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResponse.statusCode) else { return nil }
            return decodeURLCacheBody(cached.data, in: urlCache, for: urlRequest)

        case .disabled:
            return nil
        }
    }

    /// Returns an expired cached body while its `stale-if-error` window still allows serving it.
    /// Only works with custom cache type.
    /// - Parameters:
    ///   - authHeader: The authorization header the request was sent with (never resolved again).
    ///   - sentHeaders: The headers the request was sent with (see `saveCache`).
    func staleCacheOnError(authHeader: HAuthorizationHeader?, sentHeaders: [String: String]? = nil) async -> Model? {
        guard case .custom = await effectiveCacheType(),
              let lookup = await cacheLookup(authHeader: authHeader, resolvingAuthHeader: false, sentHeaders: sentHeaders) else { return nil }
        return await HCache.Manager.shared.getStaleOnErrorData(forKey: lookup.key, requestHeaders: lookup.requestHeaders, decode: cacheDecoder())
    }

    /// Resolves the custom-cache key and the headers that will effectively be sent with this
    /// request: the global default headers merged with the request-specific ones and the
    /// authorization header. The headers evaluate `Vary` consistently with what is actually
    /// sent on the wire.
    ///
    /// The key is the composite URL only (`HCache.Manager.cacheKey(for:)`): no header is part
    /// of it, so neither the provider's header nor any sensitive header (`Authorization`,
    /// `Proxy-Authorization`, `Cookie`, `X-API-Key`, ...) separates entries, and the app
    /// clears the cache when the signed-in account changes. The headers only select the `Vary`
    /// variant, and a `Vary` that names a sensitive header is handled like `Vary: *` (see
    /// `HCache.Manager.varyKey(for:requestHeaders:)`), so no credential is stored either.
    ///
    /// When `authHeader` is nil and the request needs auth, the header is resolved from the
    /// configured auth provider (once). Pass `resolvingAuthHeader: false` to skip the provider
    /// entirely. A request that needs auth has no lookup at all without a credential: the
    /// response of a request sent without one is never stored nor served. The credential is
    /// never logged nor stored.
    ///
    /// The network flow passes the headers the request was actually sent with, so a default
    /// header changed while it was in flight cannot file the response under another `Vary`
    /// variant; reads without a request (`cache()`) derive them from the current
    /// configuration the same way the request builder does.
    /// - Parameters:
    ///   - authHeader: The authorization header sent with the request, or `nil` to resolve it.
    ///   - resolvingAuthHeader: Whether a `nil` header is resolved from the auth provider.
    ///   - sentHeaders: The headers of the `URLRequest` that was sent, or `nil`.
    /// - Returns: The cache key and request headers, or nil if the URL cannot be built or the
    ///   request needs auth and has no credential.
    func cacheLookup(authHeader: HAuthorizationHeader?, resolvingAuthHeader: Bool = true, sentHeaders: [String: String]? = nil) async -> (key: String, requestHeaders: [String: String]?)? {
        guard let url = compositeURL() else { return nil }

        let resolvedAuthHeader = await resolveAuthHeader(authHeader, enabled: resolvingAuthHeader)
        if needsAuth, resolvedAuthHeader == nil { return nil }
        if needsAuth, let resolvedAuthHeader {
            // The provider's header key is sensitive under any name (e.g. `X-Session`), so a
            // `Vary` naming it never stores a digest of the credential, also for mocked
            // attempts and lookups made before any request was built.
            HRedactionPolicy.registerAuthHeaderKey(resolvedAuthHeader.key)
        }

        let headers: [String: String]
        if let sentHeaders {
            headers = sentHeaders
        } else {
            // Header names are case-insensitive on the wire: the request's own headers replace
            // the default ones of the same name, whatever their case, and the auth header is
            // applied last, as in the request builder.
            let defaultHeaders = await HRequestManagerActor.run { HConfig.shared.defaultHeaderParameters } ?? [:]
            var effectiveHeaders: [String: String] = [:]
            for (name, value) in defaultHeaders { effectiveHeaders[name.lowercased()] = value }
            for (name, value) in headerParameters ?? [:] { effectiveHeaders[name.lowercased()] = value }
            if needsAuth, let resolvedAuthHeader {
                effectiveHeaders[resolvedAuthHeader.key.lowercased()] = resolvedAuthHeader.value
            }
            headers = effectiveHeaders
        }

        return (HCache.Manager.cacheKey(for: url), headers.isEmpty ? nil : headers)
    }
}

// MARK: - Offline Fallback

extension HGetRequestProtocol {
    /// Returns a cached body that can stand in for the network while offline:
    /// - `.custom`: a still-fresh entry or, failing that, an expired one whose
    ///   `stale-if-error` window still allows serving it. The stale lookup runs first because
    ///   the fresh lookup evicts expired entries without validators, which would delete a
    ///   stale-servable entry before it could be returned; the two lookups never overlap.
    /// - `.urlCache`: the stored 2xx response, unless the request's cache policy ignores
    ///   local data (`.reloadIgnoringLocalCacheData`, `.reloadIgnoringLocalAndRemoteCacheData`).
    /// - `.disabled`: nothing.
    /// - Parameters:
    ///   - authHeader: The authorization header sent with the request (see `cachedModel(authHeader:)`).
    ///   - resolvingAuthHeader: Whether a missing header is resolved from the auth provider.
    ///   - sentHeaders: The headers the request was sent with (see `saveCache`), or `nil`.
    func offlineCache(authHeader: HAuthorizationHeader?, resolvingAuthHeader: Bool, sentHeaders: [String: String]? = nil) async -> Model? {
        switch await effectiveCacheType() {
        case .custom(let config):
            guard let lookup = await cacheLookup(authHeader: authHeader, resolvingAuthHeader: resolvingAuthHeader, sentHeaders: sentHeaders) else { return nil }
            if let stale = await HCache.Manager.shared.getStaleOnErrorData(forKey: lookup.key, requestHeaders: lookup.requestHeaders, decode: cacheDecoder()) {
                return stale
            }
            return await HCache.Manager.shared.getCachedData(forKey: lookup.key, config: config, requestHeaders: lookup.requestHeaders, decode: cacheDecoder())

        case .urlCache(let urlCache, let requestPolicy):
            guard requestPolicy != .reloadIgnoringLocalCacheData,
                  requestPolicy != .reloadIgnoringLocalAndRemoteCacheData else { return nil }
            // Like `.custom`: a request that needs auth is only served while a credential is available.
            if needsAuth, await resolveAuthHeader(authHeader, enabled: resolvingAuthHeader) == nil { return nil }
            guard let urlRequest = await urlRequest(),
                  let cached = urlCache.cachedResponse(for: urlRequest),
                  let httpResponse = cached.response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResponse.statusCode) else { return nil }
            return decodeURLCacheBody(cached.data, in: urlCache, for: urlRequest)

        case .disabled:
            return nil
        }
    }

    /// The cache key of this request: its composite URL. Used by `HRequestManager` to remember
    /// the credential an authenticated request succeeded with.
    /// - Returns: The key, or nil if the URL cannot be built.
    func cacheNamespaceKey() -> String? {
        compositeURL().map { HCache.Manager.cacheKey(for: $0) }
    }
}

// MARK: - Private Helpers

private extension HGetRequestProtocol {

    /// Resolves the effective cache type for this request.
    /// Uses the request-specific cache type if set, otherwise falls back to the global default.
    /// - Returns: The effective `HCache.CacheType` to use for this request.
    func effectiveCacheType() async -> HCache.CacheType {
        if let requestCacheType = self.cacheType {
            return requestCacheType
        } else {
            return await HRESTConfig.shared.cacheType
        }
    }

    /// Builds a URLRequest for this request.
    /// - Returns: The configured URLRequest, or nil if the request cannot be built.
    func urlRequest() async -> URLRequest? {
        try? await HURLBuilder.buildUrlRequest(request: self)
    }

    /// Decodes cached bodies exactly like the network flow: through `parseData(data:model:)`.
    func cacheDecoder() -> @Sendable (Data) throws -> Model {
        return { data in try self.parseData(data: data, model: Model.self) }
    }

    /// Decodes a `URLCache` body with `parseData(data:model:)`, removing the stored response
    /// when it cannot be decoded anymore.
    func decodeURLCacheBody(_ data: Data, in urlCache: URLCache, for urlRequest: URLRequest) -> Model? {
        do {
            return try parseData(data: data, model: Model.self)
        } catch {
            urlCache.removeCachedResponse(for: urlRequest)
            return nil
        }
    }

    /// Returns the given authorization header, or resolves it from the configured auth
    /// provider when the request needs auth and resolution is enabled.
    /// - Parameters:
    ///   - authHeader: The already known authorization header, returned as-is when non-nil.
    ///   - enabled: Whether the auth provider may be consulted for a `nil` header.
    /// - Returns: The header to key the cache lookup with, or `nil` for none.
    func resolveAuthHeader(_ authHeader: HAuthorizationHeader?, enabled: Bool = true) async -> HAuthorizationHeader? {
        if let authHeader { return authHeader }
        guard enabled, needsAuth else { return nil }
        return await HRequestManagerActor.run { HConfig.shared.authProvider }?.getAuthorizationHeader()
    }

    /// The complete request URL (path and query parameters applied), the base of the cache key.
    /// - Returns: The URL, or nil if it cannot be built.
    func compositeURL() -> URL? {
        try? HURLBuilder.compositeURL(url: url, pathParameters: pathParameters, queryParameters: queryParameters)
    }
}
