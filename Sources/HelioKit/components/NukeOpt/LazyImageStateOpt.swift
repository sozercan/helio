import Foundation
import Nuke
import SwiftUI

@MainActor
public protocol LazyImageStateOpt {
  var result: Result<ImageResponse, Error>? { get }

  var imageContainer: ImageContainer? { get }
}

public extension LazyImageStateOpt {
  var error: Error? {
    if case let .failure(error) = result {
      return error
    }
    return nil
  }

  var image: Image? {
    imageContainer.map { Image(uiImage: $0.image) }
  }
}
