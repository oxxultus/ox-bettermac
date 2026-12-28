import Foundation

enum ProfileAgentClient {
  static func review(_ serviceID: String) async throws -> ProfileRemoval? {
    let data: Data? = try await call { $0.review(serviceID, reply: $1) }
    guard let data else { return nil }
    return try JSONDecoder().decode(ProfileRemoval.self, from: data)
  }

  static func remove(_ target: ProfileRemoval) async throws -> Bool {
    let data = try JSONEncoder().encode(target)
    return try await call { $0.remove(data, reply: $1) }
  }

  private static func call<T: Sendable>(
    _ send: (ProfileManagement, @escaping (T) -> Void) -> Void
  ) async throws -> T {
    let connection = NSXPCConnection(serviceName: ProfileService.agent)
    guard let rule = HelperTrust.requirement(for: ProfileService.agent) else {
      throw Notice("팀 서명이 있는 BetterMac에서만 프로필을 관리할 수 있습니다.")
    }
    connection.setCodeSigningRequirement(rule)
    connection.remoteObjectInterface = NSXPCInterface(with: ProfileManagement.self)
    connection.resume()
    defer { connection.invalidate() }
    return try await withCheckedThrowingContinuation { continuation in
      let proxy = connection.remoteObjectProxyWithErrorHandler { error in
        continuation.resume(throwing: error)
      }
      guard let agent = proxy as? ProfileManagement else {
        return continuation.resume(throwing: Notice("프로필 관리 도구를 열지 못했어요."))
      }
      send(agent) { continuation.resume(returning: $0) }
    }
  }
}
