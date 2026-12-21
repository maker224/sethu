import Foundation

/// Incremental newline-delimited packet decoder for a TCP/TLS stream.
///
/// Handles packets split across reads, several packets in one read, and CRLF
/// line endings. Blank lines are ignored; malformed packets throw so the caller
/// can decide whether to drop the link.
public struct PacketFramer: Sendable {
    public let maxLineBytes: Int
    private var buffer = Data()

    public init(maxLineBytes: Int = 8 * 1024 * 1024) {
        self.maxLineBytes = maxLineBytes
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }

    public mutating func append(_ data: Data) throws -> [NetworkPacket] {
        buffer.append(data)
        var packets: [NetworkPacket] = []

        while let newlineIndex = buffer.firstIndex(of: 0x0A) {
            let lineLength = buffer.distance(from: buffer.startIndex, to: newlineIndex)
            if lineLength > maxLineBytes {
                buffer.removeAll(keepingCapacity: false)
                throw PacketCodecError.lineTooLong(limit: maxLineBytes)
            }
            var line = buffer.subdata(in: buffer.startIndex..<newlineIndex)
            buffer.removeSubrange(buffer.startIndex...newlineIndex)

            // Tolerate CRLF from non-standard peers.
            if line.last == 0x0D {
                line.removeLast()
            }
            if line.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) {
                continue
            }
            do {
                packets.append(try NetworkPacket.decode(from: line))
            } catch {
                throw error
            }
        }

        if buffer.count > maxLineBytes {
            buffer.removeAll(keepingCapacity: false)
            throw PacketCodecError.lineTooLong(limit: maxLineBytes)
        }
        return packets
    }
}
