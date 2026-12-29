import Foundation
import Testing
@testable import MPC_UI_Studio

struct CustomThemeTests {

    @Test func editingAColourGivesTheThemeItsOwnIdentity() {
        let base = Theme.glowOnNight
        let edited = base.customised(from: base) { $0.panelEdge = RGBA(0xFF0000) }
        #expect(edited.isCustom)
        #expect(edited.id != base.id)
        #expect(edited.panelEdge == RGBA(0xFF0000))
        #expect(edited.name == "Glow on Night (edited)")
    }

    @Test func theSameEditsGiveTheSameIdentity() {
        let base = Theme.inkOnPaper
        let a = base.customised(from: base) { $0.outline = 2 }
        let b = base.customised(from: base) { $0.outline = 2 }
        #expect(a.id == b.id)
        #expect(a.id != base.customised(from: base) { $0.outline = 3 }.id)
    }

    @Test func editingBackToTheOriginalIsTheOriginalAgain() {
        let base = Theme.glowOnNight
        let edited = base.customised(from: base) { $0.outline = 2 }
        let back = edited.customised(from: base) { $0.outline = 1 }
        #expect(back.id == base.id)
        #expect(!back.isCustom)
        #expect(back.name == base.name)
    }

    @Test func aWiderOutlineChangesTheDrawnPicture() throws {
        let thin = Theme.glowOnNight
        let wide = thin.customised(from: thin) { $0.outline = 4 }
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        let a = try #require(item.make(thin, LibraryOptions()))
        let b = try #require(item.make(wide, LibraryOptions()))
        // Same layout, different pictures and different file names.
        #expect(a.assets.keys != b.assets.keys || a.assets.values.map(\.count) != b.assets.values.map(\.count))
    }

    @Test(arguments: [0xE2552B, 0x4FE3C1, 0x111216, 0xFFFFFF, 0x000000, 0x8A6BFF, 0xFF0000])
    func hueSaturationBrightnessRoundTrips(hex: Int) {
        let colour = RGBA(UInt32(hex))
        let value = colour.hsb
        #expect(RGBA(h: value.h, s: value.s, b: value.b).hex == colour.hex)
    }
}
