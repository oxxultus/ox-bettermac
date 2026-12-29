import Foundation
import IOKit
#if canImport(BetterMacDomain)
import BetterMacDomain
#endif

enum HardwareProbe {
    static func scan(version: String) -> HardwareScan {
        let machine = MacHardware.detect()
        let battery: Bool? = machine.hasInternalBattery ? true : (machine.isDesktop ? false : nil)
        var keys: [BatteryKey] = []
        var adapterBytes: [UInt8]?
        if battery == true {
            ReadOnlySMC.inspect(battery: true) { sample in
                for key in BatteryKey.allCases {
                    guard let value = sample(key.rawValue) else { continue }
                    keys.append(key)
                    if key == .CHIE { adapterBytes = value.bytes }
                }
            }
        }

        var count: Int?
        var fans: [FanProbe] = []
        var ownership = false
        var fanless = machine.isFanless
        if !fanless {
            ReadOnlySMC.inspect(battery: false) { sample in
                var foundFanKey = false
                func reading(_ key: String) -> Double? {
                    guard let raw = sample(key) else { return nil }
                    foundFanKey = true
                    return raw.number
                }
                func rpm(_ key: String) -> Int? {
                    guard let value = reading(key), (0...65_535).contains(value) else { return nil }
                    return Int(value.rounded())
                }
                func flag(_ key: String) -> Bool {
                    guard let value = reading(key) else { return false }
                    return value == 0 || value == 1
                }
                if let raw = sample("FNum"), raw.bytes.count == 1, let value = raw.number, (0...8).contains(value) {
                    count = Int(value)
                }
                ownership = flag("Ftst")
                // Match the helper's direct discovery fallback. Zero RPM is a real reading.
                let slots = count.flatMap { $0 > 0 ? $0 : nil } ?? 4
                for index in 0..<slots {
                    let prefix = "F\(index)"
                    let speed = rpm(prefix + "Ac")
                    let minimum = rpm(prefix + "Mn")
                    let maximum = rpm(prefix + "Mx")
                    let mode = reading(prefix + "Md") != nil || reading(prefix + "md") != nil
                    let target = rpm(prefix + "Tg") != nil
                    if speed != nil || minimum != nil || maximum != nil || mode || target {
                        fans.append(FanProbe(index: index, speedReadable: speed != nil, minimum: minimum,
                                             maximum: maximum, mode: mode, target: target))
                    }
                }
                // An empty sensor sample or a failed key read never means a fanless machine.
                if count == 0, !foundFanKey, sample("FNum")?.number == 0 {
                    fanless = true
                }
            }
        }
        return HardwareScan(model: sys("hw.model"), chip: sys("machdep.cpu.brand_string"),
            firmware: firmware(), system: ProcessInfo.processInfo.operatingSystemVersion,
            build: sys("kern.osversion"), version: version, batteryPresent: battery, keys: keys,
            adapterBytes: adapterBytes, fanCount: count, fans: fans, ownership: ownership, fanless: fanless)
    }
}

// This client has no write operation. The ABI checks also reject unknown system layouts.
private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private struct SMCVersion { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
private struct SMCPLimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpu: UInt32 = 0; var gpu: UInt32 = 0; var memory: UInt32 = 0 }
private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var attributes: UInt8 = 0
    // AppleSMC's C ABI pads SMCKeyInfoData to 12 bytes. Swift otherwise
    // packs the following fields immediately after the ninth byte.
    var reserved0: UInt8 = 0
    var reserved1: UInt8 = 0
    var reserved2: UInt8 = 0
}
private struct SMCParamStruct {
    var key: UInt32 = 0
    var version = SMCVersion()
    var limits = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var command: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

private enum ReadOnlySMC {
    enum Error: LocalizedError {
        case driverUnavailable, operationFailed(String)
        var errorDescription: String? {
            switch self {

            case .driverUnavailable: "AppleSMC driver is unavailable."
            case .operationFailed(let message): message
            }
        }
    }

    private static func read(connection: io_connect_t, key: UInt32) throws -> SMCParamStruct {
        var info = SMCParamStruct()
        info.key = key
        info.command = 9
        let keyInfo = try call(connection: connection, input: &info)
        guard (1...4).contains(keyInfo.keyInfo.dataSize) else { throw Error.operationFailed("Unsupported SMC key layout.") }
        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = keyInfo.keyInfo.dataSize
        input.command = 5
        var value = try call(connection: connection, input: &input)
        value.keyInfo = keyInfo.keyInfo
        return value
    }

    private static func call(connection: io_connect_t, input: inout SMCParamStruct) throws -> SMCParamStruct {
        guard (input.command == 5 || input.command == 9), MemoryLayout<SMCParamStruct>.stride == 80,
              MemoryLayout<SMCParamStruct>.offset(of: \SMCParamStruct.command) == 42,
              MemoryLayout<SMCParamStruct>.offset(of: \SMCParamStruct.bytes) == 48 else {
            throw Error.operationFailed("Unexpected SMC structure layout.")
        }
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let result = IOConnectCallStructMethod(connection, 2, &input, MemoryLayout<SMCParamStruct>.stride, &output, &outputSize)
        guard result == kIOReturnSuccess, outputSize == 80, output.result == 0 else {
            throw Error.operationFailed("SMC request failed (\(result), \(output.result)).")
        }
        return output
    }

    private static func fourCC(_ value: String) -> UInt32 {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    typealias Sample = (bytes: [UInt8], number: Double?)

    static func inspect(battery: Bool, _ body: ((String) -> Sample?) -> Void) {
        let first = battery ? "AppleSMCKeysEndpoint" : "AppleSMC"
        var service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(first))
        if service == 0 {
            service = IOServiceGetMatchingService(kIOMainPortDefault,
                battery ? IOServiceMatching("AppleSMC") : IOServiceNameMatching("AppleSMC"))
        }
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else {
            return
        }
        defer { IOServiceClose(connection) }
        func sample(_ name: String) -> (bytes: [UInt8], number: Double?)? {
            guard let raw = try? read(connection: connection, key: fourCC(name)) else { return nil }
            let bytes = withUnsafeBytes(of: raw.bytes) { Array($0.prefix(Int(raw.keyInfo.dataSize))) }
            var kind = raw.keyInfo.dataType.bigEndian
            let type = withUnsafeBytes(of: &kind) { String(bytes: $0, encoding: .ascii) ?? "" }
            return (bytes, FanSMCValue.decode(type: type, bytes: bytes))
        }
        body(sample)
    }
}

private func sys(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name,nil,&size,nil,0) == 0, (1...256).contains(size) else { return "?" }
    var buffer = [UInt8](repeating:0,count:size)
    guard sysctlbyname(name,&buffer,&size,nil,0) == 0 else { return "?" }
    return String(decoding:buffer.prefix { $0 != 0 },as:UTF8.self)
}
private func firmware() -> String {
    let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/chosen")
    guard entry != 0 else { return "?" }
    defer { IOObjectRelease(entry) }
    guard let data = IORegistryEntryCreateCFProperty(entry, "firmware-version" as CFString,
            kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data else { return "?" }
    let version = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    return version.range(of: #"^(mBoot|iBoot)-[0-9.]{1,40}$"#, options: .regularExpression) != nil ? version : "?"
}
