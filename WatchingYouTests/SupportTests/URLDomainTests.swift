import XCTest
@testable import WatchingYou

final class URLDomainTests: XCTestCase {
    func test_stripsWWW() {
        XCTAssertEqual(URLDomain.normalized(from: "https://www.youtube.com/watch?v=abc"), "youtube.com")
    }

    func test_keepsSubdomain() {
        XCTAssertEqual(URLDomain.normalized(from: "https://docs.google.com/document/d/1"), "docs.google.com")
    }

    func test_lowercasesHost() {
        XCTAssertEqual(URLDomain.normalized(from: "https://GitHub.COM/foo"), "github.com")
    }

    func test_rejectsChromeScheme() {
        XCTAssertNil(URLDomain.normalized(from: "chrome://settings"))
    }

    func test_rejectsAboutBlank() {
        XCTAssertNil(URLDomain.normalized(from: "about:blank"))
    }

    func test_rejectsFileURL() {
        XCTAssertNil(URLDomain.normalized(from: "file:///Users/test/index.html"))
    }

    func test_rejectsEmpty() {
        XCTAssertNil(URLDomain.normalized(from: ""))
    }

    func test_rejectsMalformed() {
        XCTAssertNil(URLDomain.normalized(from: "not a url"))
    }

    func test_handlesLocalhost() {
        XCTAssertEqual(URLDomain.normalized(from: "http://localhost:3000/"), "localhost")
    }

    func test_handlesIPAddress() {
        XCTAssertEqual(URLDomain.normalized(from: "http://192.168.1.1/foo"), "192.168.1.1")
    }

    func test_dropsTrailingPathAndQuery() {
        XCTAssertEqual(URLDomain.normalized(from: "https://www.example.com/a/b?c=d#e"),
                       "example.com")
    }
}
