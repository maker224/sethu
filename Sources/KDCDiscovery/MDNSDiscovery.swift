import Darwin
import dnssd
import Foundation

private func kdcMDNSRegisterCallback(
    _ sdRef: DNSServiceRef?,
    _ flags: DNSServiceFlags,
    _ errorCode: DNSServiceErrorType,
    _ name: UnsafePointer<CChar>?,
    _ regtype: UnsafePointer<CChar>?,
    _ domain: UnsafePointer<CChar>?,
    _ context: UnsafeMutableRawPointer?
) {
    // Result is processed by DNSServiceProcessResult; errors are logged by the advertiser.
}

private func kdcMDNSBrowseCallback(
    _ sdRef: DNSServiceRef?,
    _ flags: DNSServiceFlags,
    _ interfaceIndex: UInt32,
    _ errorCode: DNSServiceErrorType,
    _ serviceName: UnsafePointer<CChar>?,
    _ regtype: UnsafePointer<CChar>?,
    _ replyDomain: UnsafePointer<CChar>?,
    _ context: UnsafeMutableRawPointer?
) {
    guard errorCode == kDNSServiceErr_NoError,
          let context,
          let serviceName else { return }
    let browser = Unmanaged<MDNSBrowser>.fromOpaque(context).takeUnretainedValue()
    browser.handleBrowseReply(flags: flags, serviceName: String(cString: serviceName))
}

/// Advertises `_kdeconnect._udp` with service name = deviceId and TXT records
/// `id=<deviceId>` and `protocol=<version>` using DNS-SD.
final class MDNSAdvertiser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.kdeconnect.swift.mdns.advertise")
    private let lock = NSLock()
    private var serviceRef: DNSServiceRef?
    private var readSource: DispatchSourceRead?

    init(deviceId: String, protocolVersion: Int, port: UInt16) throws {
        let txt = DiscoveryCodec.txtRecord(deviceId: deviceId, protocolVersion: protocolVersion)
        var ref: DNSServiceRef?
        let error: DNSServiceErrorType = txt.withUnsafeBytes { buffer in
            DNSServiceRegister(
                &ref,
                0,
                0,
                deviceId,
                "_kdeconnect._udp",
                nil,
                nil,
                port.bigEndian,
                UInt16(txt.count),
                buffer.bindMemory(to: CChar.self).baseAddress,
                kdcMDNSRegisterCallback,
                nil
            )
        }
        guard error == kDNSServiceErr_NoError, let ref else {
            throw DiscoveryError.mdnsRegistrationFailed(Int32(error))
        }
        self.serviceRef = ref
        let descriptor = DNSServiceRefSockFD(ref)
        if descriptor >= 0 {
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in
                self?.processResult()
            }
            self.readSource = source
            source.resume()
        }
        processResult()
    }

    deinit {
        stop()
    }

    func stop() {
        lock.lock()
        let ref = serviceRef
        serviceRef = nil
        let source = readSource
        readSource = nil
        lock.unlock()
        source?.cancel()
        if let ref {
            DNSServiceRefDeallocate(ref)
        }
    }

    private func processResult() {
        lock.lock()
        let ref = serviceRef
        lock.unlock()
        if let ref {
            DNSServiceProcessResult(ref)
        }
    }
}

/// Browses for `_kdeconnect._udp` services. Service names are device IDs.
final class MDNSBrowser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.kdeconnect.swift.mdns.browse")
    private let lock = NSLock()
    private var serviceRef: DNSServiceRef?
    private var readSource: DispatchSourceRead?
    private let onFound: @Sendable (String) -> Void
    private let onRemoved: @Sendable (String) -> Void

    init(
        onFound: @escaping @Sendable (String) -> Void,
        onRemoved: @escaping @Sendable (String) -> Void
    ) throws {
        self.onFound = onFound
        self.onRemoved = onRemoved
        var ref: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceBrowse(
            &ref,
            0,
            0,
            "_kdeconnect._udp",
            nil,
            kdcMDNSBrowseCallback,
            context
        )
        guard error == kDNSServiceErr_NoError, let ref else {
            throw DiscoveryError.mdnsBrowseFailed(Int32(error))
        }
        self.serviceRef = ref
        let descriptor = DNSServiceRefSockFD(ref)
        if descriptor >= 0 {
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in
                self?.processResult()
            }
            self.readSource = source
            source.resume()
        }
    }

    deinit {
        stop()
    }

    func stop() {
        lock.lock()
        let ref = serviceRef
        serviceRef = nil
        let source = readSource
        readSource = nil
        lock.unlock()
        source?.cancel()
        if let ref {
            DNSServiceRefDeallocate(ref)
        }
    }

    fileprivate func handleBrowseReply(flags: DNSServiceFlags, serviceName: String) {
        if flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0 {
            onFound(serviceName)
        } else {
            onRemoved(serviceName)
        }
    }

    private func processResult() {
        lock.lock()
        let ref = serviceRef
        lock.unlock()
        if let ref {
            DNSServiceProcessResult(ref)
        }
    }
}
