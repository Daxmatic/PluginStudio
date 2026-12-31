//
//  GroupOutline.swift
//  MPC UI Studio
//
//  Colour by group: every card that sits in a Q-Link focus frame gets an outline in the colour of that frame
//  (first frame red, second orange, third yellow, fourth green), so a row or a column of knobs on a controller can
//  be told apart on the MPC's screen. Frames are rows or columns by the page's own Q-Link direction, so the colours
//  follow it.
//
//  The outline is one page-level Focus widget per card, always visible, drawn just behind the card (a covered
//  entry never takes a touch) and kept inside its frame. A card's shared definition cannot carry it, because every
//  use of the card would then get the same colour. Tried on an MPC Live III: an always-visible Focus draws.
//
//  The outlines are derived: `sync` removes the ones that are there and writes them again from the cards as they
//  are, so moving, fitting or deleting a card never leaves an outline behind. They are recognised by name.
//

import CoreGraphics
import Foundation

nonisolated enum GroupOutline {

    struct Settings: Equatable, Sendable {
        /// "AARRGGBB", one per frame, in frame order.
        var colours: [String] = GroupOutline.defaultColours
        var thickness: Double = 3
    }

    static let defaultColours = ["ffe53935", "fffb8c00", "fffdd835", "ff43a047"]
    static let namePrefix = "Row colour "
    /// How far the outline sits outside its card; never beyond the frame.
    static let grow: CGFloat = 2
    static let thicknessRange: ClosedRange<Double> = 1...6

    // MARK: Recognising

    static func isOutline(_ entry: JSON) -> Bool {
        entry["componentData"]?["type"]?.stringValue == "Focus"
            && entry["componentData"]?["name"]?.stringValue?.hasPrefix(namePrefix) == true
    }

    /// The settings the tree already uses (read from the outlines on its pages), or nil when it has none.
    static func detect(in tree: JSON) -> Settings? {
        var found: Settings?
        for tab in tree["pageData"]?["tabs"]?.arrayValue ?? [] {
            for entry in tab["componentDefinition"]?["componentsData"]?.arrayValue ?? [] where isOutline(entry) {
                var settings = found ?? Settings()
                let name = entry["componentData"]?["name"]?.stringValue ?? ""
                let rest = name.dropFirst(namePrefix.count)
                if let n = Int(rest), settings.colours.indices.contains(n - 1),
                   let colour = entry["componentData"]?["data"]?["outlineColour"]?.stringValue {
                    settings.colours[n - 1] = colour
                }
                if let t = entry["componentData"]?["data"]?["outlineThickness"]?.doubleValue { settings.thickness = t }
                found = settings
            }
        }
        return found
    }

    // MARK: Writing

    /// Write the outlines of every page for `settings`, or remove them all when it is nil. Returns whether the tree changed.
    @discardableResult
    static func sync(_ tree: inout JSON, settings: Settings?) -> Bool {
        var changed = false
        let tabCount = tree["pageData"]?["tabs"]?.arrayValue?.count ?? 0
        for index in 0..<tabCount {
            let tabPath: JSONPath = [.key("pageData"), .key("tabs"), .index(index)]
            guard let tab = tree.value(at: tabPath), tab["componentDefinition"]?["componentsData"] != nil else { continue }
            let listPath = tabPath + [.key("componentDefinition"), .key("componentsData")]
            guard let list = tree.value(at: listPath)?.arrayValue else { continue }
            let frames = (tab["qlinkBoundsData"]?.arrayValue ?? []).compactMap { $0.stringValue }.compactMap(RectString.parse)
            let rebuilt = rewritten(list, frames: frames, settings: settings)
            if rebuilt != list {
                tree.setValue(.array(rebuilt), at: listPath)
                changed = true
            }
        }
        return changed
    }

    /// `list` without its outlines, then with the ones its cards ask for, just before the first card.
    static func rewritten(_ list: [JSON], frames: [CGRect], settings: Settings?) -> [JSON] {
        var kept = list.filter { !isOutline($0) }
        guard let settings else { return kept }
        var outlines: [JSON] = []
        // Controls sharing one block of slots (a bank's four buttons) get one outline around them all.
        var boxes: [CGRect] = []
        var byArea: [String: Int] = [:]
        for entry in kept where isCard(entry) {
            guard let rect = absoluteRect(of: entry) else { continue }
            if let area = SlotGrid.area(for: rect) {
                let key = "\(area.columns)|\(area.rows)"
                if let i = byArea[key] { boxes[i] = boxes[i].union(rect); continue }
                byArea[key] = boxes.count
            }
            boxes.append(rect)
        }
        for rect in boxes {
            guard let index = frames.prefix(settings.colours.count).firstIndex(where: { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) })
            else { continue }
            let limit = frames[index].insetBy(dx: 1, dy: 1)
            let colour = settings.colours[index]
            let box = rect.insetBy(dx: -grow, dy: -grow).intersection(limit)
            guard !box.isNull, box.width >= 4, box.height >= 4,
                  let outline = outlineEntry(name: "\(namePrefix)\(index + 1)", bounds: box, colour: colour, thickness: settings.thickness)
            else { continue }
            outlines.append(outline)
        }
        // After the page's pictures (a background), before the first widget, so the cards paint over the outline's inner edge.
        let first = kept.firstIndex { $0["componentData"]?["type"]?.stringValue != "Image" } ?? kept.endIndex
        kept.insert(contentsOf: outlines, at: first)
        return kept
    }

    /// A card is a widget or component the hardware focuses: not a picture, an overlay or one of the focus rings.
    private static func isCard(_ entry: JSON) -> Bool {
        let type = entry["componentData"]?["type"]?.stringValue ?? ""
        return entry["bounds"]?["acceptsHWFocus"]?.stringValue == "Yes" && type != "Image" && type != "Focus"
    }

    private static func absoluteRect(of entry: JSON) -> CGRect? {
        guard (entry["bounds"]?["boundsType"]?.stringValue ?? "Absolute") == "Absolute",
              let text = entry["bounds"]?["bounds"]?.stringValue else { return nil }
        return RectString.parse(text)
    }

    private static func outlineEntry(name: String, bounds: CGRect, colour: String, thickness: Double) -> JSON? {
        let text = """
        {"version": 2,
         "componentData": {"version": 1, "name": "\(name)", "type": "Focus",
           "data": {"version": 1, "backgroundColour": "00000000", "outlineColour": "\(colour)",
                    "backgroundInset": 0.0, "outlineThickness": \(thickness)}},
         "handle remapping": {"version": 1, "map": []},
         "bounds": {"version": 1, "acceptsHWFocus": "No", "showWhenDataModelInvalid": "Show", "whenVisible": "Always",
                    "boundsType": "Absolute", "bounds": "\(RectString.format(bounds))"}}
        """
        return try? JSONParser.parse(Data(text.utf8))
    }
}
