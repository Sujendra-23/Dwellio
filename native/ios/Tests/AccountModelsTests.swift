import XCTest

@testable import DwellioCore

final class AccountModelsTests: XCTestCase {
  func profile(_ country: String = "IN", _ postal: String = "560001") -> DeliveryProfile {
    DeliveryProfile(
      id: uid(), displayName: "Test resident", country: country, addressLine1: "12 Example Street",
      city: "Bengaluru", region: "Karnataka", postalCode: postal)
  }
  func testRegionalPostalAndInternationalAddresses() throws {
    try profile().validate()
    try profile("US", "90210-1234").validate()
    try profile("GB", "SW1A 1AA").validate()
    try profile("HK", "").validate()
    XCTAssertThrowsError(try profile("IN", "000000").validate())
    XCTAssertThrowsError(try profile("US", "560001").validate())
    XCTAssertThrowsError(try profile("ZZ", "123").validate())
    var p = profile()
    p.addressLine1 = "line\nnext"
    XCTAssertThrowsError(try p.validate())
  }
  func testCleaningAndRoomDefaults() throws {
    var p = profile()
    p.displayName = "  సుజేంద్ర  "
    p.country = "in"
    p.postalCode = " 560001 "
    p = p.cleaned()
    try p.validate()
    XCTAssertEqual(p.displayName, "సుజేంద్ర")
    XCTAssertEqual(defaultRoomSpec("US", p).country, "IN")
    XCTAssertEqual(defaultRoomSpec("US", p).postal, "560001")
    XCTAssertEqual(defaultRoomSpec("US", profile("CA", "V5K 0A1")).country, "US")
    XCTAssertEqual(defaultRoomSpec("US", profile("CA", "V5K 0A1")).postal, "")
  }
  func testRejectsSecretAndUnsafeAccountConfig() throws {
    XCTAssertThrowsError(
      try AccountConfig(url: "https://example.supabase.co", publishableKey: "sb_secret_private")
        .validated())
    XCTAssertThrowsError(
      try AccountConfig(url: "http://example.com", publishableKey: "sb_publishable_public")
        .validated())
    XCTAssertThrowsError(
      try AccountConfig(
        url: "https://user:pass@example.com", publishableKey: "sb_publishable_public"
      ).validated())
    _ = try AccountConfig(
      url: "https://example.supabase.co", publishableKey: "sb_publishable_public"
    ).validated()
  }
  func testValidationAndProfileWireFormat() throws {
    XCTAssertTrue(validEmail("resident@example.com"))
    XCTAssertFalse(validEmail("invalid"))
    XCTAssertThrowsError(try validatePassword("short"))
    try validatePassword("long unique password")
    let p = profile()
    let data = try JSONEncoder().encode(p)
    XCTAssertEqual(try JSONDecoder().decode(DeliveryProfile.self, from: data), p)
    XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("address_line1"))
  }
}
