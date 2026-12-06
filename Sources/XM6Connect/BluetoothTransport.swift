#if os(macOS)
import Foundation
import IOBluetooth

/// Opens the Sony control channel (an RFCOMM service) on a paired headphone.
final class BluetoothTransport: NSObject, IOBluetoothRFCOMMChannelDelegate {
    enum TransportError: LocalizedError {
        case connectFailed(IOReturn)
        case serviceNotFound
        case channelFailed(IOReturn)

        var errorDescription: String? {
            switch self {
            case .connectFailed(let code):
                return String(format: "Couldn't connect to the headphones (0x%08x). Make sure they're on and nearby.", code)
            case .serviceNotFound:
                return "The headphones don't expose Sony's control service."
            case .channelFailed(let code):
                return String(format: "Couldn't open the control channel (0x%08x).", code)
            }
        }
    }

    /// Sony's control service on newer models (WH-1000XM5, WH-1000XM6, ...).
    static let serviceV2 = "956C7B26-D49A-4BA8-B03F-B17D393CB6E2"
    /// The service on older models (WH-1000XM3, WH-1000XM4, ...).
    static let serviceV1 = "96CC203E-5068-46AD-B32D-E316F5E069BA"

    var onOpen: (() -> Void)?
    var onData: (([UInt8]) -> Void)?
    var onClose: ((Error?) -> Void)?

    let device: IOBluetoothDevice
    private var channel: IOBluetoothRFCOMMChannel?

    init(device: IOBluetoothDevice) {
        self.device = device
    }

    var isOpen: Bool { channel?.isOpen() ?? false }

    func open() {
        if !device.isConnected() {
            let status = device.openConnection()
            guard status == kIOReturnSuccess else {
                onClose?(TransportError.connectFailed(status))
                return
            }
        }

        // The cached SDP records are usually enough; refresh them if not.
        if let channelID = findChannelID() {
            openChannel(channelID)
        } else if device.performSDPQuery(self) != kIOReturnSuccess {
            onClose?(TransportError.serviceNotFound)
        }
    }

    /// Called by IOBluetooth when `performSDPQuery(self)` finishes.
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        if let channelID = findChannelID() {
            openChannel(channelID)
        } else {
            onClose?(TransportError.serviceNotFound)
        }
    }

    private func openChannel(_ channelID: BluetoothRFCOMMChannelID) {
        var newChannel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&newChannel, withChannelID: channelID, delegate: self)
        guard status == kIOReturnSuccess else {
            onClose?(TransportError.channelFailed(status))
            return
        }
        channel = newChannel
    }

    func close() {
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
    }

    func write(_ bytes: [UInt8]) {
        guard let channel else { return }
        var buffer = bytes
        // RFCOMM writes are limited by the channel MTU; frames from this app are small,
        // but split defensively anyway.
        let mtu = max(Int(channel.getMTU()), 16)
        var offset = 0
        while offset < buffer.count {
            let length = min(mtu, buffer.count - offset)
            let status = buffer.withUnsafeMutableBytes { raw in
                channel.writeSync(raw.baseAddress!.advanced(by: offset), length: UInt16(length))
            }
            if status != kIOReturnSuccess {
                NSLog("XM6Connect: RFCOMM write failed 0x%08x", status)
                return
            }
            offset += length
        }
    }

    private func findChannelID() -> BluetoothRFCOMMChannelID? {
        for uuidString in [Self.serviceV2, Self.serviceV1] {
            guard let uuid = Self.sdpUUID(uuidString),
                  let record = device.getServiceRecord(for: uuid) else { continue }
            var channelID: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess {
                return channelID
            }
        }
        return nil
    }

    private static func sdpUUID(_ string: String) -> IOBluetoothSDPUUID? {
        guard let uuid = UUID(uuidString: string) else { return nil }
        var bytes = uuid.uuid
        return withUnsafeBytes(of: &bytes) { raw in
            IOBluetoothSDPUUID(bytes: raw.baseAddress, length: 16)
        }
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        if error == kIOReturnSuccess {
            onOpen?()
        } else {
            channel = nil
            onClose?(TransportError.channelFailed(error))
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard let dataPointer else { return }
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        onData?(bytes)
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        channel = nil
        onClose?(nil)
    }
}
#endif
