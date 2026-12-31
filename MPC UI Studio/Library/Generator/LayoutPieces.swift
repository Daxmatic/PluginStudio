//
//  LayoutPieces.swift
//  MPC UI Studio
//
//  The pieces that give a page the look of the SDK's desktop window (gui_builder.py): a header bar with the
//  plugin's name, a tab bar that shows which page of a pair you are on (ENGINE A | ENGINE B), and section panels
//  with a title and an accent rule behind a group of controls.
//
//  On the MPC the Q-Link slots fill the page from y 45 down, so the header and tab bar live in the 40 px strip
//  above them, and a section title sits in the gap above its panel. The texts are Labels, so they can be edited
//  and stay sharp; only the shapes are pictures.
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static var layoutItems: [LibraryItem] { [headerBar, tabBar, sectionPanel] }

    /// The strip above the Q-Link slots.
    static let headerHeight: CGFloat = 36

    // MARK: Shared pieces

    private static func picture(_ name: String, path: String, rect: CGRect) -> JSON {
        EntryBuilder.entry(name: name, type: "Image",
                           data: .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                            ("colour", .string("0")), ("image", .string(path))])),
                           rect: rect, parameter: nil, focusable: false)
    }

    /// Fixed text. The SDK draws nothing for a Label whose handle is invalid, so it is bound to parameter 0,
    /// which every plugin has.
    private static func fixedText(_ name: String, _ text: String, rect: CGRect, size: Double, colour: RGBA,
                                  style: String, justification: String = "left verticallyCentred",
                                  textCase: String = "Original") -> JSON {
        let data = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("textStyle", EntryBuilder.textStyle(size: size, colour: colour, style: style,
                                                 justification: justification, textCase: textCase)),
            ("type", .string("Text")), ("handleName", .string("Data")), ("text", .string(text))
        ]))
        return EntryBuilder.entry(name: name, type: "Label", data: data, rect: rect, parameter: 0,
                                  focusable: false, hideWhenInvalid: false)
    }

    /// The accent, or the text colour where the accent is too faint on the page to read (docs/ui-design.md: 4.5:1).
    static func titleColour(_ theme: Theme) -> RGBA {
        RGBA.contrast(theme.accent, theme.page) >= ContrastGrade.required ? theme.accent : theme.text
    }

    // MARK: Header bar

    private static var headerBar: LibraryItem {
        LibraryItem(
            id: "header-bar", title: "Header Bar", subtitle: "The plugin's name in the strip above the Q-Link slots",
            category: .panels, symbol: "rectangle.topthird.inset.filled", bindsParameter: false,
            make: { theme, options in
                let rect = CGRect(x: 0, y: 0, width: MPCScreen.tabArea.width, height: headerHeight)
                guard let png = AssetRenderer.png(AssetRenderer.headerStrip(theme: theme, size: rect.size)) else { return nil }
                let path = "studio/header-\(slug(theme)).png"
                let title = options.title.isEmpty ? "PLUGIN" : options.title
                var entries = [
                    picture("Header", path: path, rect: rect),
                    fixedText("Header title", title, rect: CGRect(x: 23, y: 2, width: 420, height: 32),
                              size: 26, colour: theme.text, style: "Bold", textCase: "Upper Case")
                ]
                if !options.subtitle.isEmpty {
                    entries.append(fixedText("Header subtitle", options.subtitle,
                                             rect: CGRect(x: 983, y: 4, width: 274, height: 28), size: 22,
                                             colour: theme.textMuted, style: "SemiBold",
                                             justification: "right verticallyCentred", textCase: "Upper Case"))
                }
                return GeneratedComponent(assets: [path: png], entries: entries, bounds: rect)
            },
            preview: { theme in
                AssetRenderer.render(width: 320, height: 80) { ctx in
                    if let strip = AssetRenderer.headerStrip(theme: theme, size: CGSize(width: 320, height: 40)) {
                        ctx.setFillColor(theme.page.cgColor)
                        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 80))
                        ctx.draw(strip, in: CGRect(x: 0, y: 40, width: 320, height: 40))
                    }
                    AssetRenderer.drawText(ctx, "NULL-H90", in: CGRect(x: 12, y: 40, width: 200, height: 40), size: 20,
                                           colour: theme.text, leftAligned: true)
                }
            })
    }

    // MARK: Tab bar

    private static let tabSize = CGSize(width: 200, height: 36)

    private static var tabBar: LibraryItem {
        LibraryItem(
            id: "tab-bar", title: "Tab Bar", subtitle: "Shows which page of a pair this is: put it on both, lit on each",
            category: .panels, symbol: "rectangle.split.3x1", bindsParameter: false,
            make: { theme, options in
                let names = options.tabs.isEmpty ? ["A", "B"] : options.tabs
                let lit = min(max(options.litTab, 0), names.count - 1)
                let width = tabSize.width * CGFloat(names.count)
                // Centred in the header strip.
                let rect = CGRect(x: (MPCScreen.tabArea.width - width) / 2, y: 0, width: width, height: tabSize.height)
                guard let png = AssetRenderer.png(AssetRenderer.tabStrip(theme: theme, count: names.count, lit: lit, tab: tabSize))
                else { return nil }
                let path = "studio/tabs-\(slug(theme))-\(names.count)-\(lit).png"
                var entries = [picture("Tab bar", path: path, rect: rect)]
                for (i, name) in names.enumerated() {
                    let tabRect = CGRect(x: rect.minX + CGFloat(i) * tabSize.width, y: rect.minY,
                                         width: tabSize.width, height: tabSize.height - 4)
                    entries.append(fixedText("Tab \(i + 1)", name, rect: tabRect, size: 22,
                                             colour: i == lit ? theme.text : theme.textMuted, style: i == lit ? "Bold" : "SemiBold",
                                             justification: "horizontallyCentred verticallyCentred", textCase: "Upper Case"))
                }
                return GeneratedComponent(assets: [path: png], entries: entries, bounds: rect)
            },
            preview: { theme in
                AssetRenderer.render(width: 320, height: 80) { ctx in
                    ctx.setFillColor(theme.page.cgColor)
                    ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 80))
                    let tab = CGSize(width: 150, height: 40)
                    if let strip = AssetRenderer.tabStrip(theme: theme, count: 2, lit: 0, tab: tab) {
                        ctx.draw(strip, in: CGRect(x: 10, y: 20, width: 300, height: 40))
                    }
                    for (i, name) in ["ENGINE A", "ENGINE B"].enumerated() {
                        AssetRenderer.drawText(ctx, name, in: CGRect(x: 10 + CGFloat(i) * 150, y: 22, width: 150, height: 36),
                                               size: 16, colour: i == 0 ? theme.text : theme.textMuted)
                    }
                }
            })
    }

    // MARK: Section panel

    /// Behind one block of 2 × 2 slots, with a margin of 6: the block nearest to `point`.
    static func sectionPanelRect(near point: CGPoint) -> CGRect {
        let column = point.x < MPCScreen.tabArea.midX ? 0 : 2
        let row = point.y < MPCScreen.tabArea.midY ? 0 : 2
        let slot = SlotGrid.slotSize
        let width = QLinks.slotX[column + 1] + slot.width - QLinks.slotX[column]
        let height = QLinks.slotY[row + 1] + slot.height - QLinks.slotY[row]
        return CGRect(x: QLinks.slotX[column] - 6, y: QLinks.slotY[row] - 6, width: width + 12, height: height + 12)
    }

    private static var sectionPanel: LibraryItem {
        LibraryItem(
            id: "section-panel", title: "Section Panel",
            subtitle: "A titled panel with an accent rule behind a group of controls",
            category: .panels, symbol: "rectangle.inset.topleft.filled", bindsParameter: false,
            make: { theme, options in
                let rect = sectionPanelRect(near: options.origin)
                let size = rect.size
                guard let png = AssetRenderer.png(AssetRenderer.sectionPanel(theme: theme, size: size)) else { return nil }
                let path = "studio/section-\(slug(theme))-\(Int(size.width))x\(Int(size.height)).png"
                var entries = [picture("Section panel", path: path, rect: rect)]
                // The title sits in the gap above the panel, so it never covers a control.
                if !options.title.isEmpty {
                    entries.append(fixedText("Section title", options.title,
                                             rect: CGRect(x: rect.minX + 8, y: rect.minY - 30, width: rect.width - 16, height: 28),
                                             size: 22, colour: titleColour(theme), style: "SemiBold", textCase: "Upper Case"))
                }
                return GeneratedComponent(assets: [path: png], entries: entries, bounds: rect)
            },
            preview: { theme in
                AssetRenderer.render(width: 300, height: 180) { ctx in
                    ctx.setFillColor(theme.page.cgColor)
                    ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 180))
                    AssetRenderer.drawText(ctx, "TIME / PITCH", in: CGRect(x: 14, y: 140, width: 260, height: 34), size: 18,
                                           colour: titleColour(theme), weight: "HelveticaNeue-Medium", leftAligned: true)
                    if let panel = AssetRenderer.sectionPanel(theme: theme, size: CGSize(width: 280, height: 130)) {
                        ctx.draw(panel, in: CGRect(x: 10, y: 8, width: 280, height: 130))
                    }
                }
            })
    }
}

// MARK: - Artwork

nonisolated extension AssetRenderer {

    /// The header strip: the panel colour with a hairline along its bottom edge.
    static func headerStrip(theme: Theme, size: CGSize) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            ctx.setFillColor(theme.panel.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.setFillColor(theme.panelEdge.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 2))
        }
    }

    /// `count` tabs side by side; tab `lit` is filled and underlined in the accent, the others are left clear.
    static func tabStrip(theme: Theme, count: Int, lit: Int, tab: CGSize) -> CGImage? {
        render(width: Int(tab.width) * count, height: Int(tab.height)) { ctx in
            // Image y runs up: the underline is at the bottom of the tab.
            let litRect = CGRect(x: CGFloat(lit) * tab.width + 6, y: 4, width: tab.width - 12, height: tab.height - 6)
            ctx.addPath(uniformRounded(litRect, 6))
            ctx.setFillColor(theme.panel.mixed(with: theme.accent, 0.12).cgColor)
            ctx.fillPath()
            ctx.setFillColor(theme.accent.cgColor)
            ctx.fill(CGRect(x: litRect.minX + 10, y: 4, width: litRect.width - 20, height: 4))
            // A faint divider between the tabs that are not lit.
            ctx.setFillColor(theme.panelEdge.cgColor)
            for i in 1..<max(count, 1) where i != lit && i != lit + 1 {
                ctx.fill(CGRect(x: CGFloat(i) * tab.width - 1, y: 12, width: 2, height: tab.height - 22))
            }
        }
    }

    /// A flat panel with a hairline edge and an accent rule along its top.
    static func sectionPanel(theme: Theme, size: CGSize) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let path = uniformRounded(rect, 10)
            ctx.addPath(path)
            ctx.setFillColor(theme.panel.cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(theme.panelEdge.cgColor)
            ctx.setLineWidth(1.5 * theme.outline)
            ctx.strokePath()
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setFillColor(theme.accent.withAlpha(0.85).cgColor)
            ctx.fill(CGRect(x: rect.minX, y: rect.maxY - 3, width: rect.width, height: 3))
            ctx.restoreGState()
        }
    }
}
