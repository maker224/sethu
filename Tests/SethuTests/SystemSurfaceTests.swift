import XCTest
@testable import Sethu

final class SystemSurfaceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10_000)

    private func pasteItems(_ count: Int) -> [MenuBarPasteboardProjection] {
        (0..<count).map { index in
            MenuBarPasteboardProjection(
                id: "p\(index)",
                text: "Item \(index)",
                kind: index == 0 ? .otp : .text,
                timestamp: Date(timeIntervalSince1970: Double(index))
            )
        }
    }

    private func feedGroups(_ count: Int) -> [MenuBarFeedGroupProjection] {
        (0..<count).map { index in
            MenuBarFeedGroupProjection(
                id: "group\(index)",
                appName: "App\(index)",
                senderLabel: "Sender\(index)",
                preview: "Preview \(index)",
                unreadCount: index + 1,
                notificationId: "n\(index)",
                deviceId: "device",
                requestReplyId: index == 0 ? "reply0" : nil,
                timestamp: Date(timeIntervalSince1970: Double(100 - index))
            )
        }
    }

    func testPopoverProjectsHeaderTransportBatteryAndMetrics() {
        let device = MenuBarDeviceProjection(
            deviceId: "android-1",
            name: "Pixel",
            isConnected: true,
            isPaired: true,
            batteryPercent: 88,
            batteryCharging: true
        )
        let live = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            device: device,
            hasLiveBridgeMetrics: true,
            latencyMs: 12,
            throughputMbps: 18.5,
            focusQueuedCount: 2
        ))
        XCTAssertEqual(live.header.deviceName, "Pixel")
        XCTAssertTrue(live.header.isConnected)
        XCTAssertTrue(live.header.isPaired)
        XCTAssertEqual(live.header.batteryText, "88% ⚡")
        XCTAssertEqual(live.header.transportText, "Direct LAN • TLS 1.2")
        XCTAssertEqual(live.header.latencyText, "12 ms")
        XCTAssertEqual(live.header.throughputText, "18.5 MB/s")
        XCTAssertEqual(live.header.focusQueuedCount, 2)
        XCTAssertEqual(live.priority, .none)
        XCTAssertEqual(live.transfer, .idle)
        XCTAssertTrue(live.recentGroups.isEmpty)

        let fallback = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            device: MenuBarDeviceProjection(deviceId: "x", name: "Phone", isConnected: true, isPaired: true)
        ))
        XCTAssertEqual(fallback.header.batteryText, "—")
        XCTAssertEqual(fallback.header.transportText, "Direct LAN • connected")
        XCTAssertEqual(fallback.header.latencyText, "— ms")
        XCTAssertEqual(fallback.header.throughputText, "0 KB/s")

        let unpaired = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            device: MenuBarDeviceProjection(deviceId: "x", name: "Phone", isConnected: true, isPaired: false, batteryPercent: 50)
        ))
        XCTAssertEqual(unpaired.header.transportText, "Connected — pairing required")
        XCTAssertEqual(unpaired.header.latencyText, "— ms", "latency is only trusted on a paired live bridge")

        let offline = MenuBarPopoverProjector.project(MenuBarPopoverInput(now: now))
        XCTAssertFalse(offline.header.isConnected)
        XCTAssertEqual(offline.header.deviceName, "No paired device")
        XCTAssertEqual(offline.header.transportText, "Waiting for device")
    }

    func testOTPPinningPriorityPasteboardCapAndExpiryFallback() {
        let items = pasteItems(6)
        let futureOTP = MenuBarOTPProjection(code: "482913", sourceApp: "Messages", expiresAt: now.addingTimeInterval(30))
        let pinned = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            otp: futureOTP,
            pasteboard: items
        ))
        XCTAssertEqual(pinned.priority, .otp(futureOTP), "a live OTP always pins above pasteboard history")

        let expiredOTP = MenuBarOTPProjection(code: "111222", sourceApp: "Messages", expiresAt: now.addingTimeInterval(-1))
        let expired = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            otp: expiredOTP,
            pasteboard: items
        ))
        guard case .pasteboard(let expiredItems) = expired.priority else {
            return XCTFail("expired OTP should fall back to pasteboard")
        }
        XCTAssertEqual(expiredItems.map(\.id), ["p0", "p1", "p2"], "priority strip caps at latest 3 items")
        XCTAssertEqual(expiredItems.first?.kind, .otp)

        let barelyLive = MenuBarOTPProjection(code: "999000", sourceApp: "Bank", expiresAt: now.addingTimeInterval(0.1))
        XCTAssertEqual(
            MenuBarPopoverProjector.project(MenuBarPopoverInput(now: now, otp: barelyLive, pasteboard: items)).priority,
            .otp(barelyLive)
        )

        let blankOTP = MenuBarOTPProjection(code: "   ", sourceApp: "Bank", expiresAt: now.addingTimeInterval(30))
        guard case .pasteboard = MenuBarPopoverProjector.project(MenuBarPopoverInput(now: now, otp: blankOTP, pasteboard: items)).priority else {
            return XCTFail("blank OTP should not pin")
        }
        XCTAssertEqual(
            MenuBarPopoverProjector.project(MenuBarPopoverInput(now: now, pasteboard: [])).priority,
            .none
        )
    }

    func testUnreadRecentFeedCapsAtThreeAndTransferSurface() {
        let groups = feedGroups(5)
        let transfer = MenuBarTransferProjection(
            id: "t1",
            filename: "video.mov",
            direction: "outgoing",
            bytesTransferred: 250,
            totalBytes: 1000,
            bytesPerSecond: 2 * 1024 * 1024,
            isPaused: false
        )
        let second = MenuBarTransferProjection(
            id: "t2",
            filename: "photo.jpg",
            direction: "incoming",
            bytesTransferred: 50,
            totalBytes: 100,
            bytesPerSecond: 0,
            isPaused: true
        )
        let projected = MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            transfers: [transfer, second],
            feedGroups: groups
        ))
        XCTAssertEqual(projected.recentGroups.map(\.id), ["group0", "group1", "group2"], "recent feed caps at top 3")
        XCTAssertEqual(projected.recentGroups.first?.requestReplyId, "reply0")
        XCTAssertEqual(projected.header.unreadCount, 15, "header unread total still counts every group")
        XCTAssertEqual(projected.header.activeTransferCount, 2)
        XCTAssertEqual(projected.transfer, .active(transfer), "first active transfer drives the compact bar")
        XCTAssertEqual(transfer.fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(transfer.speedText, "2.0 MB/s")
        XCTAssertEqual(second.speedText, "0 KB/s")
        let clamped = MenuBarTransferProjection(id: "x", filename: "x", direction: "outgoing", bytesTransferred: 2000, totalBytes: 1000, bytesPerSecond: 0, isPaused: false)
        XCTAssertEqual(clamped.fraction, 1)

        let idle = MenuBarPopoverProjector.project(MenuBarPopoverInput(now: now, transfers: []))
        XCTAssertEqual(idle.transfer, .idle)

        let icon = MenuBarIconState(isConnected: true, hasActiveTransfer: true, transferFraction: 3.4, unreadCount: 2, focusPending: true)
        XCTAssertEqual(icon.transferFraction, 1, "icon progress clamps to a full circle")
    }

    func testMenuBarDragDropRoutingFlattensFoldersAndCapsBatch() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sethu-menubar-drop-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("Trip", isDirectory: true)
        let nested = folder.appendingPathComponent("nested", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let fileA = root.appendingPathComponent("a.txt")
        let folderFile1 = folder.appendingPathComponent("one.jpg")
        let folderFile2 = nested.appendingPathComponent("two.png")
        let folderFile3 = folder.appendingPathComponent("three.mov")
        for url in [fileA, folderFile1, folderFile2, folderFile3] {
            try Data("payload".utf8).write(to: url)
        }
        let missing = root.appendingPathComponent("missing.txt")

        let routed = MenuBarDropRouter.route([fileA, folder, missing, fileA])
        XCTAssertEqual(Set(routed.map(\.lastPathComponent)), ["a.txt", "one.jpg", "two.png", "three.mov"])
        XCTAssertTrue(routed.contains(fileA.standardizedFileURL), "direct dropped files are preserved")
        XCTAssertFalse(routed.contains(folder), "folders are flattened, never sent as raw directories")
        XCTAssertFalse(routed.contains(missing), "missing URLs are skipped")
        XCTAssertEqual(routed.count, Set(routed.map(\.path)).count, "duplicates are removed")

        let capped = MenuBarDropRouter.route([folder, fileA], maxFiles: 2)
        XCTAssertEqual(capped.count, 2)
        XCTAssertTrue(capped.allSatisfy { fm.fileExists(atPath: $0.path) })

        let empty = MenuBarDropRouter.route([missing])
        XCTAssertTrue(empty.isEmpty)
    }
}
