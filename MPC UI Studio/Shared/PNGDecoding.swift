//
//  PNGDecoding.swift
//  MPC UI Studio
//
//  The one place a picture file or its bytes become a CGImage.
//

import CoreGraphics
import Foundation
import ImageIO

nonisolated extension CGImage {

    /// The first image in the file at `url`, or nil if it is missing or not a picture.
    static func decoded(at url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// The first image in `data`, or nil if it is not a picture.
    static func decoded(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
