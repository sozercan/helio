import SwiftUI
import UIKit

struct ProminentSearchTab: UIViewRepresentable {
  func makeUIView(context: Context) -> FinderView {
    FinderView()
  }

  func updateUIView(_ uiView: FinderView, context: Context) {
    uiView.apply()
  }

  final class FinderView: UIView {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      apply()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      apply()
    }

    func apply() {
      guard #available(iOS 27.0, *), let root = window?.rootViewController,
            let tabBar = Self.tabBarController(in: root),
            let search = tabBar.tabs.first(where: { $0 is UISearchTab }),
            tabBar.prominentTabIdentifier != search.identifier
      else { return }
      tabBar.prominentTabIdentifier = search.identifier
    }

    static func tabBarController(in controller: UIViewController) -> UITabBarController? {
      if let tabBar = controller as? UITabBarController {
        return tabBar
      }
      for child in controller.children {
        if let found = tabBarController(in: child) {
          return found
        }
      }
      return nil
    }
  }
}
