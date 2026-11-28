import Foundation
import Security
import SwiftUI

final class AccountVault {
  private let service = "com.dwellio.account.v1"
  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: "session",
    ]
  }
  init() {
    // Keychain may survive an uninstall; a new app installation starts signed out.
    if let root = try? FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    {
      let marker = root.appendingPathComponent("dwellio/account-install")
      if !FileManager.default.fileExists(atPath: marker.path) {
        try? clear()
        try? FileManager.default.createDirectory(
          at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("installed".utf8).write(to: marker, options: .atomic)
      }
    }
  }
  func load() throws -> AccountSession? {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    try check(status == errSecSuccess, "Unlock this device to restore your account.")
    guard let data = item as? Data, data.count <= 65536 else {
      throw DwellioError.invalid("Invalid saved account.")
    }
    let session = try JSONDecoder().decode(AccountSession.self, from: data)
    try session.validate()
    return session
  }
  func save(_ session: AccountSession) throws {
    try session.validate()
    let data = try JSONEncoder().encode(session)
    let attributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if updated == errSecItemNotFound {
      var q = query
      attributes.forEach { q[$0.key] = $0.value }
      try check(
        SecItemAdd(q as CFDictionary, nil) == errSecSuccess, "Could not securely save this account."
      )
    } else {
      try check(updated == errSecSuccess, "Could not securely save this account.")
    }
  }
  func clear() throws {
    let status = SecItemDelete(query as CFDictionary)
    try check(
      status == errSecSuccess || status == errSecItemNotFound,
      "Could not clear the saved account. Unlock this device and retry.")
  }
}
struct AccountAPIError: LocalizedError {
  var status: Int
  var errorDescription: String?
}
final class AccountAPI {
  let config: AccountConfig
  let session: URLSession
  init(_ config: AccountConfig, _ allowLocalTesting: Bool = false) throws {
    self.config = try config.validated(allowLocalTesting)
    let options = URLSessionConfiguration.ephemeral
    options.timeoutIntervalForRequest = 20
    options.urlCache = nil
    options.httpShouldSetCookies = false
    session = URLSession(configuration: options, delegate: NoRedirects(), delegateQueue: nil)
  }
  func request(
    _ path: String, _ method: String = "GET", _ body: Any? = nil, token: String? = nil,
    prefer: String? = nil
  ) async throws -> Any {
    var r = URLRequest(url: URL(string: config.url + path)!)
    r.httpMethod = method
    r.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    r.setValue("no-store", forHTTPHeaderField: "Cache-Control")
    if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
    if method != "GET" && method != "DELETE" {
      r.httpBody = try JSONSerialization.data(withJSONObject: body ?? [:])
      r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (bytes, response) = try await session.bytes(for: r)
    guard let http = response as? HTTPURLResponse else {
      throw DwellioError.invalid("Unreadable account response.")
    }
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      try check(data.count <= 65536, "The account response was too large.")
    }
    let json: Any = data.isEmpty ? [:] : (try JSONSerialization.jsonObject(with: data))
    guard (200..<300).contains(http.statusCode) else {
      let code = (json as? [String: Any])?["error_code"] as? String ?? ""
      let message: String
      if http.statusCode == 429 {
        message = "Too many attempts. Wait a little before trying again."
      } else if code == "email_not_confirmed" {
        message = "Verify your email before logging in. You can resend a code below."
      } else if code == "invalid_credentials" {
        message = "Check your email and password."
      } else if ["otp_expired", "otp_disabled"].contains(code) {
        message = "This email code is invalid or expired. Request a new one."
      } else if code == "weak_password" {
        message = "Choose a stronger password with a mix of letters, numbers and symbols."
      } else if path.hasPrefix("/rest/") {
        message =
          "Your address could not be loaded or saved. Check your connection and account service setup."
      } else if path.hasPrefix("/functions/") {
        message =
          http.statusCode == 401
          ? "Check your password and try again."
          : "Account deletion is unavailable. Try again after the account service is connected."
      } else {
        message =
          "The account request could not finish. Check your details, connection or email code."
      }
      throw AccountAPIError(status: http.statusCode, errorDescription: message)
    }
    return json
  }
  func decodeSession(_ value: Any) throws -> AccountSession {
    guard let json = value as? [String: Any], let user = json["user"] as? [String: Any],
      let id = user["id"] as? String, let email = user["email"] as? String,
      let access = json["access_token"] as? String, let refresh = json["refresh_token"] as? String
    else { throw DwellioError.invalid("The account service returned an invalid session.") }
    let expires =
      (json["expires_at"] as? Double) ?? Date().timeIntervalSince1970
      + ((json["expires_in"] as? Double) ?? 3600)
    let metadata = user["user_metadata"] as? [String: Any]
    let session = AccountSession(
      userId: id, email: email, displayName: metadata?["display_name"] as? String ?? "",
      accessToken: access, refreshToken: refresh, expiresAt: expires, issuer: config.url)
    try session.validate()
    return session
  }
  func profile(_ s: AccountSession) async throws -> DeliveryProfile? {
    let value = try await request(
      "/rest/v1/delivery_profiles?id=eq.\(s.userId)&select=*&limit=1", token: s.accessToken)
    guard let rows = value as? [[String: Any]] else {
      throw DwellioError.invalid("Unreadable account profile.")
    }
    guard let first = rows.first else { return nil }
    let profile = try JSONDecoder().decode(
      DeliveryProfile.self, from: JSONSerialization.data(withJSONObject: first))
    try profile.validate()
    try check(profile.id == s.userId, "The account service returned another user's profile.")
    return profile
  }
}
@MainActor final class AccountStore: ObservableObject {
  @Published private(set) var session: AccountSession?
  @Published private(set) var busy = false
  @Published private(set) var profileLoaded = false
  @Published var message: String?
  @Published var error: String?
  let config: AccountConfig
  private let api: AccountAPI?
  private let vault: AccountVault
  var profile: DeliveryProfile? { session?.profile }
  var configured: Bool { api != nil }
  init(config: AccountConfig? = nil, allowLocalTesting: Bool = false) {
    let bundled =
      Bundle.main.url(forResource: "account-config", withExtension: "json").flatMap {
        try? Data(contentsOf: $0)
      }.flatMap { try? JSONDecoder().decode(AccountConfig.self, from: $0) } ?? AccountConfig()
    self.config = config ?? bundled
    api = self.config.configured ? try? AccountAPI(self.config, allowLocalTesting) : nil
    vault = AccountVault()
    do {
      let saved = try vault.load()
      if let saved,
        !configured
          || saved.issuer != self.config.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      {
        try vault.clear()
        session = nil
      } else {
        session = saved
      }
    } catch {
      self.error =
        "Unlock this device or sign in again to restore your account. Local rooms were kept."
    }
    if configured && session != nil { refresh() }
  }
  func clearNotice() {
    message = nil
    error = nil
  }
  private func service() throws -> AccountAPI {
    guard let api else {
      throw DwellioError.invalid("Accounts are not connected yet. You can keep using local rooms.")
    }
    return api
  }
  private func persist(_ s: AccountSession) throws {
    try vault.save(s)
    session = s
  }
  func run(_ action: @escaping () async throws -> Void, onSuccess: (() -> Void)? = nil) {
    guard !busy else { return }
    busy = true
    clearNotice()
    Task {
      defer { busy = false }
      do {
        try await action()
        onSuccess?()
      } catch {
        self.error =
          error is URLError
          ? "Could not reach your account. Check the network and retry."
          : error.localizedDescription
      }
    }
  }
  private func finishLogin(_ s: AccountSession) async throws {
    try persist(s)
    profileLoaded = false
    do {
      var updated = s
      updated.profile = try await service().profile(s)
      try persist(updated)
      profileLoaded = true
    } catch {
      self.error = "You're signed in. Your address could not be loaded; retry before editing it."
    }
  }
  func login(_ email: String, _ password: String) async throws {
    let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
    try check(validEmail(email), "Enter a valid email address.")
    try check(!password.isEmpty && password.count <= 128, "Enter your password.")
    let api = try service()
    try await finishLogin(
      api.decodeSession(
        try await api.request(
          "/auth/v1/token?grant_type=password", "POST", ["email": email, "password": password])))
  }
  func signup(_ name: String, _ email: String, _ password: String) async throws -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
    try check((1...80).contains(name.count), "Enter your name (up to 80 characters).")
    try check(validEmail(email), "Enter a valid email address.")
    try validatePassword(password)
    let api = try service()
    let value = try await api.request(
      "/auth/v1/signup", "POST",
      ["email": email, "password": password, "data": ["display_name": name]])
    if let json = value as? [String: Any], json["access_token"] is String {
      try await finishLogin(api.decodeSession(value))
      return false
    }
    message = "Check your email for a verification code or link, then return here."
    return true
  }
  private func verify(_ email: String, _ code: String, _ type: String) async throws
    -> AccountSession
  {
    let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
    let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
    try check(
      validEmail(email) && code.range(of: #"^[0-9]{6,8}$"#, options: .regularExpression) != nil,
      "Enter your email address and the code from your email.")
    let api = try service()
    return try api.decodeSession(
      await api.request("/auth/v1/verify", "POST", ["email": email, "token": code, "type": type]))
  }
  func confirmEmail(_ email: String, _ code: String) async throws {
    try await finishLogin(verify(email, code, "signup"))
  }
  func resend(_ email: String, recovery: Bool = false) async throws {
    let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
    try check(validEmail(email), "Enter a valid email address.")
    var body = ["email": email]
    if !recovery { body["type"] = "signup" }
    _ = try await service().request(recovery ? "/auth/v1/recover" : "/auth/v1/resend", "POST", body)
    message = "If this email is eligible, a new code will arrive shortly."
  }
  func resetPassword(_ email: String, _ code: String, _ password: String) async throws {
    try validatePassword(password)
    let s = try await verify(email, code, "recovery")
    _ = try await service().request(
      "/auth/v1/user", "PUT", ["password": password], token: s.accessToken)
    try await finishLogin(s)
    message = "Password updated."
  }
  private func current() async throws -> AccountSession {
    guard let s = session else { throw DwellioError.invalid("Sign in to save an address.") }
    if s.expiresAt > Date().timeIntervalSince1970 + 60 { return s }
    do {
      let api = try service()
      var updated = try api.decodeSession(
        await api.request(
          "/auth/v1/token?grant_type=refresh_token", "POST", ["refresh_token": s.refreshToken]))
      try check(updated.userId == s.userId, "Invalid refreshed account.")
      updated.profile = s.profile
      try persist(updated)
      return updated
    } catch let error as AccountAPIError {
      if [400, 401, 403].contains(error.status) {
        try vault.clear()
        session = nil
      }
      throw error
    }
  }
  func refresh() {
    guard !busy, session != nil else { return }
    run {
      let s = try await self.current()
      var updated = s
      updated.profile = try await self.service().profile(s)
      try self.persist(updated)
      self.profileLoaded = true
    }
  }
  func saveProfile(_ value: DeliveryProfile) async throws {
    let p = value.cleaned()
    try p.validate()
    let s = try await current()
    try check(p.id == s.userId, "Sign in again before changing this address.")
    let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p))
    let result = try await service().request(
      "/rest/v1/delivery_profiles?on_conflict=id", "POST", value, token: s.accessToken,
      prefer: "resolution=merge-duplicates,return=representation")
    guard let rows = result as? [[String: Any]], rows.count == 1 else {
      throw DwellioError.invalid("The address was not confirmed as saved. Try again.")
    }
    let saved = try JSONDecoder().decode(
      DeliveryProfile.self, from: JSONSerialization.data(withJSONObject: rows[0]))
    try saved.validate()
    try check(saved.id == s.userId, "Invalid saved profile.")
    var updated = s
    updated.profile = saved
    try persist(updated)
    message = "Address saved. Discover now uses your country and postal code."
  }
  func logout() async throws {
    if let s = session {
      _ = try? await service().request("/auth/v1/logout?scope=local", "POST", token: s.accessToken)
    }
    try vault.clear()
    session = nil
    profileLoaded = false
    message = "Signed out on this device. Local rooms were kept."
  }
  func deleteAccount(_ password: String) async throws {
    try check(
      !password.isEmpty && password.count <= 128, "Enter your password to confirm deletion.")
    let s = try await current()
    let result = try await service().request(
      "/functions/v1/delete-account", "POST", ["password": password], token: s.accessToken)
    try check(
      (result as? [String: Any])?["deleted"] as? Bool == true,
      "Account deletion was not confirmed. Try again.")
    try vault.clear()
    session = nil
    profileLoaded = false
    message = "Account and saved address deleted. Local rooms were kept."
  }
}
