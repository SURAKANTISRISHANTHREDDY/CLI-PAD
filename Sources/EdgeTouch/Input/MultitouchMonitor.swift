import Foundation
import EdgeTouchCore

// Private MultitouchSupport.framework, loaded at runtime so a missing symbol
// degrades to the scroll fallback instead of failing to launch.
private typealias MTDevice = UnsafeMutableRawPointer
private typealias ContactCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
private typealias Register = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32
private typealias Dimensions = @convention(c) (
    UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32

// A C callback cannot capture context. Guarded by `monitorLock`.
private let monitorLock = NSLock()
private weak var activeMonitor: MultitouchMonitor?

private let contactCallback: ContactCallback = { device, data, count, timestamp, _ in
    monitorLock.lock()
    let monitor = activeMonitor
    monitorLock.unlock()
    if let device { monitor?.handle(device: device, data: data, count: Int(count), time: timestamp) }
    return 0
}

final class MultitouchMonitor: TrackpadInputProvider {
    var onFrame: ((TouchFrame) -> Void)?

    private var deviceList: CFArray?  // keeps the device refs alive
    private var devices: [MTDevice] = []
    private var sizes: [MTDevice: (Double, Double)] = [:]
    private var unregister: Register?
    private var stopDevice: Stop?

    // Layout of one MTTouch record (reverse engineered; 96 bytes).
    private let stride = 96
    private let identifierOffset = 16
    private let stateOffset = 20
    private let xOffset = 32
    private let yOffset = 36

    func start() -> Bool {
        stop()
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_NOW) else { return false }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let createList = symbol("MTDeviceCreateList", CreateList.self),
              let register = symbol("MTRegisterContactFrameCallback", Register.self),
              let startDevice = symbol("MTDeviceStart", Start.self),
              let list = createList()?.takeRetainedValue()
        else { return false }
        unregister = symbol("MTUnregisterContactFrameCallback", Register.self)
        stopDevice = symbol("MTDeviceStop", Stop.self)
        let dimensions = symbol("MTDeviceGetSensorSurfaceDimensions", Dimensions.self)

        deviceList = list
        monitorLock.lock()
        activeMonitor = self
        monitorLock.unlock()

        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let device = MTDevice(mutating: raw)
            var w: Int32 = 0, h: Int32 = 0  // hundredths of a millimetre
            _ = dimensions?(device, &w, &h)
            if w > 0 && w < 8000 { continue }  // too narrow: a Magic Mouse
            sizes[device] = w > 0 ? (Double(w) / 100, Double(h) / 100) : (130, 80)
            register(device, contactCallback)
            if startDevice(device, 0) == 0 { devices.append(device) }
        }
        return !devices.isEmpty
    }

    func stop() {
        for device in devices {
            unregister?(device, contactCallback)
            _ = stopDevice?(device)
        }
        devices = []
        monitorLock.lock()
        activeMonitor = nil
        monitorLock.unlock()
    }

    fileprivate func handle(device: MTDevice, data: UnsafeMutableRawPointer?, count: Int, time: Double) {
        guard let size = sizes[device] else { return }
        var touches: [TouchPoint] = []
        if let data {
            for i in 0..<count {
                let record = data + i * stride
                let state = record.load(fromByteOffset: stateOffset, as: Int32.self)
                guard state == 3 || state == 4 else { continue }  // touching, not hovering
                touches.append(TouchPoint(
                    id: Int(record.load(fromByteOffset: identifierOffset, as: Int32.self)),
                    x: Double(record.load(fromByteOffset: xOffset, as: Float.self)),
                    y: Double(record.load(fromByteOffset: yOffset, as: Float.self))))
            }
        }
        onFrame?(TouchFrame(device: Int(bitPattern: device), touches: touches,
                            timestamp: time, widthMM: size.0, heightMM: size.1))
    }
}
