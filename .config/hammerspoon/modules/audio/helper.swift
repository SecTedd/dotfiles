// What Hammerspoon has no binding for, as a command for modules/audio.lua:
//   helper state                 the paired Bluetooth devices' connection and battery, as JSON:
//                                {"<address>": {"connected": true, "battery": {"single": 92}},
//                                 "<address>": {"connected": false, "battery": {"left": 80, "right": 75, "case": 60}}}
//   helper connect <address>     connect a paired device
//   helper disconnect <address>  disconnect it
//   helper mode toggle           AirPods: noise cancellation <-> transparency
// Exit 0 = done, 1 = failed (the reason on stderr), 2 = wrong usage,
// 3 = no AirPods connected (mode toggle).
//
// Paired devices only: an address outside macOS's paired list is refused, and nothing
// here pairs, scans or changes the Mac's visibility.
// Apple documents neither the battery levels nor the listening mode; a macOS update
// can take them away, then the battery is missing or the toggle fails.
// macOS kills this helper on its first Bluetooth call unless the app that started it
// may use Bluetooth (System Settings → Privacy & Security → Bluetooth).
// Compiled by setup.sh with the Xcode command-line tools.
import CoreAudio
import Foundation
import IOBluetooth

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

// MARK: Bluetooth

func pairedDevices() -> [IOBluetoothDevice] {
    (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
}

func pairedDevice(_ address: String) -> IOBluetoothDevice {
    guard let device = pairedDevices().first(where: { $0.addressString == address }) else {
        fail("not a paired device: \(address)")
    }
    return device
}

let batteryProperties = [
    "single": "batteryPercentSingle",
    "left": "batteryPercentLeft",
    "right": "batteryPercentRight",
    "case": "batteryPercentCase",
]

// 0 stands for "unknown" and is left out
func battery(_ device: IOBluetoothDevice) -> [String: Int] {
    var levels: [String: Int] = [:]
    for (part, property) in batteryProperties where device.responds(to: Selector(property)) {
        if let level = device.value(forKey: property) as? Int, level > 0 {
            levels[part] = level
        }
    }
    return levels
}

func printState() {
    var state: [String: [String: Any]] = [:]
    for device in pairedDevices() {
        if let address = device.addressString {
            state[address] = ["connected": device.isConnected(), "battery": battery(device)]
        }
    }
    guard let json = try? JSONSerialization.data(withJSONObject: state, options: [.sortedKeys]) else {
        fail("could not write the devices' state as JSON")
    }
    print(String(decoding: json, as: UTF8.self))
}

func connect(_ device: IOBluetoothDevice) {
    let status = device.openConnection()
    guard status == kIOReturnSuccess, device.isConnected() else {
        fail("could not connect (IOReturn \(status))")
    }
}

// closeConnection returns, and isConnected turns false, about two seconds before the
// link is down: until then the rest of macOS still sees the device as connected, and
// leaving earlier can keep the link up. macOS announces the real end
final class LinkWatcher: NSObject {
    var down = false

    @objc func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        down = true
    }
}

let disconnectWait: TimeInterval = 10

func disconnect(_ device: IOBluetoothDevice) {
    guard device.isConnected() else { return }
    let watcher = LinkWatcher()
    device.register(forDisconnectNotification: watcher, selector: #selector(LinkWatcher.disconnected(_:device:)))
    let status = device.closeConnection()
    guard status == kIOReturnSuccess else {
        fail("could not disconnect (IOReturn \(status))")
    }
    let deadline = Date().addingTimeInterval(disconnectWait)
    while !watcher.down, Date() < deadline {
        guard RunLoop.current.run(mode: .default, before: deadline) else { break }
    }
    guard watcher.down else {
        fail("still connected after \(Int(disconnectWait)) s")
    }
}

// MARK: AirPods listening mode

func fourCharCode(_ text: String) -> UInt32 {
    text.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
}

let systemObject = AudioObjectID(kAudioObjectSystemObject)
let listeningMode = fourCharCode("lstm") // a property of the AirPods' audio device
let noiseCancellation: UInt32 = 2
let transparency: UInt32 = 3

func audioDevices() -> [AudioObjectID] {
    var property = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(systemObject, &property, 0, nil, &size) == noErr else { return [] }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(systemObject, &property, 0, nil, &size, &devices) == noErr else { return [] }
    return devices
}

func readNumber(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var property = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return nil }
    return value
}

func hasListeningMode(_ device: AudioObjectID) -> Bool {
    var property = address(listeningMode)
    return AudioObjectHasProperty(device, &property)
}

// The current output if it has a listening mode, else any connected device that has one
func listeningDevice() -> AudioObjectID? {
    let candidates = audioDevices().filter(hasListeningMode)
    if let current = readNumber(systemObject, kAudioHardwarePropertyDefaultOutputDevice), candidates.contains(current) {
        return current
    }
    return candidates.first
}

func toggleMode() {
    guard let device = listeningDevice() else { exit(3) }
    guard let current = readNumber(device, listeningMode) else {
        fail("could not read the listening mode")
    }
    var next = current == noiseCancellation ? transparency : noiseCancellation
    var property = address(listeningMode)
    let status = AudioObjectSetPropertyData(device, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size), &next)
    guard status == noErr else {
        fail("could not set the listening mode (OSStatus \(status))")
    }
}

// MARK: Command line

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("state", 1):
    printState()
case ("connect", 2):
    connect(pairedDevice(arguments[1]))
case ("disconnect", 2):
    disconnect(pairedDevice(arguments[1]))
case ("mode", 2) where arguments[1] == "toggle":
    toggleMode()
default:
    fail("usage: helper state | connect <address> | disconnect <address> | mode toggle", code: 2)
}
