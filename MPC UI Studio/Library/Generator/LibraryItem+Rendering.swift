//
//  LibraryItem+Rendering.swift
//  MPC UI Studio
//
//  Drawing a library item takes tens of milliseconds (every frame of a knob strip), so it always runs off
//  the main actor. These are the one place that does that, for inserting, swapping and card thumbnails.
//

import CoreGraphics

extension LibraryItem {

    /// The item's component in `theme`, scaled (artwork included) to fit `target` when one is given.
    @concurrent
    func render(_ theme: Theme, _ options: LibraryOptions,
                fittedInto target: CGRect? = nil, within container: CGRect? = nil) async -> GeneratedComponent? {
        guard let made = make(theme, options) else { return nil }
        guard let target else { return made }
        return ComponentScaling.fitted(made, into: target, within: container)
    }

    /// The library card's thumbnail in `theme`.
    @concurrent
    func renderPreview(_ theme: Theme) async -> CGImage? {
        preview(theme)
    }
}
