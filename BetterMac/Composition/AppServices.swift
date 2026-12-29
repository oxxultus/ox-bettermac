import BetterMacApplication
import BetterMacDomain

struct AppServices {
    let scanHardware: @Sendable (String) -> HardwareScan
    let battery: any BatteryConnection
    let fan: any FanConnection
    let charge: ApplyChargePolicy
    let fans: ControlFans
    let helpers: ManageHelpers
    let environment: any HelperEnvironment

    init(battery: any BatteryConnection, fan: any FanConnection, environment: any HelperEnvironment,
         scanHardware: @escaping @Sendable (String) -> HardwareScan = { HardwareProbe.scan(version: $0) }) {
        self.scanHardware = scanHardware
        self.battery = battery
        self.fan = fan
        self.environment = environment
        helpers = ManageHelpers(registry: environment)
        charge = ApplyChargePolicy(port: battery)
        fans = ControlFans(port: fan)
    }

    static let live: AppServices = {
        let environment = MacHelperRegistry()
        let helpers = ManageHelpers(registry: environment)
        return AppServices(battery: BatteryHelperClient(helpers: helpers),
                           fan: FanHelperClient(helpers: helpers), environment: environment)
    }()
}
