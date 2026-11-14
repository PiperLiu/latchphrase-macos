import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Latchphrase

final class MediaSecurityTests: XCTestCase {
  @MainActor
  func testPreviewDecodesOnlyOneBoundedRaster() throws {
    let data = NSMutableData()
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 2, nil))
    for width in [5000, 32] {
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: width, height: 2, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      let image = try XCTUnwrap(context.makeImage())
      CGImageDestinationAddImage(destination, image, nil)
    }
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    let preview = try XCTUnwrap(ImagePreview(data: data as Data).boundedImage)
    XCTAssertEqual(preview.representations.count, 1)
    XCTAssertLessThanOrEqual(preview.size.width, 4096)
    XCTAssertLessThanOrEqual(preview.representations[0].pixelsWide, 4096)
  }

  @MainActor
  func testPreviewRejectsMalformedImageBytes() {
    XCTAssertNil(ImagePreview(data: Data("not an image".utf8)).boundedImage)
  }
}
