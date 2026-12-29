import Foundation

public enum HardwareSupport: String, Encodable, Sendable {
    case controllable, readOnly, unsupported, unverified
}

public enum BatteryKey: String, CaseIterable, Encodable, Sendable {
    case CHTE, CH0B, CH0C, CHIE, CH0I, CH0J
}

public struct FanProbe: Encodable, Sendable {
    public let index: Int
    public let speedReadable: Bool
    public let minimumRPM: Int?
    public let maximumRPM: Int?
    public let modeReadable: Bool
    public let targetReadable: Bool

    public init(index: Int, speedReadable: Bool, minimum: Int?, maximum: Int?, mode: Bool, target: Bool) {
        self.index = index
        self.speedReadable = speedReadable
        if let minimum, let maximum, minimum >= 0, maximum > minimum, maximum <= 65_535 {
            minimumRPM = minimum
            maximumRPM = maximum
        } else {
            minimumRPM = nil
            maximumRPM = nil
        }
        modeReadable = mode
        targetReadable = target
    }
}

// Only non-unique hardware classes, versions and read capabilities cross the export boundary.
// Never serialize IOKit dictionaries, command output, raw key values or diagnostic strings.
public struct HardwareScan: Encodable, Sendable {
    public enum AdapterLayout: String, Encodable, Sendable { case standard, unexpected, unknown }
    public let model: String?
    public let chip: String?
    public let firmware: String?
    public let os: String
    public let build: String?
    public let version: String?
    public let batteryPresent: Bool?
    public let keys: [BatteryKey]
    public let adapterLayout: AdapterLayout
    public let fanCount: Int?
    public let fans: [FanProbe]
    public let ownershipReadable: Bool
    public let fanless: Bool

    public init(model: String, chip: String, firmware: String, system: OperatingSystemVersion,
                build: String, version: String, batteryPresent: Bool?, keys: [BatteryKey],
                adapterBytes: [UInt8]?, fanCount: Int?, fans: [FanProbe], ownership: Bool,
                fanless: Bool) {
        func checked(_ value: String, _ pattern: String) -> String? {
            value.range(of: pattern, options: .regularExpression) == value.startIndex..<value.endIndex ? value : nil
        }
        self.model = checked(model, #"(?:Mac|MacBookPro|MacBookAir|Macmini|iMac|MacPro|MacBook|MacStudio)[0-9]{1,3},[0-9]{1,3}"#)
        self.chip = checked(chip, #"Apple (?:M[0-9]{1,2}(?: Pro| Max| Ultra)?|A18 Pro)"#)
        self.firmware = checked(firmware, #"(?:mBoot|iBoot)-[0-9]{1,6}(?:\.[0-9]{1,6}){1,6}"#)
        os = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        self.build = checked(build, #"[0-9]{1,3}[A-Z][0-9]{1,6}[a-z]?"#)
        self.version = checked(version, #"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}"#)
        self.batteryPresent = batteryPresent
        self.keys = keys
        if let adapterBytes, keys.contains(.CHIE) {
            adapterLayout = adapterBytes == [0] || adapterBytes == [8] ? .standard : .unexpected
        } else { adapterLayout = .unknown }
        self.fanCount = fanCount.flatMap { (0...8).contains($0) ? $0 : nil }
        self.fans = fans
        ownershipReadable = ownership
        self.fanless = fanless && fans.isEmpty && (fanCount ?? 0) == 0
    }
}

public struct CompatibilityReport: Encodable, Sendable {
    public let schema = 1
    public let hardware: HardwareScan
    public let charge: HardwareSupport
    public let discharge: HardwareSupport
    public let fanControl: HardwareSupport
    public let limitObserved: Bool
    public let nativeLimit: Bool
    public let chargePathReady: Bool
    public let fanHelperReady: Bool

    // Ready means the existing control path is available. Never issue test writes.
    // An observed hold at the limit cannot prove which backend caused it.
    public init(hardware: HardwareScan, chargeReady: Bool, dischargeReady: Bool, nativeLimit: Bool = false, observed: Bool,
                fanReady: Bool, liveFans: Set<Int>, controllableFans: Set<Int>) {
        self.hardware = hardware
        self.nativeLimit = hardware.batteryPresent == true && nativeLimit
        chargePathReady = hardware.batteryPresent == true && chargeReady
        limitObserved = chargePathReady && observed
        fanHelperReady = !hardware.fanless && fanReady
        switch hardware.batteryPresent {
        case false:
            charge = .unsupported
            discharge = .unsupported
        case nil:
            charge = .unverified
            discharge = .unverified
        case true:
            let modern = (Int(hardware.os.prefix { $0 != "." }) ?? 0) >= 27
            let chargeKey = !Set(hardware.keys).isDisjoint(with: [.CHTE, .CH0B, .CH0C])
            if !chargeReady { charge = .readOnly }
            else if (modern ? (nativeLimit || limitObserved) : chargeKey) { charge = .controllable }
            else { charge = .unverified }

            let legacyKey = !modern && (hardware.keys.contains(.CH0I) || hardware.keys.contains(.CH0J))
            if hardware.adapterLayout == .unexpected { discharge = .unverified }
            else if !dischargeReady { discharge = .readOnly }
            else if hardware.adapterLayout == .standard || legacyKey { discharge = .controllable }
            else { discharge = .unverified }
        }

        let readable = hardware.fans.contains { $0.speedReadable } || (fanReady && !liveFans.isEmpty)
        let indices = Set(hardware.fans.map(\.index))
        if hardware.fanless && liveFans.isEmpty {
            fanControl = .unsupported
        } else if !readable {
            fanControl = .unverified
        } else if !fanReady || controllableFans.isEmpty {
            fanControl = .readOnly
        } else if hardware.ownershipReadable, hardware.fanCount == indices.count,
                  !indices.isEmpty, indices == liveFans, indices == controllableFans,
                  hardware.fans.allSatisfy({ $0.speedReadable && $0.minimumRPM != nil && $0.modeReadable && $0.targetReadable }) {
            fanControl = .controllable
        } else {
            fanControl = .unverified
        }
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
