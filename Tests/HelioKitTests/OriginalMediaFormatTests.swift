import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import HelioKit

struct OriginalMediaFormatTests {
  private func makeAnimatedGIF() throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    for shade: UInt8 in [40, 200] {
      var pixels: [UInt8] = [shade, shade, shade, 255]
      let context = try #require(CGContext(
        data: &pixels,
        width: 1,
        height: 1,
        bitsPerComponent: 8,
        bytesPerRow: 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
      ))
      let image = try #require(context.makeImage())
      let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary
      CGImageDestinationAddImage(destination, image, frameProps)
    }
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  private func makePNG() throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    var pixels: [UInt8] = [255, 0, 0, 128]
    let context = try #require(CGContext(
      data: &pixels,
      width: 1,
      height: 1,
      bitsPerComponent: 8,
      bytesPerRow: 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    ))
    let image = try #require(context.makeImage())
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @Test func preservesAnimatedGIFTypeAndExtensionWhenSharing() throws {
    let gifData = try makeAnimatedGIF()
    let sourceURL = try #require(URL(string: "https://i.redd.it/example.gif"))
    #expect(OriginalMediaFormat.detectedUTType(for: gifData, fallbackURL: sourceURL) == .gif)
    #expect(OriginalMediaFormat.fileExtension(for: gifData, fallbackURL: sourceURL) == "gif")

    let fileURL = try #require(writeTemporaryShareFile(data: gifData, sourceURL: sourceURL))
    defer { try? FileManager.default.removeItem(at: fileURL) }
    #expect(fileURL.pathExtension == "gif")
    let written = try Data(contentsOf: fileURL)
    #expect(written == gifData)
    let source = try #require(CGImageSourceCreateWithData(written as CFData, nil))
    #expect(CGImageSourceGetCount(source) == 2)
  }

  @Test func preservesPNGTypeAndAlphaBytesWhenSharing() throws {
    let pngData = try makePNG()
    let sourceURL = try #require(URL(string: "https://i.redd.it/example.png"))
    #expect(OriginalMediaFormat.detectedUTType(for: pngData, fallbackURL: sourceURL) == .png)
    let fileURL = try #require(writeTemporaryShareFile(data: pngData, sourceURL: sourceURL))
    defer { try? FileManager.default.removeItem(at: fileURL) }
    #expect(fileURL.pathExtension == "png")
    #expect(try Data(contentsOf: fileURL) == pngData)
  }
}
