import Flutter
import Foundation

// Pocket does not embed CompanionWidget or declare NSSupportsLiveActivities.
final class IOSLiveActivity {
  static let shared = IOSLiveActivity()

  private init() {}
  func prepare() {}
  func attach(channel: FlutterMethodChannel) {}
  func completeApproval(requestId: String) {}
  func status(fresh: Bool = false) -> [String: Any] { ["supported": false, "allowed": false, "settings": false] }
  func live(_ args: [String: Any]) {}
  static func tap(_ url: URL) -> [AnyHashable: Any]? { nil }
}
