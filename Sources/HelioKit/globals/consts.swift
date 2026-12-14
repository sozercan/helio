import Foundation
import Lottie
import SwiftUI
import UIKit

let spring = Animation.interpolatingSpring(stiffness: 300, damping: 30, initialVelocity: 0)
let draggingAnimation = Animation.interpolatingSpring(stiffness: 1000, damping: 75, initialVelocity: 0)

@MainActor
func motionAware(_ animation: Animation) -> Animation {
  UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.2) : animation
}

let collapsedPresentation = PresentationDetent.height(75)
let redditApiSettingsUrl = URL(string: "https://old.reddit.com/prefs/apps")!
let compactModeThumbSize: CGFloat = 75
let colorLottieKeypath = AnimationKeypath(keypath: "**.Color")
let emptyColorLottieKeypath = AnimationKeypath(keypath: "**.EmptyKeyPath")
let savedKeyword = "helioSaved"
let forYouKeyword = "helioForYou"
let discoverKeyword = "helioDiscover"
let feedsAndSuch = ["home", forYouKeyword, savedKeyword, "all", "popular", discoverKeyword]
let IMAGES_FORMATS = [".gif", ".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tiff", ".svg", ".ico", ".heic", ".heif"]
let VIDEOS_FORMATS = [".mov", ".mp4", ".avi", ".mkv", ".flv", ".wmv", ".mpg", ".mpeg", ".webm"]

func getSafeArea() -> UIEdgeInsets {
  let keyWindow = UIApplication
    .shared
    .connectedScenes
    .compactMap { ($0 as? UIWindowScene)?.keyWindow }
    .first
  return (keyWindow?.safeAreaInsets) ?? UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
}
