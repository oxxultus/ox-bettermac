import Foundation

/// Only the selected service and non-secret identifiers cross the XPC boundary.
struct ProfileRemoval: Codable, Equatable, Sendable {
  static let prefix = "com.bettermac.app.l2tp."
  static let description = "BetterMac에서 만든 L2TP/IPsec VPN 구성입니다."
  let serviceID: String
  let name: String
  let profile: UUID
  let payload: UUID
  let installed: String
  var identifier: String { Self.prefix + profile.uuidString }
}

// Both ends must use the same Objective-C name even though they have separate modules.
@objc(VPNProfileManagement) protocol ProfileManagement {
  func review(_ serviceID: String, reply: @escaping (Data?) -> Void)
  func remove(_ confirmation: Data, reply: @escaping (Bool) -> Void)
}

enum ProfileService {
  static let app = "com.bettermac.app"
  static let agent = app + ".profiles"
}
