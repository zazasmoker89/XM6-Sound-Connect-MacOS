import Foundation

/// The kind of message carried in a frame.
public enum MessageType: UInt8, Sendable {
    case ack = 0x01
    /// Main command channel ("MDR" data).
    case command1 = 0x0c
    /// Secondary command channel (used e.g. for voice guidance settings).
    case command2 = 0x0e
}

/// One message exchanged with the headphones over RFCOMM.
///
/// Wire format:
///
///     0x3E | type | seq | length (UInt32 BE) | payload | checksum | 0x3C
///
/// The checksum is the 8-bit sum of every byte from `type` through the end of
/// the payload. Everything between the start and end markers is escaped: any
/// occurrence of 0x3C, 0x3D or 0x3E is written as 0x3D followed by the byte
/// with bit 4 cleared.
public struct Frame: Equatable, Sendable {
    public static let start: UInt8 = 0x3e
    public static let end: UInt8 = 0x3c
    public static let escape: UInt8 = 0x3d
    static let escapeMask: UInt8 = 0b1110_1111

    public var type: MessageType
    public var sequence: UInt8
    public var payload: [UInt8]

    public init(type: MessageType, sequence: UInt8, payload: [UInt8]) {
        self.type = type
        self.sequence = sequence
        self.payload = payload
    }

    /// The bytes to put on the wire.
    public func encoded() -> [UInt8] {
        var body: [UInt8] = [type.rawValue, sequence]
        let length = UInt32(payload.count)
        body += [UInt8(length >> 24 & 0xff), UInt8(length >> 16 & 0xff), UInt8(length >> 8 & 0xff), UInt8(length & 0xff)]
        body += payload
        body.append(Frame.checksum(body))

        var out: [UInt8] = [Frame.start]
        out.reserveCapacity(body.count + 4)
        for byte in body {
            if byte == Frame.start || byte == Frame.end || byte == Frame.escape {
                out.append(Frame.escape)
                out.append(byte & Frame.escapeMask)
            } else {
                out.append(byte)
            }
        }
        out.append(Frame.end)
        return out
    }

    static func checksum<C: Collection>(_ bytes: C) -> UInt8 where C.Element == UInt8 {
        bytes.reduce(0, &+)
    }

    public enum DecodeError: Error, Equatable {
        case tooShort
        case danglingEscape
        case badChecksum(expected: UInt8, actual: UInt8)
        case badLength(declared: Int, actual: Int)
        case unknownType(UInt8)
    }

    /// Decodes the escaped bytes *between* the start and end markers.
    public static func decode(body escaped: [UInt8]) throws -> Frame {
        var body: [UInt8] = []
        body.reserveCapacity(escaped.count)
        var i = 0
        while i < escaped.count {
            let byte = escaped[i]
            if byte == escape {
                i += 1
                guard i < escaped.count else { throw DecodeError.danglingEscape }
                body.append(escaped[i] | ~escapeMask)
            } else {
                body.append(byte)
            }
            i += 1
        }

        // type + seq + 4 length bytes + checksum
        guard body.count >= 7 else { throw DecodeError.tooShort }

        let expected = checksum(body[0..<(body.count - 1)])
        let actual = body[body.count - 1]
        guard expected == actual else { throw DecodeError.badChecksum(expected: expected, actual: actual) }

        let declared = Int(body[2]) << 24 | Int(body[3]) << 16 | Int(body[4]) << 8 | Int(body[5])
        let payload = Array(body[6..<(body.count - 1)])
        guard declared == payload.count else { throw DecodeError.badLength(declared: declared, actual: payload.count) }

        guard let type = MessageType(rawValue: body[0]) else { throw DecodeError.unknownType(body[0]) }
        return Frame(type: type, sequence: body[1], payload: payload)
    }
}

/// Reassembles frames from an arbitrary stream of RFCOMM chunks.
public struct FrameParser: Sendable {
    private var buffer: [UInt8] = []
    private var inFrame = false

    public init() {}

    /// Feeds raw bytes and returns every complete frame (or decode error) found.
    public mutating func feed<S: Sequence>(_ bytes: S) -> [Result<Frame, Frame.DecodeError>] where S.Element == UInt8 {
        var results: [Result<Frame, Frame.DecodeError>] = []
        for byte in bytes {
            if byte == Frame.start {
                // A start marker always begins a fresh frame (resyncs after garbage).
                buffer.removeAll(keepingCapacity: true)
                inFrame = true
            } else if byte == Frame.end {
                guard inFrame else { continue }
                inFrame = false
                do {
                    results.append(.success(try Frame.decode(body: buffer)))
                } catch let error as Frame.DecodeError {
                    results.append(.failure(error))
                } catch {
                    // decode(body:) only throws DecodeError
                }
                buffer.removeAll(keepingCapacity: true)
            } else if inFrame {
                buffer.append(byte)
                // Guard against unbounded growth if an end marker is lost.
                if buffer.count > 64 * 1024 {
                    buffer.removeAll()
                    inFrame = false
                }
            }
        }
        return results
    }
}

extension Array where Element == UInt8 {
    /// "3e:0c:00:..." style dump, handy for logs.
    public var hex: String { map { String(format: "%02x", $0) }.joined(separator: ":") }
}
