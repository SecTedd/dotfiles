// The AirPods' listening mode, which Hammerspoon can't reach, as a command for modules/audio.lua:
//   helper mode toggle           noise cancellation <-> transparency
// Exit 0 = done, 1 = failed (the reason on stderr), 2 = wrong usage,
// 3 = no AirPods connected.
//
// Apple does not document the listening mode; a macOS update can take it away, then
// the toggle fails or finds no AirPods.
// Compiled by setup.sh with the Xcode command-line tools.
import CoreAudio
import Foundation

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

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

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("mode", 2) where arguments[1] == "toggle":
    toggleMode()
default:
    fail("usage: helper mode toggle", code: 2)
}
