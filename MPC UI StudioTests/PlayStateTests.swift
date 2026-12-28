import Testing
import Foundation
import CoreGraphics
@testable import MPC_UI_Studio

@MainActor
struct PlayStateTests {

    @Test func frameIndexCoversWholeStrip() {
        #expect(PlayState.frameIndex(value: 0, frames: 40) == 0)
        #expect(PlayState.frameIndex(value: 1, frames: 40) == 39)
        #expect(PlayState.frameIndex(value: 0.5, frames: 41) == 20)
        #expect(PlayState.frameIndex(value: 2, frames: 10) == 9)
        #expect(PlayState.frameIndex(value: 0.7, frames: 1) == 0)
    }

    @Test func draggingUpRaisesAndClamps() {
        #expect(PlayState.dragged(from: 0.5, dy: -100) == 1.0)
        #expect(abs(PlayState.dragged(from: 0.5, dy: -50) - 0.75) < 0.0001)
        #expect(PlayState.dragged(from: 0.1, dy: 500) == 0)
        #expect(PlayState.dragged(from: 0.5, dy: -50, fine: true) < 0.57)
    }

    @Test func sliderValueFollowsPoint() {
        let r = CGRect(x: 10, y: 10, width: 100, height: 200)
        #expect(PlayState.sliderValue(point: CGPoint(x: 60, y: 10), in: r, vertical: true) == 1)
        #expect(PlayState.sliderValue(point: CGPoint(x: 60, y: 210), in: r, vertical: true) == 0)
        #expect(abs(PlayState.sliderValue(point: CGPoint(x: 60, y: 100), in: r, vertical: false) - 0.5) < 0.0001)
        #expect(PlayState.sliderValue(point: CGPoint(x: -50, y: 0), in: r, vertical: false) == 0)
    }

    @Test func radioAndToggleButtons() {
        let v = PlayState.pressed(buttonId: 2, group: 4, current: 0)
        #expect(PlayState.selectedSegment(value: v, group: 4) == 2)
        #expect(PlayState.pressed(buttonId: 0, group: 1, current: 0) == 1)
        #expect(PlayState.pressed(buttonId: 0, group: 1, current: 1) == 0)
    }

    @Test func labelsShowChoicesAndUnits() {
        let choice = PluginParameter(index: 0, name: "Wave", kind: .choice, choices: ["Sine", "Saw", "Square"])
        #expect(PlayState.displayText(value: 1, parameter: choice) == "Square")
        let hz = PluginParameter(index: 1, name: "Cutoff", kind: .float, unit: "Hz", minValue: 20, maxValue: 20020)
        #expect(PlayState.displayText(value: 0.5, parameter: hz) == "10020 Hz")
        #expect(PlayState.displayText(value: 0.25, parameter: nil) == "0.25")
    }

    @Test func sharedParameterMovesTogether() {
        let table = ParameterTable()
        let state = PlayState()
        state.set(0.8, for: 3)
        #expect(state.value(for: 3, params: table) == 0.8)
        state.reset()
        #expect(state.value(for: 3, params: table) == PlayState.fallbackValue)
    }

    @Test func defaultsComeFromParameter() {
        let p = PluginParameter(index: 0, name: "Mix", kind: .float, minValue: 0, maxValue: 10, defaultValue: 2.5)
        #expect(PlayState.defaultValue(for: p) == 0.25)
        let c = PluginParameter(index: 1, name: "Mode", kind: .choice, choices: ["A", "B"])
        #expect(PlayState.defaultValue(for: c) == 0)
    }

    @Test func doubleClickOpensTheRightOverlayEvenFromAnInnerWidget() throws {
        for (id, expected) in [("overlay-knob", PlayOverlay.Kind.knob), ("overlay-menu", .menu)] {
            let skin = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-play-\(UUID().uuidString)"))
            let item = try #require(ComponentLibrary.items.first { $0.id == id })
            var options = LibraryOptions()
            options.parameter = 2
            let component = try #require(item.make(.glowOnNight, options))
            skin.addComponent(component)
            let nodes = try #require(skin.currentTab?.nodes)
            let container = try #require(nodes.first { $0.isContainer })
            let inner = try #require(nodes.first { $0.type == "Knob" })
            #expect(PlayState.overlayKind(of: container, in: nodes, tui: skin.tui) == expected)
            #expect(PlayState.overlayKind(of: inner, in: nodes, tui: skin.tui) == expected)
            // The inner knob takes its parameter from the container.
            #expect(PlayState.parameterIndex(of: inner, in: nodes) == 2)
        }
    }

    @Test func plainControlsOpenNoOverlay() throws {
        let skin = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-play-\(UUID().uuidString)"))
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        skin.addComponent(try #require(item.make(.glowOnNight, LibraryOptions())))
        let nodes = try #require(skin.currentTab?.nodes)
        let knob = try #require(nodes.first { $0.type == "Knob" })
        #expect(PlayState.overlayKind(of: knob, in: nodes, tui: skin.tui) == nil)
    }
}
