import XCTest
@testable import Sethu

/// Release-readiness audit coverage for updater integrity verification.
final class AuditCriticalPathTests: XCTestCase {
    private func temporaryFile(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-audit-\(UUID().uuidString)", isDirectory: false)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func testMacUpdaterChecksumVerificationMatchesDigestAndFailsClosed() throws {
        let file = try temporaryFile("abc")
        defer { try? FileManager.default.removeItem(at: file) }
        let shaABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

        XCTAssertEqual(try MacUpdateInstaller.sha256Hex(of: file), shaABC)
        XCTAssertTrue(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: "sha256:\(shaABC)"))
        XCTAssertTrue(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: "SHA256:\(shaABC.uppercased())"))
        XCTAssertFalse(try MacUpdateInstaller.checksumValid(
            fileURL: file,
            expectedDigest: "sha256:0000000000000000000000000000000000000000000000000000000000000000"
        ))
        XCTAssertFalse(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: "sha256:abcd"), "short digests must fail closed")
        XCTAssertFalse(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: "md5:\(shaABC)"), "unsupported digest prefixes must fail closed")
        XCTAssertFalse(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: "sha256:zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"))
        XCTAssertTrue(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: nil), "no digest keeps the codesign/bundle metadata fallback")
    }

    func testOTPAutoClearPolicyIsSixtySecondsAndNeverClearsNewerClipboardValue() {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let clearAt = OTPAutoClearPolicy.expirationDate(from: start)
        XCTAssertEqual(OTPAutoClearPolicy.lifetime, 60)
        XCTAssertEqual(clearAt.timeIntervalSince(start), 60, accuracy: 0.0001)
        XCTAssertFalse(OTPAutoClearPolicy.shouldClear(pasteboardText: "482910", expectedCode: "482910", clearAt: clearAt, now: start.addingTimeInterval(59.9)))
        XCTAssertTrue(OTPAutoClearPolicy.shouldClear(pasteboardText: "482910", expectedCode: "482910", clearAt: clearAt, now: start.addingTimeInterval(60)))
        XCTAssertFalse(OTPAutoClearPolicy.shouldClear(pasteboardText: "newer user copy", expectedCode: "482910", clearAt: clearAt, now: start.addingTimeInterval(60)), "auto-clear must never wipe a newer clipboard value")
        XCTAssertFalse(OTPAutoClearPolicy.shouldClear(pasteboardText: "", expectedCode: "482910", clearAt: clearAt, now: start.addingTimeInterval(60)))
        XCTAssertFalse(OTPAutoClearPolicy.shouldClear(pasteboardText: "482910", expectedCode: "", clearAt: clearAt, now: start.addingTimeInterval(60)))
    }
}

