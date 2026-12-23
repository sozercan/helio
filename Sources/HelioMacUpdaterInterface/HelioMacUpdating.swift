import Foundation

@MainActor
@objc(HelioMacUpdating)
public protocol HelioMacUpdating {
  var automaticallyChecksForUpdates: Bool { get set }
  func start() -> Bool
  func checkForUpdates()
  func observeCanCheckForUpdates(_ handler: @escaping (Bool) -> Void)
}
