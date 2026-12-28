//
//  StageReadability.swift
//  MPC UI Studio
//
//  "Can I read it on stage?"  The SDK only asks for 22 px text and 4.5:1 contrast, which is
//  fine on a desk and too little in a dark room at arm's length.  These are the studio's own,
//  stricter, adjustable limits for the MPC's touch screen: 30 px and 7:1 by default.
//

import CoreGraphics
import Foundation

nonisolated struct StageReadability: Equatable, Sendable {
    var minTextPixels: Double = 30
    var minContrast: Double = 7

    static let standard = StageReadability()
    static let textRange: ClosedRange<Double> = 22...48
    static let contrastChoices: [Double] = [4.5, 7]

    private static let textKey = "stageMinTextPixels"
    private static let contrastKey = "stageMinContrast"

    /// The saved setting, or the defaults.
    static func load(from defaults: UserDefaults = .standard) -> StageReadability {
        var value = StageReadability()
        if defaults.object(forKey: textKey) != nil { value.minTextPixels = defaults.double(forKey: textKey) }
        if defaults.object(forKey: contrastKey) != nil { value.minContrast = defaults.double(forKey: contrastKey) }
        value.minTextPixels = min(max(value.minTextPixels, textRange.lowerBound), textRange.upperBound)
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(minTextPixels, forKey: Self.textKey)
        defaults.set(minContrast, forKey: Self.contrastKey)
    }
}

// MARK: - Fixing

nonisolated enum StageFix {

    /// New label size and box for text that is too small. The box grows with the text (width by the
    /// same ratio, height to fit a line) but never past `limit`, usually the Q-Link row.
    static func grownBox(_ rect: CGRect, from oldHeight: Double, to newHeight: Double, limit: CGRect?) -> CGRect {
        guard oldHeight > 0, newHeight > oldHeight else { return rect }
        let ratio = CGFloat(newHeight / oldHeight)
        var result = rect
        result.size.width = rect.width * ratio
        result.size.height = max(rect.height, CGFloat(newHeight) * 1.25)
        if let limit {
            // Keep inside the row: shrink the growth rather than overflow it.
            if result.maxX > limit.maxX { result.size.width = max(rect.width, limit.maxX - rect.minX) }
            if result.maxY > limit.maxY { result.origin.y = max(limit.minY, limit.maxY - result.height) }
        }
        return result
    }
}
