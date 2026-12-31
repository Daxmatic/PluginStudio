//
//  SkinLinter.swift
//  MPC UI Studio
//
//  Design checks that run live while you edit: the SDK's touch-size, text-size
//  and contrast rules (docs/ui-design.md), geometry limits, and the studio's
//  own rule that radio-button captions are at most three characters.
//

import CoreGraphics
import Foundation

struct LintIssue: Identifiable {
    enum Severity: Int, Comparable {
        case info, warning, error
        static func < (l: Severity, r: Severity) -> Bool { l.rawValue < r.rawValue }
    }

    let id = UUID()
    let severity: Severity
    let message: String
    let fix: String?
    /// Node to select when the issue is clicked.
    let nodeID: String?
    /// A card whose parts break the card rules; the Checks panel offers to lay such cards out again.
    var isCardLayout = false
}

enum SkinLinter {
    /// Widgets the SDK documents as "less tested" in the firmware (docs/ui-reference.md section 6),
    /// plus the Envelope, whose key set is subtle. Checked widgets never fail like this; one of these
    /// that the MPC cannot read makes it reject the whole TUI.json, so every page stays black and
    /// nothing responds.
    static let unconfirmedWidgets: Set<String> = [
        "Envelope", "EnvelopeOverlay", "XYPad", "Meter", "Plotter", "HaloDisplay", "Indicator", "Path",
        "ComboBox", "Separator", "NumericOverlay", "TextEditOverlay"
    ]

    static let minTouch: CGFloat = 48
    static let minTextHeight: Double = 22

    /// Desktop text is read on a monitor: 12 pt, which is 16 px on screen (docs/desktop-gui.md §2).
    static let minDesktopTextPixels: Double = 16

    static func lint(tab: SkinTab, folder: URL, file: SkinFileKind = .touch, stage: StageReadability = .standard,
                     params: ParameterTable = ParameterTable()) -> [LintIssue] {
        var issues: [LintIssue] = []
        let leaves = tab.nodes.filter { !$0.isContainer }
        let page = argb(tab.backgroundColour)
        let desktop = file.isDesktop
        let area = tab.canvas
        let pictures = LabelBackdrop.Loader(folder: folder)

        for node in leaves {
            let r = node.rect
            // Touch size rules only apply to the MPC's screen; the mouse needs no 48 px targets.
            let isTouch = !desktop && ["Knob", "Slider", "Button"].contains(node.type)

            if isTouch, node.whenVisible != "WhenFocussed", min(r.width, r.height) < minTouch {
                issues.append(LintIssue(
                    severity: .warning,
                    message: "“\(node.name)” is \(Int(r.width)) × \(Int(r.height)) px; touch controls need at least \(Int(minTouch)) px (64 preferred).",
                    fix: "Enlarge it, or leave an 8 px gap around a larger hit area.", nodeID: node.id))
            }

            if node.type == "Label", let height = node.data["textStyle"]?["font"]?["height"]?.doubleValue {
                if desktop {
                    // Design pixels × the window scale = pixels on screen.
                    let onScreen = height * tab.scale
                    if onScreen < minDesktopTextPixels {
                        let needed = Int((minDesktopTextPixels / tab.scale).rounded(.up))
                        issues.append(LintIssue(
                            severity: .warning,
                            message: "“\(node.name)” text is \(Int(onScreen)) px on screen; desktop text should be at least \(Int(minDesktopTextPixels)) px (12 pt).",
                            fix: "Raise the font height to \(needed) or more at scale \(tab.scale.formatted()).", nodeID: node.id))
                    }
                } else if height < stage.minTextPixels {
                    let belowSDK = height < minTextHeight
                    issues.append(LintIssue(
                        severity: .warning,
                        message: belowSDK
                            ? "“\(node.name)” text is \(Int(height)) px; the SDK asks for at least \(Int(minTextHeight)) px, and your stage minimum is \(Int(stage.minTextPixels)) px."
                            : "“\(node.name)” text is \(Int(height)) px; below your stage minimum of \(Int(stage.minTextPixels)) px, hard to read from a distance.",
                        fix: "Raise the font height to \(Int(stage.minTextPixels)) or more (Fix stage readability does it for you).", nodeID: node.id))
                }
            }

            if node.type == "Label", let page, let text = argb(node.data["textStyle"]?["colour"]?.stringValue), text.a > 0.01 {
                // Judged against what is painted under the label (a card, a segment), not the bare page.
                let behind = LabelBackdrop.colour(behind: node, in: tab.nodes, page: page, image: pictures.image)
                let ratio = RGBA.contrast(text.over(behind), behind)
                // Desktop text only needs the standard 4.5:1; the touch screen is read on stage.
                let required = desktop ? 4.5 : max(4.5, stage.minContrast)
                if ratio < required {
                    issues.append(LintIssue(
                        severity: .warning,
                        message: String(format: "“%@” has %.1f:1 contrast against what is behind it; %@ needs %.1f:1.", node.name, ratio,
                                        desktop ? "text" : "stage text", required),
                        fix: "Use a lighter or darker text colour.", nodeID: node.id))
                }
            }

            if r.minX < 0 || r.minY < 0 || r.maxX > area.maxX || r.maxY > area.maxY, node.depth == 0, node.type != "Image" {
                issues.append(LintIssue(severity: .warning,
                                        message: "“\(node.name)” extends past the \(Int(area.width)) × \(Int(area.height)) \(desktop ? "layout" : "tab").",
                                        fix: desktop ? "Move it inside the layout, or raise initialSize." : "Move it inside the tab area.", nodeID: node.id))
            }

            if unconfirmedWidgets.contains(node.type) {
                issues.append(LintIssue(
                    severity: .warning,
                    message: "“\(node.name)” is a \(node.type), which the SDK lists as less tested. If the MPC cannot read it, it rejects the whole TUI.json: every page stays black and nothing responds.",
                    fix: "Remove it (Checks panel, Remove unconfirmed widgets) or install and test this page first.", nodeID: node.id))
            }

            // Bounds: a widget with no area draws and reacts to nothing, and an image wholly off the
            // tab can never be seen.
            if r.width < 1 || r.height < 1 {
                issues.append(LintIssue(severity: .error, message: "“\(node.name)” has no size (\(Int(r.width)) × \(Int(r.height)) px).",
                                        fix: "Give it a width and height of at least 1 px (Fix all does it).", nodeID: node.id))
            } else if node.depth == 0, node.type == "Image", !r.intersects(area) {
                issues.append(LintIssue(severity: .warning, message: "Image “\(node.name)” is completely outside the \(Int(area.width)) × \(Int(area.height)) area, so it is never seen.",
                                        fix: "Move it onto the tab (Fix all does it).", nodeID: node.id))
            }

            // A binding to a parameter the plugin does not have controls nothing (out of range).
            if !params.isEmpty, let handle = node.handle, let index = ParameterTable.parameterIndex(of: handle),
               params.parameter(at: index) == nil {
                issues.append(LintIssue(severity: .error,
                                        message: "“\(node.name)” is bound to Parameter \(index), but the plugin only has \(params.parameters.count) parameters.",
                                        fix: "Bind it to an existing parameter in the inspector.", nodeID: node.id))
            }

            if isTouch, node.depth == 0, r.maxX > MPCScreen.qlinkSidebarX, r.minX < MPCScreen.qlinkSidebarX + 100 {
                issues.append(LintIssue(severity: .info,
                                        message: "“\(node.name)” overlaps the area the hardware Q-Link sidebar can cover (x ≥ \(Int(MPCScreen.qlinkSidebarX))).",
                                        fix: "Keep key controls to the left, or define qlinkBoundsData.", nodeID: node.id))
            }
        }

        if !desktop { issues += slotIssues(tab) }
        issues += radioIssues(leaves)
        if !desktop { issues += cardIssues(tab) }
        issues += missingImages(leaves, folder: folder)
        issues += filmStripIssues(leaves, folder: folder)
        if !desktop { issues += pictureSizeIssues(leaves, folder: folder) }
        return issues.sorted { $0.severity > $1.severity }
    }

    // MARK: Slots

    /// Everything on the grid should lie inside the slots it covers (one slot, or a block of them), and that
    /// block inside one Q-Link focus group, so the MPC's focus frame surrounds the whole control.
    // MARK: Cards

    /// The parts of each top-level card (shared component) on the page, with the card.
    private static func cards(in tab: SkinTab) -> [(card: SceneNode, parts: [SceneNode])] {
        var result: [(card: SceneNode, parts: [SceneNode])] = []
        var current: Int?    // the card the following deeper nodes belong to
        for node in tab.nodes {
            if node.depth == 0 {
                current = nil
                if node.isContainer, !node.isImported {
                    result.append((node, []))
                    current = result.count - 1
                }
            } else if let current, !node.isContainer {
                result[current].parts.append(node)
            }
        }
        return result
    }

    /// The SDK's preview checks (preview_ui.py), applied inside each card: a part reaching outside its card, and two
    /// controls for different parameters on top of each other (more than 12 px each way; two views of one
    /// parameter, a knob and its value, may overlap on purpose).
    private static func cardProblems(_ card: SceneNode, _ parts: [SceneNode]) -> [(node: SceneNode, message: String)] {
        let visible = parts.filter { $0.whenVisible != "WhenFocussed" && $0.type != "Focus" && $0.rect.width >= 1 && $0.rect.height >= 1 }
        var found: [(node: SceneNode, message: String)] = []
        for part in visible {
            let out = CardLayout.overhang(of: part.rect, outside: card.rect)
            if out > 1 {
                found.append((part, "“\(part.name)” reaches \(Int(out.rounded())) px outside its card “\(card.name)”."))
            }
        }
        let controls = visible.filter { $0.handle != nil && ["Knob", "Slider", "Button"].contains($0.type) }
        for (n, a) in controls.enumerated() {
            for b in controls[(n + 1)...] where a.handle != b.handle {
                let overlap = a.rect.intersection(b.rect)
                if !overlap.isNull, overlap.width > 12, overlap.height > 12 {
                    found.append((a, "“\(a.name)” and “\(b.name)” in “\(card.name)” are for different parameters and overlap (\(Int(overlap.width)) × \(Int(overlap.height)) px)."))
                }
            }
        }
        return found
    }

    private static func cardIssues(_ tab: SkinTab) -> [LintIssue] {
        var issues: [LintIssue] = []
        var seen = Set<String>()
        for (card, parts) in cards(in: tab) {
            // One design is checked once: every use of it has the same parts.
            guard !seen.contains(card.type) else { continue }
            let problems = cardProblems(card, parts)
            guard !problems.isEmpty else { continue }
            seen.insert(card.type)
            for problem in problems {
                issues.append(LintIssue(severity: .warning, message: problem.message,
                                        fix: "Lay out cards by the SDK rules (in Checks) keeps every part 4 px inside its card.",
                                        nodeID: problem.node.id, isCardLayout: true))
            }
        }
        return issues
    }

    /// One use of each card design on the page whose parts break the card rules.
    static func cardsBreakingLayout(in tab: SkinTab) -> [SceneNode] {
        var seen = Set<String>()
        return cards(in: tab).compactMap { card, parts in
            guard !seen.contains(card.type), !cardProblems(card, parts).isEmpty else { return nil }
            seen.insert(card.type)
            return card
        }
    }

    private static func slotIssues(_ tab: SkinTab) -> [LintIssue] {
        guard SlotGrid.usesGrid(groups: tab.qlinkBounds) else { return [] }
        var issues: [LintIssue] = []
        for node in tab.nodes where SlotGrid.applies(to: node) {
            guard let slots = SlotGrid.area(for: node.rect) else { continue }
            let limit = SlotGrid.limit(for: node.rect, groups: tab.qlinkBounds) ?? slots.rect
            let where_ = limit != slots.rect ? "its focus frame" : slots.isSingle ? "its slot" : "its \(slots.sizeText) slot area"
            let out = SlotGrid.overhang(of: node.rect, in: limit)
            if out > SlotGrid.tolerance {
                issues.append(LintIssue(severity: .warning,
                                        message: "“\(node.name)” sticks out of \(where_) by \(Int(out.rounded())) px.",
                                        fix: "Fix all brings it inside, or use Fit component to slot.", nodeID: node.id))
            }
            if !SlotGrid.fitsOneGroup(slots, groups: tab.qlinkBounds) {
                issues.append(LintIssue(severity: .warning,
                                        message: "“\(node.name)” covers \(slots.sizeText) slots across two Q-Link focus groups, so the focus frame shows only part of it.",
                                        fix: slots.rows.count > 1
                                            ? "Make it one slot tall, or switch this page's Q-Link groups to columns."
                                            : "Make it one slot wide, or switch this page's Q-Link groups to rows.",
                                        nodeID: node.id))
            }
        }
        return issues
    }

    // MARK: Radio rule

    /// Radio groups are Buttons with numButtonsInGroup > 1.  Their captions are drawn
    /// into the button images or laid over them as Labels; either way each caption
    /// must be at most three characters, and a caption placed over a button blocks taps.
    private static func radioIssues(_ nodes: [SceneNode]) -> [LintIssue] {
        let radios = nodes.filter { $0.type == "Button" && ($0.data["numButtonsInGroup"]?.intValue ?? 1) > 1 }
        guard !radios.isEmpty else { return [] }
        var issues: [LintIssue] = []

        for label in nodes where label.type == "Label" && label.data["type"]?.stringValue == "Text" {
            guard let over = radios.first(where: { $0.rect.intersects(label.rect) && indexOf(label, in: nodes) > indexOf($0, in: nodes) }) else { continue }
            let text = label.data["text"]?.stringValue ?? ""
            if RadioLabelRule.displayLength(text) > RadioLabelRule.maxLength {
                let short = RadioLabelRule.abbreviate(text)
                issues.append(LintIssue(
                    severity: .error,
                    message: "Radio caption “\(text)” is \(text.count) characters; radio buttons allow at most \(RadioLabelRule.maxLength).",
                    fix: short.map { "Shorten it to “\($0)”." } ?? "No clear 3-character form exists — use a knob with a menu overlay instead.",
                    nodeID: label.id))
            }
            issues.append(LintIssue(
                severity: .warning,
                message: "“\(label.name)” sits over the radio button “\(over.name)” and makes part of it dead to touch.",
                fix: "Move the caption before the button, or draw it into the button images.", nodeID: label.id))
        }
        return issues
    }

    /// Radio captions longer than the three-character rule that have a clear short form.
    static func radioCaptionFixes(_ nodes: [SceneNode]) -> [(node: SceneNode, text: String)] {
        let radios = nodes.filter { $0.type == "Button" && ($0.data["numButtonsInGroup"]?.intValue ?? 1) > 1 }
        guard !radios.isEmpty else { return [] }
        return nodes.compactMap { label in
            guard label.type == "Label", label.data["type"]?.stringValue == "Text",
                  radios.contains(where: { $0.rect.intersects(label.rect) && indexOf(label, in: nodes) > indexOf($0, in: nodes) }),
                  let text = label.data["text"]?.stringValue, RadioLabelRule.displayLength(text) > RadioLabelRule.maxLength,
                  let short = RadioLabelRule.abbreviate(text) else { return nil }
            return (label, short)
        }
    }

    private static func indexOf(_ node: SceneNode, in nodes: [SceneNode]) -> Int { nodes.firstIndex(where: { $0.id == node.id }) ?? 0 }

    /// An image path that does not resolve draws nothing on the MPC, with no error.
    private static func missingImages(_ nodes: [SceneNode], folder: URL) -> [LintIssue] {
        let keys = ["filmStrip", "onImage", "offImage", "thumbImage", "revealedImage", "foregroundImage", "backgroundImage", "image"]
        var issues: [LintIssue] = []
        for node in nodes {
            for key in keys {
                guard let path = node.data[key]?.stringValue, !path.isEmpty else { continue }
                if !FileManager.default.fileExists(atPath: folder.appending(path: path).path) {
                    issues.append(LintIssue(severity: .error, message: "“\(node.name)” points at \(path), which does not exist.",
                                            fix: "Pick an existing image or restore the file.", nodeID: node.id))
                }
            }
        }
        return issues
    }

    /// A film strip whose height is not a whole number of frames shows a sliver of the next frame (or cuts the last one),
    /// so the knob flickers at one end. Typical cause: the frame count in the file says 127 but the strip holds 128.
    private static func filmStripIssues(_ nodes: [SceneNode], folder: URL) -> [LintIssue] {
        var issues: [LintIssue] = []
        var reported = Set<String>()
        for node in nodes {
            guard let path = node.data["filmStrip"]?.stringValue, !path.isEmpty,
                  let frames = node.data["numFrames"]?.intValue, frames > 1,
                  let size = TouchFit.pixelSize(at: folder.appending(path: path)),
                  Int(size.height) % frames != 0 else { continue }
            let id = "\(node.sharedDefinition ?? node.id)|\(path)"
            guard reported.insert(id).inserted else { continue }
            issues.append(LintIssue(
                severity: .warning,
                message: "“\(node.name)” says \(frames) frames, but its strip \(path) is \(Int(size.height)) px tall, which does not divide by \(frames). The knob can show part of a neighbouring frame.",
                fix: "Set the frame count to the number of frames in the picture, or redraw the strip.", nodeID: node.id))
        }
        return issues
    }

    /// The MPC draws pictures at their own size, not scaled to the widget: a Regular image of another size
    /// looks cut off or out of place, and a button picture larger than its button is cut off (docs/ui-reference.md;
    /// the SDK validator warns about both). A film strip's frames are stretched, so those are fine.
    private static func pictureSizeIssues(_ nodes: [SceneNode], folder: URL) -> [LintIssue] {
        var issues: [LintIssue] = []
        var sizes: [String: CGSize?] = [:]
        var reported = Set<String>()        // a shared component's picture is reported once, not once per use
        for node in nodes where node.boundsKind == "Absolute" {
            let keys: [String]
            if node.type == "Button" {
                keys = ["onImage", "offImage"]
            } else if node.type == "Image", node.data["imageType"]?.stringValue != "FilmStrip" {
                keys = ["image"]
            } else { continue }
            let r = node.rect
            for key in keys {
                guard let path = node.data[key]?.stringValue, !path.isEmpty, path != "hit_area.png" else { continue }
                if sizes[path] == nil { sizes[path] = TouchFit.pixelSize(at: folder.appending(path: path)) }
                guard let size = sizes[path] ?? nil else { continue }
                let wrong = node.type == "Image"
                    ? abs(size.width - r.width) > 1 || abs(size.height - r.height) > 1
                    : size.width - r.width > 1 || size.height - r.height > 1
                let id = "\(node.sharedDefinition ?? node.id)|\(node.name)|\(path)"
                guard wrong, !reported.contains(id) else { continue }
                reported.insert(id)
                issues.append(LintIssue(
                    severity: .warning,
                    message: "“\(node.name)” is \(Int(r.width)) × \(Int(r.height)) px, but its picture \(path) is \(Int(size.width)) × \(Int(size.height)) px. The MPC draws it at its own size, so it looks cut off or out of place.",
                    fix: "Fix all redraws the picture at the widget's size.", nodeID: node.id))
            }
        }
        return issues
    }

    /// A colour from an ARGB hex string; "0" and empty mean "no colour" here, so they are skipped rather than read as clear.
    private static func argb(_ hex: String?) -> RGBA? {
        guard let hex, hex != "0", !hex.isEmpty else { return nil }
        return RGBA.fromARGB(hex)
    }
}
