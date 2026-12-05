import XCTest
@testable import GoldPilot

/// Same cases as tools/logic_mirror.js (run on Windows with node).
final class AppConfigTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(AppConfig.normalize("100.64.0.1:8788")?.absoluteString, "http://100.64.0.1:8788/")
        XCTAssertEqual(AppConfig.normalize("  http://100.64.0.1:8788  ")?.absoluteString, "http://100.64.0.1:8788/")
        XCTAssertEqual(AppConfig.normalize("http://100.64.0.1:8788/?k=SECRET#x")?.absoluteString, "http://100.64.0.1:8788/")
        XCTAssertEqual(AppConfig.normalize("HTTP://MY-SERVER.example.ts.net:8787")?.absoluteString,
                       "http://my-server.example.ts.net:8787/")
        XCTAssertEqual(AppConfig.normalize("https://example.ts.net/v3")?.absoluteString, "https://example.ts.net/v3/")
        XCTAssertNil(AppConfig.normalize(""))
        XCTAssertNil(AppConfig.normalize("ftp://x"))
        XCTAssertNil(AppConfig.normalize("http://"))
    }

    func testStartURL() {
        let b = URL(string: "http://100.64.0.1:8788/")!
        XCTAssertEqual(AppConfig.startURL(base: b, key: "abc", withKeyInQuery: false), b)
        XCTAssertEqual(AppConfig.startURL(base: b, key: "abc", withKeyInQuery: true).absoluteString,
                       "http://100.64.0.1:8788/?k=abc")
        XCTAssertEqual(AppConfig.startURL(base: b, key: "a+b&c", withKeyInQuery: true).query, "k=a%2Bb%26c")
        XCTAssertEqual(AppConfig.startURL(base: b, key: nil, withKeyInQuery: true), b)
    }

    func testCookie() {
        let b = URL(string: "http://100.64.0.1:8788/")!
        let p = AppConfig.cookieProperties(base: b, key: "abc", now: Date(timeIntervalSince1970: 0))!
        let c = HTTPCookie(properties: p)!
        XCTAssertEqual(c.name, "fxdash")
        XCTAssertEqual(c.value, "abc")
        XCTAssertEqual(c.domain, "100.64.0.1")
        XCTAssertEqual(c.path, "/")
        XCTAssertNil(AppConfig.cookieProperties(base: b, key: ""))
    }

    func testSameServer() {
        let b = URL(string: "http://100.64.0.1:8788/")!
        XCTAssertTrue(AppConfig.isSameServer(URL(string: "http://100.64.0.1:8788/api/state"), base: b))
        XCTAssertFalse(AppConfig.isSameServer(URL(string: "http://100.64.0.1:8787/"), base: b))
        XCTAssertFalse(AppConfig.isSameServer(URL(string: "https://t.me/goldpilot_signals"), base: b))
        XCTAssertTrue(AppConfig.isSameServer(URL(string: "about:blank"), base: b))
    }
}
