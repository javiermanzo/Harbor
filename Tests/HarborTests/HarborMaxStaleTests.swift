//
//  HarborMaxStaleTests.swift
//  Harbor
//
//  Created by Javier Manzo on 07/12/2026.
//

import XCTest
@testable import Harbor
@testable import HarborCore

/// `cache(maxStale:)` and `requestStream(source:maxStale:)`: a copy past its freshness lifetime and its
/// `stale-while-revalidate` window, read on request, never one that must be revalidated.
@HRequestManagerActor
final class HarborMaxStaleTests: XCTestCase {

    override func setUp() async throws {
        await Harbor.clearAllCache()
        Harbor.removeAllMocks()
        Harbor.setMocksEnabled(true)
        Harbor.setDefaultCacheType(.disabled)
    }

    override func tearDown() async throws {
        await HarborTestDefaults.restore()
    }

    /// Writes `value` as the entry of `TestRevalidationRequest`, stored `age` seconds ago with a 10-second lifetime
    /// (expired 90 seconds ago by default, past a 30-second `stale-while-revalidate` window) and an `ETag`.
    private func storeAged(_ value: String, age: TimeInterval = 100, staleWhileRevalidate: TimeInterval? = 30,
                           alwaysStale: Bool = false, mustRevalidate: Bool = false) async throws {
        await Harbor.clearAllCache()
        let request = TestRevalidationRequest()
        let key = HCache.Manager.cacheKey(for: try HURLBuilder.compositeURL(url: request.url))
        var metadata = HCache.EntryMetadata(timestamp: Date(timeIntervalSinceNow: -age), expirationTime: 10)
        metadata.etag = "\"v1\""
        metadata.staleWhileRevalidate = staleWhileRevalidate
        metadata.alwaysStale = alwaysStale
        metadata.mustRevalidate = mustRevalidate
        let body = try JSONEncoder().encode(TestCacheData(value: value, timestamp: Date()))
        let directory = HCache.Manager.shared.cacheDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try HCache.DiskCodec.encode(metadata, body: body).write(to: directory.appendingPathComponent(key.sha256Hex).appendingPathExtension("cache"))
    }

    func testMaxStaleServesAnEntryPastItsStaleWhileRevalidateWindow() async throws {
        try await storeAged("expired")
        let request = TestRevalidationRequest()

        let plain = await request.cache()
        XCTAssertNil(plain, "cache() keeps the server's window")
        let tooShort = await request.cache(maxStale: 30)
        XCTAssertNil(tooShort, "expired 90 s ago: past a 30 s max-stale (the 30 s window does not add up)")
        let enough = await request.cache(maxStale: 3_600)
        XCTAssertEqual(enough?.value, "expired")
        let anyAge = await request.cache(maxStale: .infinity)
        XCTAssertEqual(anyAge?.value, "expired")
        let negative = await request.cache(maxStale: -1)
        XCTAssertNil(negative, "a negative max-stale counts as 0")
    }

    func testMaxStaleNeverServesAnEntryThatMustBeRevalidated() async throws {
        let request = TestRevalidationRequest()

        try await storeAged("no-cache", age: 0, alwaysStale: true)
        let noCache = await request.cache(maxStale: .infinity)
        XCTAssertNil(noCache, "no-cache is never served without revalidation")

        try await storeAged("must-revalidate", mustRevalidate: true)
        let mustRevalidate = await request.cache(maxStale: .infinity)
        XCTAssertNil(mustRevalidate, "must-revalidate overrides max-stale (RFC 9111, section 5.2.2.2)")
    }

    func testMaxStaleKeepsAFreshEntryAsCacheDoes() async throws {
        try await storeAged("fresh", age: 1)
        let request = TestRevalidationRequest()
        let plain = await request.cache()
        let withMaxStale = await request.cache(maxStale: 60)
        XCTAssertEqual(plain?.value, "fresh")
        XCTAssertEqual(withMaxStale?.value, "fresh")
    }

    func testRequestStreamWithMaxStaleYieldsTheExpiredCopyThenTheRemote() async throws {
        try await storeAged("expired")
        let remote = try XCTUnwrap(String(data: JSONEncoder().encode(TestCacheData(value: "remote", timestamp: Date())), encoding: .utf8))
        Harbor.register(mock: HMock(request: TestRevalidationRequest.self, statusCode: 200, jsonResponse: remote))

        var withMaxStale: [(String, HOriginType)] = []
        for try await element in TestRevalidationRequest().requestStream(source: .cacheAndRemote, maxStale: .infinity) {
            withMaxStale.append((element.response.value, element.origin))
        }
        XCTAssertEqual(withMaxStale.map(\.0), ["expired", "remote"])
        XCTAssertEqual(withMaxStale.map(\.1), [.cache, .remote])

        try await storeAged("expired")
        var plain: [HOriginType] = []
        for try await element in TestRevalidationRequest().requestStream(source: .cacheAndRemote) { plain.append(element.origin) }
        XCTAssertEqual(plain, [.remote], "requestStream(source:) keeps cache()'s rules")
    }

    func testCacheOnlyStreamWithMaxStale() async throws {
        try await storeAged("expired")
        var elements: [String] = []
        for try await element in TestRevalidationRequest().requestStream(source: .cacheOnly, maxStale: 3_600) {
            elements.append(element.response.value)
        }
        XCTAssertEqual(elements, ["expired"])

        do {
            for try await _ in TestRevalidationRequest().requestStream(source: .cacheOnly, maxStale: 10) {}
            XCTFail("expected noCachedDataFound")
        } catch let error as HRequestError {
            guard case .noCachedDataFound = error else { return XCTFail("unexpected \(error)") }
        }
    }

    func testURLCacheFreshnessWithMaxStale() async {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let date = formatter.string(from: now.addingTimeInterval(-700))
        func response(_ cacheControl: String) -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://test.com")!, statusCode: 200, httpVersion: nil,
                            headerFields: ["Date": date, "Cache-Control": cacheControl])!
        }

        // 100 s past a 600 s lifetime
        XCTAssertFalse(HCache.Manager.isFresh(urlCacheResponse: response("max-age=600"), now: now))
        XCTAssertFalse(HCache.Manager.isFresh(urlCacheResponse: response("max-age=600"), now: now, maxStale: 50))
        XCTAssertTrue(HCache.Manager.isFresh(urlCacheResponse: response("max-age=600"), now: now, maxStale: 200))
        XCTAssertTrue(HCache.Manager.isFresh(urlCacheResponse: response("max-age=600"), now: now, maxStale: .infinity))
        XCTAssertFalse(HCache.Manager.isFresh(urlCacheResponse: response("max-age=600, must-revalidate"), now: now, maxStale: .infinity))
        XCTAssertFalse(HCache.Manager.isFresh(urlCacheResponse: response("no-cache"), now: now, maxStale: .infinity))
    }
}
