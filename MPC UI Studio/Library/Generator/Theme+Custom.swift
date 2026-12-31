//
//  Theme+Custom.swift
//  MPC UI Studio
//
//  A theme the user has edited. Generated pictures are named after the theme, so an edited theme gets its
//  own id, derived from its colours: new artwork never overwrites the files a widget already uses.
//

import Foundation

nonisolated extension Theme {

    /// Every colour and the outline width, as one string.
    private var recipe: String {
        [page, panel, panelEdge, track, accent, text, textMuted, capTop, capBottom, capEdge, pointer, shadow]
            .map(\.argbString).joined() + String(format: "%.2f", outline)
    }

    /// True when this theme is one the user edited rather than one of the built-in or style themes.
    var isCustom: Bool { id.hasPrefix("custom-") }

    /// A copy changed by `edit`, named "<base> (edited)" and identified by its colours. Edited back to the
    /// colours it started from, it is the original again, so no stray copy is left behind.
    func customised(from base: Theme, _ edit: (inout Theme) -> Void) -> Theme {
        var copy = self
        edit(&copy)
        copy.id = base.id
        copy.name = base.name
        copy.tagline = base.tagline
        if copy.recipe == base.recipe { return copy }
        // FNV-1a: stable between launches, unlike Hasher.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in copy.recipe.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        copy.id = "custom-" + String(hash, radix: 16)
        copy.name = base.name + " (edited)"
        copy.tagline = "Edited from " + base.name
        return copy
    }
}
