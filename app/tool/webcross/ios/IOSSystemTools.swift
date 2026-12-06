import UIKit

// The upstream bridge is compiled but never registered by Pocket.
@MainActor
final class IOSSystemTools {
  // Keep the native fixture's file injection seam without requesting photo access.
  struct Picked {
    let session: String
    let file: URL
    let expires: Date
  }
  var picked: [String: Picked] = [:]

  init(actions: IOSPhoneActions, presenter: @escaping () -> UIViewController?) {}
  func stopAsking() {}
  func retire() { picked.removeAll() }
  func run(_ request: IOSPhoneRequest, authorize: () async -> Bool, current: () -> Bool) async -> IOSPhoneOutcome {
    .failure("unsupported")
  }
}
