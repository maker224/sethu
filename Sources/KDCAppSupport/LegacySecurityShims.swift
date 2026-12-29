import Foundation
import Security

// Centralized shims for Security.framework APIs that Apple deprecated in
// macOS 10.15 but that Sethu still relies on (SecureTransport TLS 1.2 +
// temporary identity keychains). Keeping the calls behind @_silgen_name
// declarations avoids scattering deprecation warning noise while preserving
// the audit trail in one file. Migration to Network.framework is tracked
// separately.
//
// NOTE: ABI signatures mirror the C headers in
// Security.framework/Versions/A/Headers/{SecKeychain,SecureTransport}.h.

/// Decodes a NUL-terminated C string without the deprecated `String(cString:)`
/// initializer (which expects a different pointer type on recent SDKs).
func kdcDecodeCString(_ pointer: UnsafePointer<CChar>?) -> String {
    guard let pointer else { return "" }
    let raw = UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self)
    return String(decoding: UnsafeBufferPointer(start: raw, count: Int(strlen(pointer))), as: UTF8.self)
}

@_silgen_name("SecKeychainSetUserInteractionAllowed")
func kdcSecKeychainSetUserInteractionAllowed(_ state: DarwinBoolean) -> OSStatus

@_silgen_name("SecKeychainGetUserInteractionAllowed")
func kdcSecKeychainGetUserInteractionAllowed(_ state: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus

@_silgen_name("SecKeychainCreate")
func kdcSecKeychainCreate(
    _ pathName: UnsafePointer<CChar>?,
    _ passwordLength: UInt32,
    _ password: UnsafeRawPointer?,
    _ promptUser: DarwinBoolean,
    _ initialAccess: SecAccess?,
    _ keychain: UnsafeMutablePointer<SecKeychain?>
) -> OSStatus

@_silgen_name("SecKeychainSetSettings")
func kdcSecKeychainSetSettings(
    _ keychain: SecKeychain?,
    _ newSettings: UnsafePointer<SecKeychainSettings>?
) -> OSStatus

@_silgen_name("SecKeychainUnlock")
func kdcSecKeychainUnlock(
    _ keychain: SecKeychain?,
    _ passwordLength: UInt32,
    _ password: UnsafeRawPointer?,
    _ usePassword: DarwinBoolean
) -> OSStatus

@_silgen_name("SecKeychainDelete")
func kdcSecKeychainDelete(_ keychainOrArray: SecKeychain?) -> OSStatus

// MARK: - SecureTransport

typealias KDCSSLReadFunc = @convention(c) (
    UnsafeRawPointer,
    UnsafeMutableRawPointer,
    UnsafeMutablePointer<Int>
) -> OSStatus

typealias KDCSSLWriteFunc = @convention(c) (
    UnsafeRawPointer,
    UnsafeRawPointer,
    UnsafeMutablePointer<Int>
) -> OSStatus

@_silgen_name("SSLCreateContext")
func kdcSSLCreateContext(_ alloc: CFAllocator?, _ protocolSide: Int32, _ connectionType: Int32) -> SSLContext?

@_silgen_name("SSLSetSessionOption")
func kdcSSLSetSessionOption(_ context: SSLContext?, _ option: Int32, _ value: UInt8) -> OSStatus

@_silgen_name("SSLSetIOFuncs")
func kdcSSLSetIOFuncs(_ context: SSLContext?, _ readFunc: KDCSSLReadFunc?, _ writeFunc: KDCSSLWriteFunc?) -> OSStatus

@_silgen_name("SSLSetProtocolVersionMin")
func kdcSSLSetProtocolVersionMin(_ context: SSLContext?, _ version: Int32) -> OSStatus

@_silgen_name("SSLSetProtocolVersionMax")
func kdcSSLSetProtocolVersionMax(_ context: SSLContext?, _ version: Int32) -> OSStatus

@_silgen_name("SSLSetCertificate")
func kdcSSLSetCertificate(_ context: SSLContext?, _ certRefs: CFArray?) -> OSStatus

@_silgen_name("SSLSetConnection")
func kdcSSLSetConnection(_ context: SSLContext?, _ connection: UnsafeRawPointer?) -> OSStatus

@_silgen_name("SSLCopyPeerTrust")
func kdcSSLCopyPeerTrust(_ context: SSLContext?, _ trust: UnsafeMutablePointer<SecTrust?>) -> OSStatus

@_silgen_name("SSLSetClientSideAuthenticate")
func kdcSSLSetClientSideAuthenticate(_ context: SSLContext?, _ auth: Int32) -> OSStatus

@_silgen_name("SSLHandshake")
func kdcSSLHandshake(_ context: SSLContext?) -> OSStatus

@_silgen_name("SSLWrite")
func kdcSSLWrite(
    _ context: SSLContext?,
    _ data: UnsafeRawPointer?,
    _ dataLength: Int,
    _ processed: UnsafeMutablePointer<Int>
) -> OSStatus

@_silgen_name("SSLRead")
func kdcSSLRead(
    _ context: SSLContext?,
    _ data: UnsafeMutableRawPointer?,
    _ dataLength: Int,
    _ processed: UnsafeMutablePointer<Int>
) -> OSStatus

@_silgen_name("SSLClose")
func kdcSSLClose(_ context: SSLContext?) -> OSStatus
