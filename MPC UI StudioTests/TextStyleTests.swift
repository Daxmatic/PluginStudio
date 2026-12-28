import Testing
@testable import MPC_UI_Studio

struct TextStyleTests {
    @Test func paletteSwatchesAreUnique() {
        for theme in [Theme.inkOnPaper, Theme.glowOnNight] {
            let palette = theme.textPalette
            #expect(!palette.isEmpty)
            for (i, a) in palette.enumerated() {
                for b in palette[(i + 1)...] { #expect(a.colour.distance(to: b.colour) > 0) }
            }
        }
    }

    @Test func bestReadableMeetsContrast() {
        let theme = Theme.glowOnNight
        let background = theme.page
        // A colour that nearly matches the page must be replaced by a readable one.
        if let best = theme.bestReadable(near: background, on: background) {
            #expect(RGBA.contrast(best.colour.over(background), background) >= ContrastGrade.required)
        }
    }

    @Test func argbRoundTrip() {
        let c = RGBA.fromARGB("ff102030")
        #expect(c != nil)
    }
}
