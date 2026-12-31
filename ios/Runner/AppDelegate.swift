import Flutter
import ImageIO
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import VisionKit

@main @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, VNDocumentCameraViewControllerDelegate, UIDocumentPickerDelegate {
  // Scanning and saving are tracked separately so one flow never answers the other.
  private var scanCallback: FlutterResult?
  private var saveCallback: FlutterResult?
  private let expiryReminder = ExpiryReminder()

  override func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    UNUserNotificationCenter.current().delegate = expiryReminder
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// With the UIScene life cycle the engine is created by the scene, so plugins and the
  /// app's method channel are registered here rather than from `window`.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    engineBridge.pluginRegistry.registrar(forPlugin: "ScanAndOpenExpiryReminder")?
      .addSceneDelegate(expiryReminder)
    let channel = FlutterMethodChannel(name: "app.scanandopen/platform", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    expiryReminder.onTap = { channel.invokeMethod("renewalReminderTapped", arguments: nil) }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "scanDocument":
        guard VNDocumentCameraViewController.isSupported else { result(FlutterError(code: "UNAVAILABLE", message: "Document camera unavailable", details: nil)); return }
        guard self.scanCallback == nil else { result(FlutterError(code: "BUSY", message: "A scan is already in progress", details: nil)); return }
        guard let presenter = self.topViewController() else { result(FlutterError(code: "UNAVAILABLE", message: "No window", details: nil)); return }
        self.scanCallback = result
        let scanner = VNDocumentCameraViewController(); scanner.delegate = self; presenter.present(scanner, animated: true)
      case "saveAs":
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else { result(FlutterError(code: "ARG", message: nil, details: nil)); return }
        guard self.saveCallback == nil else { result(FlutterError(code: "BUSY", message: "A save is already in progress", details: nil)); return }
        guard let presenter = self.topViewController() else { result(FlutterError(code: "UNAVAILABLE", message: "No window", details: nil)); return }
        self.saveCallback = result
        let picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true); picker.delegate = self; presenter.present(picker, animated: true)
      case "convertHeifToJpeg":
        guard let path = call.arguments as? String else {
          result(FlutterError(code: "ARG", message: nil, details: nil))
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            let jpeg = try Self.convertHeifToJpeg(URL(fileURLWithPath: path))
            DispatchQueue.main.async { result(jpeg.path) }
          } catch {
            let failure = error as NSError
            let code = failure.domain == NSCocoaErrorDomain &&
              failure.code == NSFileWriteOutOfSpaceError ? "IMAGE_STORAGE_FULL" : "IMAGE"
            DispatchQueue.main.async {
              result(FlutterError(code: code, message: nil, details: nil))
            }
          }
        }
      case "consumeSharedImages": result(self.consumeShared())
      case "getProvisioningExpiration":
        result(Self.installedExpiration?.timeIntervalSince1970)
      case "getExpiryReminderEnabled":
        Task { result(await self.expiryReminder.isEnabled()) }
      case "setExpiryReminder":
        guard let args = call.arguments as? [String: Any], let enabled = args["enabled"] as? Bool,
              let title = args["title"] as? String, let body = args["body"] as? String else {
          result(FlutterError(code: "ARG", message: nil, details: nil))
          return
        }
        Task {
          do {
            result(try await self.expiryReminder.configure(enabled: enabled, title: title, body: body))
          } catch {
            result(FlutterError(code: "REMINDER", message: nil, details: nil))
          }
        }
      case "checkExpiryReminder":
        result(self.expiryReminder.takeTap())
        Task { try? await self.expiryReminder.refresh() }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  static var installedExpiration: Date? {
    Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
      .flatMap { try? Data(contentsOf: $0) }
      .flatMap { provisioningExpiration(in: $0) }
  }

  /// Reads the local profile for display. iOS still validates the installed app.
  static func provisioningExpiration(in profile: Data) -> Date? {
    let openingTag = Data("<plist".utf8)
    let closingTag = Data("</plist>".utf8)
    guard let start = profile.range(of: openingTag),
          let end = profile.range(of: closingTag, in: start.upperBound..<profile.endIndex),
          let values = try? PropertyListSerialization.propertyList(
            from: profile.subdata(in: start.lowerBound..<end.upperBound), format: nil
          ) as? [String: Any] else {
      return nil
    }
    return values["ExpirationDate"] as? Date
  }

  /// The front-most view controller of the active window scene, for presenting system UI.
  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { controller.dismiss(animated: true); scanCallback?([String]()); scanCallback = nil }
  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { controller.dismiss(animated: true); scanCallback?(FlutterError(code: "SCAN", message: error.localizedDescription, details: nil)); scanCallback = nil }
  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
    let response: Any
    do {
      response = try Self.saveScanPages(
        count: scan.pageCount,
        directory: FileManager.default.temporaryDirectory
      ) { index in
        scan.imageOfPage(at: index).jpegData(compressionQuality: 0.96)
      }
    } catch {
      response = FlutterError(code: "SCAN_SAVE", message: error.localizedDescription, details: nil)
    }
    controller.dismiss(animated: true) {
      let callback = self.scanCallback
      self.scanCallback = nil
      callback?(response)
    }
  }

  static func saveScanPages(count: Int, directory: URL, jpegData: (Int) -> Data?) throws -> [String] {
    var files: [URL] = []
    do {
      for index in 0..<count {
        let url = directory.appendingPathComponent("scan_\(UUID().uuidString).jpg")
        try autoreleasepool {
          guard let data = jpegData(index), !data.isEmpty else {
            throw CocoaError(.fileWriteUnknown)
          }
          try data.write(to: url, options: .atomic)
        }
        files.append(url)
      }
      return files.map(\.path)
    } catch {
      for file in files { try? FileManager.default.removeItem(at: file) }
      throw error
    }
  }

  static func convertHeifToJpeg(_ url: URL) throws -> URL {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int,
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
          ] as CFDictionary) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let data = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
      throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.98] as CFDictionary)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    let target = FileManager.default.temporaryDirectory.appendingPathComponent("heif_\(UUID().uuidString).jpg")
    try (data as Data).write(to: target, options: .atomic)
    return target
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { saveCallback?(false); saveCallback = nil }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { saveCallback?(!urls.isEmpty); saveCallback = nil }

  /// Moves shared images out of the App Group inbox so each share is imported exactly once.
  private func consumeShared() -> [String] {
    let fm = FileManager.default
    guard let root = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.app.scanandopen.shared")?.appendingPathComponent("Inbox") else { return [] }
    let files = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    let incoming = fm.temporaryDirectory.appendingPathComponent("incoming"); try? fm.createDirectory(at: incoming, withIntermediateDirectories: true)
    return files.compactMap { file in
      let target = incoming.appendingPathComponent(file.lastPathComponent)
      try? fm.removeItem(at: target)
      if (try? fm.moveItem(at: file, to: target)) != nil { return target.path }
      try? fm.removeItem(at: file); return nil
    }
  }
}

@MainActor
final class ExpiryReminder: NSObject, UNUserNotificationCenterDelegate, FlutterSceneLifeCycleDelegate {
  private static let identifier = "app.scanandopen.expiry-reminder"
  private let preference = "expiryReminderContent"
  private let scheduledExpiry = "expiryReminderScheduledExpiry"
  private let center = UNUserNotificationCenter.current()
  private let defaults = UserDefaults.standard
  private var pendingTap = false
  private var lastTap: Date?
  var onTap: (() -> Void)?

  func takeTap() -> Bool {
    defer { pendingTap = false }
    return pendingTap
  }

  func isEnabled() async -> Bool {
    guard defaults.dictionary(forKey: preference) != nil else { return false }
    let status = await center.notificationSettings().authorizationStatus
    return status == .authorized || status == .provisional || status == .ephemeral
  }

  func configure(enabled: Bool, title: String, body: String) async throws -> Bool {
    if !enabled {
      defaults.removeObject(forKey: preference)
      defaults.removeObject(forKey: scheduledExpiry)
      clearNotifications()
      return false
    }
    guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
    defaults.set(["title": title, "body": body], forKey: preference)
    do {
      try await refresh()
      return true
    } catch {
      defaults.removeObject(forKey: preference)
      throw error
    }
  }

  static func fireDate(expiration: Date, now: Date) -> Date? {
    let soon = now.addingTimeInterval(2)
    guard expiration > soon else { return nil }
    return max(expiration.addingTimeInterval(-3 * 24 * 60 * 60), soon)
  }

  static func trigger(for fireDate: Date) -> UNCalendarNotificationTrigger {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
    var date = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
    date.calendar = calendar
    date.timeZone = calendar.timeZone
    return UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
  }

  func refresh() async throws {
    guard await isEnabled(),
          let saved = defaults.dictionary(forKey: preference),
          let title = saved["title"] as? String, let body = saved["body"] as? String else { return }
    let now = Date()
    guard let expiration = AppDelegate.installedExpiration,
          let fireDate = Self.fireDate(expiration: expiration, now: now) else {
      clearNotifications()
      return
    }
    let lastScheduled = defaults.object(forKey: scheduledExpiry) as? Date
    // After delivery, opening the app again during the same signing period must
    // not generate another immediate reminder.
    if lastScheduled == expiration && expiration.timeIntervalSince(now) <= 3 * 24 * 60 * 60 {
      return
    }
    if lastScheduled != expiration {
      center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let trigger = Self.trigger(for: fireDate)
    try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
    defaults.set(expiration, forKey: scheduledExpiry)
  }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    if let response = connectionOptions?.notificationResponse {
      handleTap(id: response.notification.request.identifier,
                action: response.actionIdentifier, deliveredAt: response.notification.date)
    }
    return false
  }

  private func handleTap(id: String, action: String, deliveredAt: Date) {
    guard id == Self.identifier, action == UNNotificationDefaultActionIdentifier,
          lastTap != deliveredAt else { return }
    lastTap = deliveredAt
    pendingTap = true
    onTap?()
  }

  private func clearNotifications() {
    center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
      didReceive response: UNNotificationResponse, withCompletionHandler completion: @escaping () -> Void) {
    let identifier = response.notification.request.identifier
    let action = response.actionIdentifier
    let deliveredAt = response.notification.date
    Task { @MainActor in
      handleTap(id: identifier, action: action, deliveredAt: deliveredAt)
      completion()
    }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
      willPresent notification: UNNotification, withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    completion([.banner, .list, .sound])
  }
}
