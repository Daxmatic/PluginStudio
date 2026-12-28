import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import MPC_UI_Studio

@MainActor
struct ComponentScalingTests {

    private func knob(size: Int, frames: Int = 8) throws -> GeneratedComponent {
        var options = LibraryOptions()
        options.parameter = 0; options.frames = frames; options.knobSize = size
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        return try #require(item.make(.glowOnNight, options))
    }

    private func dimensions(_ data: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }

    @Test func fittingShrinksBoundsAndArtworkTogether() throws {
        let big = try knob(size: 160)
        let target = CGRect(x: 100, y: 50, width: 80, height: 80)
        let small = ComponentScaling.fitted(big, into: target)

        // Bounds fit the target and stay centred on it.
        #expect(small.bounds.width <= 80.5 && small.bounds.height <= 80.5)
        #expect(abs(small.bounds.midX - target.midX) < 0.5 && abs(small.bounds.midY - target.midY) < 0.5)

        // The film strip was resampled to match, frame by frame, under a new name.
        let oldPath = try #require(big.assets.keys.first)
        let newPath = try #require(small.assets.keys.first)
        #expect(newPath != oldPath && newPath.contains("@"))
        let (oldW, oldH) = try dimensions(try #require(big.assets[oldPath]))
        let (newW, newH) = try dimensions(try #require(small.assets[newPath]))
        #expect(newW == oldW / 2)
        #expect(newH % 8 == 0 && newH == oldH / 2)
        // Every entry now points at the renamed file.
        let paths = small.entries.flatMap { ComponentCapture.imagePaths(in: $0) }
        #expect(paths.contains(newPath) && !paths.contains(oldPath))
        // The original component is untouched.
        #expect(big.assets[oldPath] != nil)
    }

    @Test func aMatchingSizeIsOnlyMovedNotResampled() throws {
        let part = try knob(size: 96)
        let moved = ComponentScaling.fitted(part, into: CGRect(x: 300, y: 300, width: part.bounds.width, height: part.bounds.height))
        #expect(Set(moved.assets.keys) == Set(part.assets.keys))
        #expect(abs(moved.bounds.minX - 300) < 0.5)
    }

    @Test func enlargingIsCappedAndSharedDefinitionsAreLeftAlone() throws {
        let part = try knob(size: 64)
        let huge = ComponentScaling.fitted(part, into: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        #expect(huge.bounds.width <= part.bounds.width * ComponentScaling.maxFactor + 0.5)

        var shared = part
        shared.definitions = [.object(JSONObject(pairs: [("key", .string("x")), ("value", .object(JSONObject(pairs: [])))]))]
        #expect(ComponentScaling.canScale(shared) == false)
        #expect(ComponentScaling.fitted(shared, into: CGRect(x: 0, y: 0, width: 10, height: 10)).bounds == shared.bounds)
    }

    @Test func theRowBoundaryCapsTheSizeAndPullsTheComponentBackInside() throws {
        let part = try knob(size: 160)
        let row = CGRect(x: 20, y: 100, width: 600, height: 100)       // only 100 high
        // Asks for 160 square, centred near the row's left edge: too big and poking out.
        let result = ComponentScaling.fitted(part, into: CGRect(x: 0, y: 90, width: 160, height: 160),
                                             within: row, padding: 8)
        let inner = row.insetBy(dx: 8, dy: 8)
        #expect(result.bounds.height <= inner.height + 0.5)
        #expect(result.bounds.minX >= inner.minX - 0.5 && result.bounds.minY >= inner.minY - 0.5)
        #expect(result.bounds.maxX <= inner.maxX + 0.5 && result.bounds.maxY <= inner.maxY + 0.5)
        // Entries moved with it.
        let entry = try #require(result.entries.compactMap { ComponentCapture.boundsRect(of: $0) }.first)
        #expect(abs(entry.minX - result.bounds.minX) < 1 && abs(entry.minY - result.bounds.minY) < 1)
    }

    @Test func scalingAWidgetOnTheCanvasKeepsItsBindingAndStaysInItsRow() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-scale-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        let made = try knob(size: 160)
        let placed = ComponentScaling.scaled(made, by: 1, centredOn: CGPoint(x: 180, y: 180), resampleArtwork: false)
        try AssetWriter.write(placed.assets, into: folder)
        skin.addComponent(placed)

        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        let node = try #require(skin.currentTab?.nodes.first { $0.type == "Knob" })
        #expect(model.canScale(node))
        model.scale(node, toFit: CGRect(x: 0, y: 0, width: 80, height: 80), within: nil)

        let after = try #require(skin.currentTab?.nodes.first { $0.type == "Knob" })
        #expect(after.rect.width <= 80.5 && after.rect.width < node.rect.width)
        #expect(after.handle == node.handle)
        #expect(skin.currentTab?.nodes.count == 1)
        // New artwork exists on disk next to the original.
        let paths = ComponentCapture.imagePaths(in: after.data)
        #expect(!paths.isEmpty)
        for path in paths { #expect(FileManager.default.fileExists(atPath: folder.appending(path: path).path)) }
    }

    // MARK: Groups

    @Test func groupPlanKeepsTheGroupInsideItsRow() {
        let union = CGRect(x: 40, y: 110, width: 400, height: 80)
        let row = CGRect(x: 20, y: 100, width: 600, height: 100)
        // Asking for 200 %: capped by the row height (84 of 80 → 1.05), then kept inside.
        let plan = ComponentScaling.groupPlan(union: union, requested: 2, container: row, padding: 8)
        #expect(plan.factor <= 1.06 && plan.factor > 1)
        #expect(plan.union.minX >= 28 - 0.01 && plan.union.maxX <= 612 + 0.01)
        #expect(plan.union.minY >= 108 - 0.01 && plan.union.maxY <= 192 + 0.01)
        // Without a row it just scales about the centre.
        let free = ComponentScaling.groupPlan(union: union, requested: 0.5)
        #expect(free.factor == 0.5 && free.union.midX == union.midX && free.shift == .zero)
        // A tiny change is treated as none, so artwork is not resampled for a 0.5 % difference.
        #expect(ComponentScaling.groupPlan(union: union, requested: 1.005).factor == 1)
    }

    @Test func scalingAGroupKeepsRelativeLayoutBindingsAndIsOneUndoStep() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-group-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        for x in [100.0, 300.0] {
            let placed = ComponentScaling.scaled(try knob(size: 128), by: 1, centredOn: CGPoint(x: x + 64, y: 200), resampleArtwork: false)
            try AssetWriter.write(placed.assets, into: folder)
            skin.addComponent(placed)
        }
        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        let before = try #require(skin.currentTab?.nodes.filter { $0.type == "Knob" })
        #expect(before.count == 2)
        let gap = before[1].rect.midX - before[0].rect.midX

        let done = model.scaleGroup(before, by: 0.5)
        #expect(done == 2)
        let after = try #require(skin.currentTab?.nodes.filter { $0.type == "Knob" })
        #expect(after.count == 2)
        #expect(abs(after[0].rect.width - before[0].rect.width / 2) < 1)
        #expect(abs((after[1].rect.midX - after[0].rect.midX) - gap / 2) < 1)            // spacing scaled too
        let centreBefore = before.map(\.rect).reduce(before[0].rect) { $0.union($1) }
        let centreAfter = after.map(\.rect).reduce(after[0].rect) { $0.union($1) }
        #expect(abs(centreBefore.midX - centreAfter.midX) < 1 && abs(centreBefore.midY - centreAfter.midY) < 1)
        #expect(after.map(\.handle) == before.map(\.handle))

        skin.undo()
        let restored = try #require(skin.currentTab?.nodes.filter { $0.type == "Knob" })
        #expect(restored.map(\.rect) == before.map(\.rect))                              // one step undoes it all
    }
}
