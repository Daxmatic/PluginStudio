//
//  RGBA+Color.swift
//  MPC UI Studio
//
//  A theme colour as a SwiftUI colour (sRGB, like the artwork it is drawn into).
//

import SwiftUI

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }

    /// A colour the user picked, converted to sRGB.
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent), a: Double(c.alphaComponent))
    }
}
