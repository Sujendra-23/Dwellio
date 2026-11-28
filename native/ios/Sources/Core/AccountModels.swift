import Foundation

let deliveryCountries = Locale.isoRegionCodes.sorted { countryName($0) < countryName($1) }
func countryName(_ code: String) -> String {
  Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code
}
func validEmail(_ value: String) -> Bool {
  value.count >= 3 && value.count <= 254
    && value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
}
func validatePassword(_ value: String) throws {
  try check((8...128).contains(value.count), "Use a password of 8 to 128 characters.")
}
struct AccountConfig: Codable {
  var url = ""
  var publishableKey = ""
  var configured: Bool { !url.isEmpty && !publishableKey.isEmpty }
  func validated(_ allowLocalTesting: Bool = false) throws -> AccountConfig {
    guard let u = URLComponents(string: url) else {
      throw DwellioError.invalid("Account service is not configured correctly.")
    }
    try check(
      u.host != nil && u.user == nil && u.password == nil && u.query == nil && u.fragment == nil
        && (u.path.isEmpty || u.path == "/")
        && (u.scheme == "https"
          || allowLocalTesting && u.scheme == "http" && u.host == "127.0.0.1"),
      "Account service is not configured correctly.")
    var anon = false
    let parts = publishableKey.split(separator: ".")
    if parts.count == 3 {
      var text = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(
        of: "_", with: "/")
      text += String(repeating: "=", count: (4 - text.count % 4) % 4)
      if let data = Data(base64Encoded: text),
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      {
        anon = json["role"] as? String == "anon"
      }
    }
    try check(
      publishableKey.count <= 4096
        && (publishableKey.hasPrefix("sb_publishable_") || anon
          || allowLocalTesting && publishableKey == "test-public-key"),
      "Use a Supabase publishable key, never a secret or service-role key.")
    var result = self
    result.url = url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return result
  }
}
struct DeliveryProfile: Codable, Equatable {
  var id: String
  var displayName: String
  var country = "IN"
  var addressLine1 = ""
  var addressLine2 = ""
  var city = ""
  var region = ""
  var postalCode = ""
  enum CodingKeys: String, CodingKey {
    case id
    case displayName = "display_name"
    case country
    case addressLine1 = "address_line1"
    case addressLine2 = "address_line2"
    case city, region
    case postalCode = "postal_code"
  }
  func cleaned() -> DeliveryProfile {
    var p = self
    p.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    p.country = country.uppercased()
    p.addressLine1 = addressLine1.trimmingCharacters(in: .whitespacesAndNewlines)
    p.addressLine2 = addressLine2.trimmingCharacters(in: .whitespacesAndNewlines)
    p.city = city.trimmingCharacters(in: .whitespacesAndNewlines)
    p.region = region.trimmingCharacters(in: .whitespacesAndNewlines)
    p.postalCode = postalCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return p
  }
  func validate() throws {
    try check(
      UUID(uuidString: id) != nil && (1...80).contains(displayName.count)
        && deliveryCountries.contains(country), "Enter your name and country.")
    try check(
      (3...160).contains(addressLine1.count) && addressLine2.count <= 160
        && (1...100).contains(city.count) && region.count <= 100 && postalCode.count <= 20,
      "Enter a street address and city within the field limits.")
    try check(
      ![displayName, addressLine1, addressLine2, city, region, postalCode].contains {
        $0.rangeOfCharacter(from: .controlCharacters) != nil
      }, "Remove line breaks or control characters from your address.")
    try check(
      postalCode.range(of: #"^[A-Z0-9 -]*$"#, options: .regularExpression) != nil,
      "Check your postal code.")
    try check(
      country != "IN"
        || postalCode.range(of: #"^[1-9][0-9]{5}$"#, options: .regularExpression) != nil,
      "Enter a 6-digit Indian PIN code.")
    try check(
      country != "US"
        || postalCode.range(of: #"^[0-9]{5}(-[0-9]{4})?$"#, options: .regularExpression) != nil,
      "Enter a 5-digit ZIP code or ZIP+4.")
  }
  var summary: String {
    [city, region, postalCode, countryName(country)].filter { !$0.isEmpty }.joined(separator: ", ")
  }
}
struct AccountSession: Codable {
  var userId: String
  var email: String
  var displayName: String
  var accessToken: String
  var refreshToken: String
  var expiresAt: Double
  var profile: DeliveryProfile?
  var issuer = ""
  func validate() throws {
    try check(
      UUID(uuidString: userId) != nil && validEmail(email)
        && (1...10000).contains(accessToken.count) && (1...10000).contains(refreshToken.count)
        && expiresAt.isFinite && expiresAt > 0, "Invalid saved account.")
    if let profile {
      try check(profile.id == userId, "Invalid account profile.")
      try profile.validate()
    }
  }
}
struct ProductRecommendation: Codable {
  var productId: String
  var reason: String
  var deliveryStatus = "unconfirmed"
}
struct RecommendationResult: Codable {
  var country: String
  var postalCode: String
  var items: [ProductRecommendation]
}
func defaultRoomSpec(_ country: String, _ profile: DeliveryProfile?) -> RoomSpec {
  let selected =
    profile.flatMap { ["IN", "US"].contains($0.country) ? $0.country : nil } ?? country
  var spec = RoomSpec(country: selected)
  spec.postal = profile?.country == selected ? profile!.postalCode : ""
  return spec
}
func countryRecommendations(_ catalog: [Product], _ country: String) -> [ProductRecommendation] {
  catalog.filter { $0.country == country }.map {
    ProductRecommendation(productId: $0.id, reason: "Country catalog · delivery unconfirmed")
  }
}
