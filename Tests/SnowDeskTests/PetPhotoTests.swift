import XCTest
import AppKit
@testable import SnowDesk

final class PetPhotoTests: XCTestCase {
    private var fixtures: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
    }

    func testCutoutIsSmallerAndCornersAreClear() async throws {
        let photo = fixtures.appendingPathComponent("orange-tabby.png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(photo as CFURL, nil))
        let original = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let cut = try await PetPhoto.cutout(from: photo)
        XCTAssertLessThan(cut.width * cut.height, original.width * original.height)
        let corners = try XCTUnwrap(pixels(cut))
        let w = cut.width
        let h = cut.height
        for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
            XCTAssertEqual(corners[(y * w + x) * 4 + 3], 0, "corner \(x),\(y)")
        }
    }

    func testAnalyzeOrangeTabby() async throws {
        let look = try await PetPhoto.analyze(imageURL: fixtures.appendingPathComponent("orange-tabby.png"))
        XCTAssertGreaterThan(look.base.r, look.base.g)
        XCTAssertGreaterThan(look.base.r, look.base.b)
        XCTAssertGreaterThan(look.base.r, 0.45)
        XCTAssertTrue(look.pattern == .tabby || look.pattern == .bicolor, "\(look.pattern)")
    }

    func testRecolorKeepsAlphaAndPaintsBase() {
        let sprite = solid(width: 4, height: 4, r: 255, g: 0, b: 0, a: 180)
        let look = PetLook(
            species: "cat",
            base: RGB(r: 0.2, g: 0.4, b: 0.8),
            secondary: RGB(r: 0.1, g: 0.1, b: 0.1),
            belly: RGB(r: 0.9, g: 0.9, b: 0.85),
            eyes: RGB(r: 0.4, g: 0.6, b: 0.3),
            pattern: .solid,
            patternStrength: 0,
            confidence: 1
        )
        let roles = [RGB(r: 1, g: 0, b: 0): "base"]
        let painted = PetPhoto.recolor(sprite: sprite, look: look, templateRoles: roles)
        let before = pixels(sprite)!
        let after = pixels(painted)!
        XCTAssertEqual(after[3], before[3])
        let alpha = Double(after[3]) / 255
        XCTAssertEqual(after[0], UInt8((0.2 * alpha * 255).rounded()))
        XCTAssertEqual(after[1], UInt8((0.4 * alpha * 255).rounded()))
        XCTAssertEqual(after[2], UInt8((0.8 * alpha * 255).rounded()))
    }
}

private func solid(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8, a: UInt8) -> CGImage {
    var data = [UInt8](repeating: 0, count: width * height * 4)
    let af = Double(a) / 255
    for i in 0..<(width * height) {
        data[i * 4] = UInt8(Double(r) * af)
        data[i * 4 + 1] = UInt8(Double(g) * af)
        data[i * 4 + 2] = UInt8(Double(b) * af)
        data[i * 4 + 3] = a
    }
    let space = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    return ctx.makeImage()!
}

private func pixels(_ image: CGImage) -> [UInt8]? {
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(
        data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return data
}
