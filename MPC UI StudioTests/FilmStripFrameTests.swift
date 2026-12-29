import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import MPC_UI_Studio

@MainActor
struct FilmStripFrameTests {

    /// A solid-colour strip `frames` frames tall (plus `extra` spare rows), as PNG data.
    private func strip(width: Int = 20, frameHeight: Int = 10, frames: Int, extra: Int = 0) throws -> Data {
        let image = try #require(AssetRenderer.render(width: width, height: frameHeight * frames + extra) { ctx in
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: frameHeight * frames + extra))
        })
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test func aStripThatDoesNotDivideIsStillResampledFrameByFrame() throws {
        // 8 frames of 10 px plus 3 spare rows: cut into equal frames, spare rows dropped.
        let data = try strip(frames: 8, extra: 3)
        let scaled = try #require(ComponentScaling.resample(data, by: 0.5, frames: 8))
        let image = try #require(CGImage.decoded(scaled))
        #expect(image.width == 10)
        #expect(image.height == 5 * 8)
    }

    @Test func aDividingStripKeepsItsFrameHeight() throws {
        let scaled = try #require(ComponentScaling.resample(try strip(frames: 8), by: 0.5, frames: 8))
        #expect(try #require(CGImage.decoded(scaled)).height == 40)
    }

    @Test func moreFramesThanRowsIsRefused() throws {
        #expect(ComponentScaling.resample(try strip(frameHeight: 1, frames: 4), by: 1, frames: 9) == nil)
    }

    @Test func theLinterWarnsWhenTheFrameCountDoesNotDivideTheStrip() throws {
        let project = try TestSkins.makeProject()
        let skin = try SkinDocument.open(project)
        let knob = try #require(skin.currentTab?.nodes.first { $0.type == "Knob" && $0.data["filmStrip"] != nil })
        let frames = try #require(knob.data["numFrames"]?.intValue)
        let path = try #require(knob.data["filmStrip"]?.stringValue)
        let height = Int(try #require(TouchFit.pixelSize(at: project.appending(path: path))).height)

        func warnings() throws -> [LintIssue] {
            SkinLinter.lint(tab: try #require(skin.currentTab), folder: project, stage: .standard)
                .filter { $0.message.contains("does not divide") }
        }
        #expect(height % frames == 0)
        #expect(try warnings().isEmpty)

        // One frame too many in the file's own count: the strip no longer divides.
        let wrong = frames + 1
        try #require(height % wrong != 0)
        skin.setData("numFrames", .int(wrong), on: knob)
        let found = try warnings()
        #expect(found.count == 1)
        #expect(found.first?.severity == .warning)
    }
}
