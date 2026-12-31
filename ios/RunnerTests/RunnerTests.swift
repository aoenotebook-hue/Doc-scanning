import ImageIO
import UserNotifications
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  @MainActor
  func testExpiryReminderFiresBeforeExpirationAndNeverAfterward() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400
    XCTAssertEqual(ExpiryReminder.fireDate(expiration: now + 7 * day, now: now), now + 4 * day)
    XCTAssertEqual(ExpiryReminder.fireDate(expiration: now + day, now: now), now + 2)
    XCTAssertNil(ExpiryReminder.fireDate(expiration: now - day, now: now))
  }

  @MainActor
  func testExpiryReminderCalendarTriggerResolvesItsDate() throws {
    let expected = Date().addingTimeInterval(86_400)
    let actual = try XCTUnwrap(ExpiryReminder.trigger(for: expected).nextTriggerDate())
    XCTAssertEqual(actual.timeIntervalSince(expected), 0, accuracy: 1)
  }

  func testProvisioningExpirationReadsOnlyTheEmbeddedPlistDate() throws {
    let expiration = Date(timeIntervalSince1970: 1_800_000_000)
    let plist = try PropertyListSerialization.data(
      fromPropertyList: ["ExpirationDate": expiration], format: .xml, options: 0
    )
    let profile = Data([0x30, 0x82]) + plist + Data([0xFF, 0x00])
    XCTAssertEqual(AppDelegate.provisioningExpiration(in: profile), expiration)
    XCTAssertNil(AppDelegate.provisioningExpiration(in: Data("<plist>".utf8)))
  }

  func testHeifConversionPreservesSourceAndResolution() throws {
    let directory = try temporaryDirectory()
    // Synthetic 128 × 128 HEIC encoded by macOS ImageIO.
    let data = try XCTUnwrap(Data(base64Encoded: "AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAABhW1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAAAjaWluZgAAAAAAAQAAABVpbmZlAgAAAAABAABodmMxAAAAAOVpcHJwAAAAxGlwY28AAAATY29scm5jbHgAAgACAAaAAAAADGNsbGkAywBAAAAAFGlzcGUAAAAAAAAAgAAAAIAAAAAJaXJvdAAAAAAQcGl4aQAAAAADCAgIAAAAcGh2Y0MBA3AAAACwAAAAAAAe8AD8/fj4AAALA6AAAQAXQAEMAf//A3AAAAMAsAAAAwAAAwAecCShAAEAIkIBAQNwAAADALAAAAMAAAMAHqAUICBwj4h7kWVTcCAgYAiiAAEACUQBwGFyyEBTJAAAABlpcG1hAAAAAAAAAAEAAQaBAgMFhoQAAAAeaWxvYwAAAABEAAABAAEAAAABAAABuQAAAD4AAAABbWRhdAAAAAAAAABOAAAAOigBr5C9OaBGxX/9MbvfJV//ykfjP7Z8zFJf/9p6V/+w8P/51HQ+bcX85zaz9CKxYiR3eRQKr163nI8="))
    let source = directory.appendingPathComponent("source.heic")
    try data.write(to: source)

    let jpeg = try AppDelegate.convertHeifToJpeg(source)
    defer { try? FileManager.default.removeItem(at: jpeg) }
    let imageSource = try XCTUnwrap(CGImageSourceCreateWithURL(jpeg as CFURL, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
    XCTAssertEqual(CGImageSourceGetType(imageSource) as String?, "public.jpeg")
    XCTAssertEqual(image.width, 128)
    XCTAssertEqual(image.height, 128)
    XCTAssertEqual(try Data(contentsOf: source), data)
  }

  func testScanPageFailureRemovesEarlierPages() throws {
    let directory = try temporaryDirectory()
    XCTAssertThrowsError(try AppDelegate.saveScanPages(count: 3, directory: directory) { index in
      index == 1 ? nil : Data([UInt8(index)])
    })
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
  }

  func testSuccessfulScanPreservesPageOrder() throws {
    let directory = try temporaryDirectory()
    let paths = try AppDelegate.saveScanPages(count: 3, directory: directory) { index in
      Data([UInt8(index)])
    }
    let pages = try paths.map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
    XCTAssertEqual(pages, [Data([0]), Data([1]), Data([2])])
  }

  private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory
  }
}
