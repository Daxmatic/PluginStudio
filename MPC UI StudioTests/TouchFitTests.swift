//
//  TouchFitTests.swift
//  MPC UI StudioTests
//
//  Switch segments laid out like the SDK kit, small controls enlarged inside their component,
//  and pictures redrawn at their widget's size.
//

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MPC_UI_Studio

@Suite("Touch fit")
struct TouchFitTests {

    @Test("Segments in a 278 x 107 slot match the SDK kit", arguments: [
        (2, [15.0, 143.0], 120.0),
        (3, [15.0, 100.0, 185.0], 77.0),
        (4, [15.0, 79.0, 143.0, 207.0], 56.0)
    ])
    func segmentsMatchKit(count: Int, xs: [Double], width: Double) throws {
        let rects = try #require(TouchFit.segmentRects(count: count, in: CGSize(width: 278, height: 107), below: 44))
        #expect(rects.map { Double($0.minX) } == xs)
        #expect(rects.allSatisfy { $0.width == width && $0.minY == 44 && $0.height == 56 })
    }

    @Test("Too many segments for the width are left alone")
    func tooNarrow() {
        #expect(TouchFit.segmentRects(count: 4, in: CGSize(width: 150, height: 107), below: 44) == nil)
    }

    @Test("A switch with 40 px segments is laid out again, with its caption and pictures")
    func switchRelaidOut() throws {
        var root = try JSONParser.parse(Data(Self.skin.utf8))
        let art = try #require(Self.png(width: 122, height: 40))
        let result = TouchFit.apply(to: &root, instanceSizes: ["radio2": CGSize(width: 278, height: 107)]) { path in
            path.hasPrefix("seg2") ? art : nil
        }
        #expect(result.report.switches == 1)
        #expect(result.report.pictures == 2)

        let entries = try #require(root.value(at: Self.definitionEntries)?.arrayValue)
        let bounds = entries.map { $0["bounds"]?["bounds"]?.stringValue }
        #expect(bounds[1] == "15 8 248 34")                 // the name stays
        #expect(bounds[2] == "15 44 120 56")
        #expect(bounds[3] == "143 44 120 56")
        #expect(bounds[4] == "158 52 90 40")                // the caption follows segment 1, centred
        #expect(entries[2]["componentData"]?["data"]?["onImage"]?.stringValue == "seg2_on-120x56.png")
        let made = try #require(result.assets["seg2_on-120x56.png"])
        #expect(TouchFit.pixelSize(of: made) == CGSize(width: 120, height: 56))
    }

    @Test("A switch that already meets the rules is not touched")
    func goodSwitchUntouched() throws {
        let good = Self.skin.replacingOccurrences(of: "15 54 122 40", with: "15 44 120 56")
            .replacingOccurrences(of: "141 54 122 40", with: "143 44 120 56")
        var root = try JSONParser.parse(Data(good.utf8))
        let art = try #require(Self.png(width: 120, height: 56))
        let result = TouchFit.apply(to: &root, instanceSizes: ["radio2": CGSize(width: 278, height: 107)]) { _ in art }
        #expect(result.report.total == 0)
        #expect(result.assets.isEmpty)
    }

    @Test("A Regular image is redrawn to its bounds; a film strip is not")
    func imageMatchesBounds() throws {
        let json = """
        {"pageData": {"componentDefinitions": {"localComponentDefinitions": []}, "tabs": [{"componentDefinition": {"componentsData": [
          {"bounds": {"bounds": "0 0 278 60"}, "componentData": {"type": "Image", "name": "field", "data": {"imageType": "Regular", "image": "studio/field-162.png"}}},
          {"bounds": {"bounds": "0 0 64 64"}, "componentData": {"type": "Image", "name": "strip", "data": {"imageType": "FilmStrip", "image": "strip.png"}}}
        ]}}]}}
        """
        var root = try JSONParser.parse(Data(json.utf8))
        let field = try #require(Self.png(width: 162, height: 64))
        let result = TouchFit.apply(to: &root, instanceSizes: [:]) { $0 == "strip.png" ? Self.png(width: 64, height: 6400) : field }
        #expect(result.report.pictures == 1)
        let made = try #require(result.assets["studio/field-162-278x60.png"])
        #expect(TouchFit.pixelSize(of: made) == CGSize(width: 278, height: 60))
    }

    @Test("A page button picture that is too large shrinks evenly")
    func pageButtonShrinks() throws {
        let json = """
        {"pageData": {"tabs": [{"componentDefinition": {"componentsData": [
          {"bounds": {"bounds": "0 0 100 60"}, "componentData": {"type": "Button", "name": "b", "data": {"onImage": "big.png", "offImage": "big.png"}}}
        ]}}]}}
        """
        var root = try JSONParser.parse(Data(json.utf8))
        let big = try #require(Self.png(width: 200, height: 80))
        let result = TouchFit.apply(to: &root, instanceSizes: [:]) { _ in big }
        let made = try #require(result.assets["big-100x40.png"])
        #expect(TouchFit.pixelSize(of: made) == CGSize(width: 100, height: 40))
    }

    @Test("Nine-slice keeps an icon in the corner at its size")
    func nineSliceKeepsIcon() throws {
        // 60 x 20, plain grey, with a 6 px white square near the right edge.
        let source = try #require(Self.png(width: 60, height: 20) { ctx in
            ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 48, y: 7, width: 6, height: 6))
        })
        let wide = try #require(TouchFit.nineSlice(source, to: CGSize(width: 120, height: 20)))
        let pixels = try #require(Self.whiteColumns(wide))
        #expect(pixels == 6)
    }

    @Test("The design checks report a picture that doesn't match its widget")
    @MainActor
    func linterReportsPictureSize() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "touchfit-lint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try #require(Self.png(width: 162, height: 64)).write(to: folder.appending(path: "field.png"))
        try #require(Self.png(width: 100, height: 40)).write(to: folder.appending(path: "ok.png"))
        let json = """
        {"pageData": {"tabs": [{"tabName": "A", "componentDefinition": {"componentsData": [
          {"bounds": {"bounds": "10 10 278 60"}, "componentData": {"type": "Image", "name": "field", "data": {"imageType": "Regular", "image": "field.png"}}},
          {"bounds": {"bounds": "10 100 100 40"}, "componentData": {"type": "Image", "name": "fine", "data": {"imageType": "Regular", "image": "ok.png"}}},
          {"bounds": {"bounds": "10 200 120 60"}, "componentData": {"type": "Button", "name": "small art", "data": {"onImage": "ok.png", "offImage": "ok.png"}}}
        ]}}]}}
        """
        let tab = try #require(SkinScene.tabs(from: try JSONParser.parse(Data(json.utf8))).first)
        let pictureIssues = SkinLinter.lint(tab: tab, folder: folder).filter { $0.message.contains("its picture") }
        #expect(pictureIssues.count == 1)
        #expect(pictureIssues.first?.message.contains("“field” is 278 × 60 px") == true)
    }

    @Test("New picture names replace an earlier size suffix")
    func sizedNames() {
        #expect(TouchFit.sizedName("studio/a-162.png", CGSize(width: 278, height: 60)) == "studio/a-162-278x60.png")
        #expect(TouchFit.sizedName("seg2_on-120x56.png", CGSize(width: 77, height: 56)) == "seg2_on-77x56.png")
    }

    // MARK: Fixtures

    static let definitionEntries: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions"),
                                              .index(0), .key("value"), .key("componentsData")]

    static let skin = """
    {"pageData": {"componentDefinitions": {"localComponentDefinitions": [{"key": "radio2", "value": {"componentsData": [
      {"bounds": {"bounds": "0 0 278 107", "whenVisible": "WhenFocussed"}, "componentData": {"type": "Focus", "name": "focus", "data": {}}},
      {"bounds": {"bounds": "15 8 248 34"}, "componentData": {"type": "Label", "name": "name", "data": {}}},
      {"bounds": {"bounds": "15 54 122 40"}, "componentData": {"type": "Button", "name": "seg 0", "data": {"onImage": "seg2_on.png", "offImage": "seg2_on.png", "numButtonsInGroup": 2}}},
      {"bounds": {"bounds": "141 54 122 40"}, "componentData": {"type": "Button", "name": "seg 1", "data": {"onImage": "seg2_on.png", "offImage": "seg2_on.png", "numButtonsInGroup": 2}}},
      {"bounds": {"bounds": "157 54 90 40"}, "componentData": {"type": "Label", "name": "caption 1", "data": {}}}
    ]}}]}, "tabs": []}}
    """

    static func png(width: Int, height: Int, draw: ((CGContext) -> Void)? = nil) -> Data? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0.3, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw?(ctx)
        guard let image = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// How many columns of the middle row are white.
    static func whiteColumns(_ png: Data) -> Int? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let row = h / 2
        return (0..<w).filter { bytes[(row * w + $0) * 4] > 240 }.count
    }
}
