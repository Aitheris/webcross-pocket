// Remote-only builds never start engine keep-alive services.
final class IOSBackgroundProtection {
  var onChange: (([String: Any]) -> Void)?
  func status() -> [String: Any] { [:] }
  func set(audioEnabled: Bool?, locationEnabled: Bool?) -> [String: Any] { status() }
  func update(engineRunning: Bool? = nil, taskRunning: Bool? = nil, background: Bool? = nil) {}
}
