import XCTest

final class DwellioUITests: XCTestCase {
  @MainActor func testLocalRoomJourney() throws {
    let app = XCUIApplication()
    app.launch()
    let newRoom = app.buttons["Enter room size"]
    XCTAssertTrue(newRoom.waitForExistence(timeout: 10))
    newRoom.tap()
    let save = app.buttons["Save room"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    save.tap()
    let suggest = app.buttons["Suggest layout"]
    XCTAssertTrue(suggest.waitForExistence(timeout: 5))
    suggest.tap()
    XCTAssertTrue(
      app.staticTexts["Recorded item prices · shipping and unpriced pieces excluded"]
        .waitForExistence(timeout: 5))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Native iOS room editor"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.buttons["Version history"].tap()
    XCTAssertTrue(
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Original brief")).firstMatch
        .waitForExistence(timeout: 5))
    app.buttons["Done"].tap()
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["My room"].waitForExistence(timeout: 10))
  }
}
