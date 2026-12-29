//
//  EnvelopeTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Testing
@testable import MPC_UI_Studio

struct EnvelopeTests {

    @Test func libraryEnvelopeBindsFourParametersInARow() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "envelope-adsr" })
        var options = LibraryOptions()
        options.parameter = 10
        let made = try #require(item.make(Theme.glowOnNight, options))
        let entry = try #require(made.entries.first)
        let data = try #require(entry["componentData"]?["data"])
        #expect(entry["componentData"]?["type"]?.stringValue == "Envelope")
        #expect(data["attackHandle"]?.stringValue == "Parameter 10")
        #expect(data["decayHandle"]?.stringValue == "Parameter 11")
        #expect(data["sustainHandle"]?.stringValue == "Parameter 12")
        #expect(data["releaseHandle"]?.stringValue == "Parameter 13")
        #expect(data["envelopeType"]?.stringValue == "ADSR")
    }

    @Test func curveStartsLowEndsLowAndPeaksAtTheTop() {
        let points = EnvelopeShape.adsrPoints(attack: 0.5, decay: 0.5, sustain: 0.25, release: 0.5)
        #expect(points.count == 5)
        #expect(points.first?.y == 1)
        #expect(points[1].y == 0)
        #expect(points[2].y == 0.75)
        #expect(points[3].y == 0.75)
        #expect(points.last?.y == 1)
        #expect(zip(points, points.dropFirst()).allSatisfy { $0.x <= $1.x })
    }

    @Test func curveFillsTheWidgetWidth() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 100)
        let points = EnvelopeShape.adsrPoints(in: rect, values: [0.2, 0.2, 0.5, 0.2], inset: 8)
        #expect(points.first?.x == 8)
        #expect(abs((points.last?.x ?? 0) - 192) < 0.001)
    }
}
