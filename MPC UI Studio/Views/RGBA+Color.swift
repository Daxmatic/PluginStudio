//
//  RGBA+Color.swift
//  MPC UI Studio
//
//  A theme colour as a SwiftUI colour (sRGB, like the artwork it is drawn into).
//

import SwiftUI

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
}
