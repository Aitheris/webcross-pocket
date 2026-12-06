import Flutter
import Foundation

// Pocket does not embed CompanionWidget or declare NSSupportsLiveActivities.
final class IOSLiveActivity {
  static let shared = IOSLiveActivity()
  weak var channel: FlutterMethodChannel?

  private init() {}
  func prepare() {}
  func status() -> [String: Any] { ["supported": false, "allowed": false, "settings": false] }
  func live(_ args: [String: Any]) {}
  static func tap(_ url: URL) -> [AnyHashable: Any]? { nil }
}
