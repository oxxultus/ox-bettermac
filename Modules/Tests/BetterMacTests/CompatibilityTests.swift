import Foundation
import XCTest
import BetterMacDomain

final class CompatibilityTests: XCTestCase {
    private let valid = FanProbe(index: 0, speedReadable: true, minimum: 1350, maximum: 5777, mode: true, target: true)

    private func scan(battery: Bool? = true, keys: [BatteryKey] = [.CHIE], adapter: [UInt8]? = [0],
                      count: Int? = 1, fans: [FanProbe]? = nil, fanless: Bool = false,
                      major: Int = 27, untrusted: String? = nil) -> HardwareScan {
        HardwareScan(model: untrusted ?? "Mac16,7", chip: untrusted ?? "Apple M4 Pro",
            firmware: untrusted ?? "mBoot-20457.61.4", system: .init(majorVersion: major, minorVersion: 3, patchVersion: 0),
            build: untrusted ?? "26C62", version: untrusted ?? "0.8.4", batteryPresent: battery, keys: keys,
            adapterBytes: adapter, fanCount: count, fans: fans ?? [valid], ownership: true, fanless: fanless)
    }

    private func report(_ scan: HardwareScan, ready: Bool = true, live: Set<Int> = [0],
                        writable: Set<Int> = [0], native: Bool = true) -> CompatibilityReport {
        CompatibilityReport(hardware: scan, chargeReady: ready, dischargeReady: ready, nativeLimit: native,
                            observed: false, fanReady: ready, liveFans: live, controllableFans: writable)
    }

    func testPresenceAndPartialDiscovery() {
        let desktop = report(scan(battery: false, keys: []))
        XCTAssertEqual(desktop.charge, .unsupported)
        XCTAssertEqual(desktop.discharge, .unsupported)
        XCTAssertFalse(desktop.chargePathReady)
        XCTAssertEqual(desktop.fanControl, .controllable)
        let air = report(scan(count: nil, fans: [], fanless: true), live: [])
        XCTAssertEqual(air.fanControl, .unsupported)
        XCTAssertEqual(air.charge, .controllable)
        XCTAssertFalse(air.limitObserved)
        let missing = report(scan(battery: nil, count: nil, fans: []), live: [])
        XCTAssertEqual(missing.charge, .unverified)
        XCTAssertEqual(missing.fanControl, .unverified)
        XCTAssertEqual(report(scan(count: 0, fanless: true)).fanControl, .unverified)
    }

    func testIndependentControlPaths() {
        XCTAssertEqual(report(scan(), native: false).charge, .unverified)
        XCTAssertEqual(report(scan(keys: []), native: true).discharge, .unverified)
        for bytes: [UInt8] in [[32], [40], [8, 0], []] {
            let result = report(scan(adapter: bytes))
            XCTAssertEqual(result.charge, .controllable)
            XCTAssertEqual(result.discharge, .unverified)
        }
        XCTAssertEqual(report(scan(adapter: [8])).discharge, .controllable)
        let legacy = report(scan(keys: [.CH0B, .CH0I], major: 15), native: false)
        XCTAssertEqual(legacy.charge, .controllable)
        XCTAssertEqual(legacy.discharge, .controllable)
        XCTAssertEqual(report(scan(major: 15)).charge, .unverified)
        let offline = report(scan(), ready: false, live: [], writable: [])
        XCTAssertEqual(offline.charge, .readOnly)
        XCTAssertEqual(offline.fanControl, .readOnly)
        XCTAssertEqual(offline.discharge, .readOnly)
    }

    func testIncompleteFanControl() {
        XCTAssertEqual(report(scan(count: 2)).fanControl, .unverified)
        XCTAssertEqual(report(scan(), writable: []).fanControl, .readOnly)
        XCTAssertEqual(report(scan(), live: [1], writable: [1]).fanControl, .unverified)
        for (low, high) in [(-1, 500), (500, 500), (500, 50), (100, 65536)] {
            let invalid = FanProbe(index: 0, speedReadable: true, minimum: low, maximum: high, mode: true, target: true)
            XCTAssertNil(invalid.maximumRPM)
            XCTAssertEqual(report(scan(fans: [invalid])).fanControl, .unverified)
        }
        let missingMode = FanProbe(index: 0, speedReadable: true, minimum: 0, maximum: 3000, mode: false, target: true)
        XCTAssertEqual(report(scan(fans: [missingMode])).fanControl, .unverified)
    }

    func testReportIsAllowlistedAndStable() throws {
        for input in ["Mac16,7\n", "account@example.com", "10.0.0.1", "/Users/private", "mBoot-1.0/serial", "Apple M4 Pro (personal)"] {
            let data = try report(scan(untrusted: input)).json()
            let top = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let hardware = try XCTUnwrap(top["hardware"] as? [String: Any])
            for field in ["model", "chip", "build", "version", "firmware"] { XCTAssertNil(hardware[field]) }
            XCTAssertEqual(Set(top.keys), ["schema", "charge", "discharge", "fanControl", "chargePathReady",
                                           "nativeLimit", "fanHelperReady", "limitObserved", "hardware"])
            XCTAssertEqual(Set(hardware.keys), ["adapterLayout", "batteryPresent", "fanCount", "fanless", "fans",
                                                "keys", "os", "ownershipReadable"])
        }
        let normal = report(scan())
        XCTAssertEqual(normal.hardware.model, "Mac16,7")
        XCTAssertEqual(normal.hardware.firmware, "mBoot-20457.61.4")
        XCTAssertEqual(try normal.json(), try normal.json())
    }
}
