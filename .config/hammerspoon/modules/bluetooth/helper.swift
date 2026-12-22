// Bluetooth, which Hammerspoon has no binding for, as a command for modules/bluetooth.lua:
//   helper state                 the paired devices' connection and battery, as JSON:
//                                {"<address>": {"connected": true, "battery": {"single": 92}},
//                                 "<address>": {"connected": false, "battery": {"left": 80, "right": 75, "case": 60}}}
//   helper connect <address>     connect a paired device
//   helper disconnect <address>  disconnect it
// Exit 0 = done, 1 = failed (the reason on stderr), 2 = wrong usage.
//
// Paired devices only: an address outside macOS's paired list is refused, and nothing
// here pairs, scans or changes the Mac's visibility.
// Apple does not document the battery levels; a macOS update can take them away, then
// the battery is missing.
// macOS kills this helper on its first Bluetooth call unless the app that started it
// may use Bluetooth (System Settings → Privacy & Security → Bluetooth).
// Compiled by setup.sh with the Xcode command-line tools.
import Foundation
import IOBluetooth

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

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

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("state", 1):
    printState()
case ("connect", 2):
    connect(pairedDevice(arguments[1]))
case ("disconnect", 2):
    disconnect(pairedDevice(arguments[1]))
default:
    fail("usage: helper state | connect <address> | disconnect <address>", code: 2)
}
