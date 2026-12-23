import SwiftUI
import UIKit

@Observable
final class WindowCover {
  enum Kind { case sheet, viewer }

  @ObservationIgnored weak var nav: Nav?
  private var shown: [UUID: Kind] = [:]

  var isShown: Bool {
    nav?.presentingSheet != nil || !shown.isEmpty
  }

  var showsViewer: Bool {
    shown.values.contains(.viewer)
  }

  var blocksCommands: Bool {
    isShown || presentsSomething
  }

  func add(_ kind: Kind) -> UUID {
    let id = UUID()
    shown[id] = kind
    return id
  }

  func remove(_ id: UUID) {
    shown[id] = nil
  }

  private var presentsSomething: Bool {
    guard Thread.isMainThread else { return false }
    return MainActor.assumeIsolated {
      var presented = nav?.window?.rootViewController?.presentedViewController
      while let controller = presented {
        if !(controller is UISearchController) {
          return true
        }
        presented = controller.presentedViewController
      }
      return false
    }
  }
}

@MainActor
struct CommandWindow {
  private let window: WindowState

  init(_ window: WindowState) {
    self.window = window
  }

  func read<Value>(_ value: (WindowState) -> Value?) -> Value? {
    window.nav.cover.isShown ? nil : value(window)
  }

  func perform(_ command: (WindowState) -> Void) {
    if !window.nav.cover.blocksCommands {
      command(window)
    }
  }

  func action(_ action: (WindowState) -> ScreenAction?) -> ScreenAction? {
    read(action)?.guarded { !window.nav.cover.blocksCommands }
  }
}

private struct WindowCoverModifier: ViewModifier {
  let kind: WindowCover.Kind
  @Environment(\.nav) private var nav
  @State private var registration: UUID?

  func body(content: Content) -> some View {
    content
      .onAppear {
        if registration == nil {
          registration = nav.cover.add(kind)
        }
      }
      .onDisappear {
        if let registration {
          nav.cover.remove(registration)
        }
        registration = nil
      }
  }
}

extension View {
  func coversWindow(_ kind: WindowCover.Kind = .sheet) -> some View {
    modifier(WindowCoverModifier(kind: kind))
  }
}
