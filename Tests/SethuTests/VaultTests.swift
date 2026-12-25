import XCTest
@testable import Sethu

final class VaultTests: XCTestCase {
    func testChunkResumeOffsetsAndChecksums() throws {
        let total = TransferChunkPlanner.defaultChunkSize * 3 + 17
        XCTAssertEqual(TransferChunkPlanner.totalChunks(totalBytes: total), 4)
        XCTAssertEqual(TransferChunkPlanner.resumeOffset(completedBytes: -10, totalBytes: total), 0)
        XCTAssertEqual(TransferChunkPlanner.nextOffset(currentOffset: 0, totalBytes: total), TransferChunkPlanner.defaultChunkSize)
        XCTAssertEqual(TransferChunkPlanner.nextOffset(currentOffset: TransferChunkPlanner.defaultChunkSize, totalBytes: total), TransferChunkPlanner.defaultChunkSize * 2)
        XCTAssertEqual(TransferChunkPlanner.resumeOffset(completedBytes: total + 100, totalBytes: total), total)
        XCTAssertEqual(TransferChunkPlanner.remainingBytes(completedBytes: 1024, totalBytes: total), total - 1024)

        let abc = Data("abc".utf8)
        let sha = TransferChunkPlanner.sha256Hex(of: abc)
        XCTAssertEqual(sha, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertTrue(TransferChunkPlanner.checksumMatches(expected: "sha256:" + sha, actual: sha))
        XCTAssertFalse(TransferChunkPlanner.checksumMatches(expected: sha, actual: TransferChunkPlanner.sha256Hex(of: Data("abd".utf8))))
        XCTAssertTrue(TransferChunkPlanner.checksumMatches(expected: "", actual: "anything"))
    }

    func testProgressStorePersistsResumeStateWithOwnerPermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-progress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TransferProgressStore(directoryURL: dir)
        let record = TransferResumeRecord(
            transferId: "transfer-1",
            filename: "video.mov",
            totalBytes: 5_000_000,
            completedBytes: 1_500_000,
            checksumSHA256: "abc",
            direction: "outgoing"
        )
        store.save(record)
        XCTAssertEqual(store.load(transferId: "transfer-1"), record)
        XCTAssertEqual(store.all(), [record])
        let fileURL = dir.appendingPathComponent("transfer-1.json")
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        store.remove(transferId: "transfer-1")
        XCTAssertNil(store.load(transferId: "transfer-1"))
    }

    func testPathTraversalRejectionAndConflictNaming() throws {
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("../evil.txt"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("a/../../evil.txt"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("/etc/passwd"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("a\\b.txt"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("a//b.txt"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath("a/./b.txt"))
        XCTAssertNil(VaultPathValidator.normalizedRelativePath(""))
        XCTAssertEqual(VaultPathValidator.normalizedRelativePath("notes/today.md"), "notes/today.md")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-vault-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-outside-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let link = root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertNil(VaultPathValidator.safeURL(root: root, relativePath: "link.txt"))
        XCTAssertNotNil(VaultPathValidator.safeURL(root: root, relativePath: "ok/file.txt"))
        XCTAssertNil(VaultPathValidator.safeURL(root: root, relativePath: "../escape.txt"))

        XCTAssertEqual(VaultPathValidator.conflictName(for: "report.pdf", existing: []), "report.pdf")
        XCTAssertEqual(VaultPathValidator.conflictName(for: "report.pdf", existing: ["report.pdf"]), "report (conflict).pdf")
        XCTAssertEqual(VaultPathValidator.conflictName(for: "report.pdf", existing: ["report.pdf", "report (conflict).pdf"]), "report (conflict 2).pdf")
    }

    func testVaultSyncDeltaReconciliation() throws {
        let local = [
            "same.txt": VaultManifestEntry(path: "same.txt", size: 10, modifiedAtMs: 100, sha256: "aaa"),
            "new-local.txt": VaultManifestEntry(path: "new-local.txt", size: 5, modifiedAtMs: 100, sha256: "bbb"),
            "edited.txt": VaultManifestEntry(path: "edited.txt", size: 20, modifiedAtMs: 200, sha256: "ddd"),
            "remote-newer.txt": VaultManifestEntry(path: "remote-newer.txt", size: 30, modifiedAtMs: 100, sha256: "ggg")
        ]
        let remote = [
            "same.txt": VaultManifestEntry(path: "same.txt", size: 10, modifiedAtMs: 100, sha256: "aaa"),
            "new-remote.txt": VaultManifestEntry(path: "new-remote.txt", size: 7, modifiedAtMs: 100, sha256: "ccc"),
            "edited.txt": VaultManifestEntry(path: "edited.txt", size: 20, modifiedAtMs: 100, sha256: "eee"),
            "remote-newer.txt": VaultManifestEntry(path: "remote-newer.txt", size: 30, modifiedAtMs: 300, sha256: "fff")
        ]
        let ops = VaultSyncReconciler.reconcile(local: local, remote: remote)
        let byPath = Dictionary(uniqueKeysWithValues: ops.map { ($0.path, $0.kind) })
        XCTAssertEqual(ops.count, 4)
        XCTAssertEqual(byPath["new-local.txt"], .upload)
        XCTAssertEqual(byPath["new-remote.txt"], .download)
        XCTAssertEqual(byPath["edited.txt"], .upload)
        XCTAssertEqual(byPath["remote-newer.txt"], .download)
        XCTAssertNil(byPath["same.txt"])
    }
}
