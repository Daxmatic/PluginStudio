//
//  AppModel+AutoFix.swift
//  MPC UI Studio
//
//  "Fix all": brings every page of the skin to the SDK's values in one undo step, so nobody has
//  to walk through each page, label and button.  It fixes what has one clear right answer:
//  text size and contrast, touch-target size, widgets outside the tab, empty sizes, radio
//  captions that have a short form, and (TouchFit) switches and pictures inside shared components:
//  segments laid out evenly in their slot, pictures redrawn at their widget's size.  What needs a decision (a parameter that does not exist,
//  a missing image, overlapping widgets) is left to the design checks to report.
//

import CoreGraphics
import Foundation

nonisolated enum AutoFix {
    /// `rect` grown about its centre to at least `minSide` on both sides, then shrunk and moved
    /// so it lies inside `limit`. Whole pixels, never below `minSide`.
    static func conform(_ rect: CGRect, minSide: CGFloat, limit: CGRect) -> CGRect {
        var r = rect
        if r.width < minSide { r.origin.x -= (minSide - r.width) / 2; r.size.width = minSide }
        if r.height < minSide { r.origin.y -= (minSide - r.height) / 2; r.size.height = minSide }
        r.size.width = min(r.width.rounded(.up), limit.width)
        r.size.height = min(r.height.rounded(.up), limit.height)
        r.origin.x = min(max(r.minX.rounded(), limit.minX), limit.maxX - r.width)
        r.origin.y = min(max(r.minY.rounded(), limit.minY), limit.maxY - r.height)
        return r
    }
}

struct AutoFixReport: Equatable {
    var text = 0, contrast = 0, touchSize = 0, moved = 0, captions = 0, switches = 0, pictures = 0, slots = 0
    var total: Int { text + contrast + touchSize + moved + captions + switches + pictures + slots }

    var summary: String {
        guard total > 0 else { return "Nothing to fix: everything already matches the SDK's values" }
        let parts = [(text, "text enlarged"), (contrast, "recoloured"), (touchSize, "touch targets enlarged"),
                     (moved, "moved inside the tab"), (captions, "radio captions shortened"),
                     (switches, "switches laid out in their slot"), (pictures, "pictures resized to their widget"),
                     (slots, "components brought inside their slot")]
        return "Fixed " + parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }
}

extension AppModel {
    /// Apply every automatic fix to every page. One undo step.
    @discardableResult
    func fixAllIssues() -> AutoFixReport {
        guard let skin, skin.isEditable else { return AutoFixReport() }
        var report = AutoFixReport()
        let originalTab = skin.currentTabIndex
        let mark = skin.undoMark            // fitting to slots records steps of its own; all of it is one step
        skin.beginGesture()
        for index in skin.tabs.indices {
            skin.currentTabIndex = index
            if skin.file.isDesktop {
                report.text += fixDesktopText(on: skin)
            } else {
                let stageResult = applyStageFix(to: skin)
                report.text += stageResult.resized
                report.contrast += stageResult.recoloured
            }
            fixGeometry(on: skin, into: &report)
            if !skin.file.isDesktop { report.slots += fixSlots(on: skin) }
            fixRadioCaptions(on: skin, into: &report)
        }
        skin.currentTabIndex = originalTab
        if !skin.file.isDesktop { fixSharedComponents(on: skin, into: &report) }
        skin.endGesture()
        skin.collapseUndo(since: mark)
        statusMessage = report.summary
        return report
    }

    /// Components that stick out of their slot area are brought inside it: shrunk if they are larger, and moved
    /// only as far as needed, so a design that sits off-centre on purpose keeps its place.
    private func fixSlots(on skin: SkinDocument) -> Int {
        guard let tab = skin.currentTab, SlotGrid.usesGrid(groups: tab.qlinkBounds) else { return 0 }
        var handled = Set<String>()
        var count = 0
        for node in tab.nodes where SlotGrid.applies(to: node) && !handled.contains(node.id) {
            guard let current = skin.node(id: node.id), !current.isImported else { continue }
            let members = [current] + skin.companions(of: current)
            handled.formUnion(members.map(\.id))
            let union = members.map(\.rect).reduce(current.rect) { $0.union($1) }
            guard let limit = SlotGrid.limit(for: union, groups: tab.qlinkBounds),
                  SlotGrid.overhang(of: union, in: limit) > SlotGrid.tolerance,
                  members.allSatisfy(skin.canMove) else { continue }
            fitGroupToSlot(containing: current, quiet: true, centre: false)
            count += 1
        }
        return count
    }

    /// Desktop text must be 16 px on screen (12 pt): raise the font height for the window scale.
    private func fixDesktopText(on skin: SkinDocument) -> Int {
        guard let tab = skin.currentTab else { return 0 }
        var count = 0
        for node in tab.nodes where node.type == "Label" && !node.isContainer {
            guard let height = node.data["textStyle"]?["font"]?["height"]?.doubleValue,
                  height * tab.scale < SkinLinter.minDesktopTextPixels else { continue }
            let needed = (SkinLinter.minDesktopTextPixels / tab.scale).rounded(.up)
            skin.setData(at: [.key("textStyle"), .key("font"), .key("height")], .double(needed), on: node)
            if skin.canMove(node) {
                let grown = StageFix.grownBox(node.rect, from: height, to: needed, limit: tab.canvas)
                if grown != node.rect { skin.setRect(id: node.id, to: grown) }
            }
            count += 1
        }
        return count
    }

    /// Touch targets of at least 48 px, and nothing outside the tab (or its Q-Link row).
    /// Widgets inside shared components are left alone: changing them would change every use.
    private func fixGeometry(on skin: SkinDocument, into report: inout AutoFixReport) {
        guard let tab = skin.currentTab else { return }
        let desktop = skin.file.isDesktop
        for node in tab.nodes where !node.isContainer && node.sharedDefinition == nil && skin.canMove(node) {
            let r = node.rect
            let isTouch = !desktop && ["Knob", "Slider", "Button"].contains(node.type) && node.whenVisible != "WhenFocussed"
            let tooSmall = isTouch && min(r.width, r.height) < SkinLinter.minTouch
            let outside = node.depth == 0 && node.type != "Image"
                && (r.minX < 0 || r.minY < 0 || r.maxX > tab.canvas.maxX || r.maxY > tab.canvas.maxY)
            let offTab = node.depth == 0 && node.type == "Image" && !r.intersects(tab.canvas)
            let empty = r.width < 1 || r.height < 1
            guard tooSmall || outside || offTab || empty else { continue }

            let limit = tab.canvas.contains(CGPoint(x: r.midX, y: r.midY)) ? (tab.row(containing: r) ?? tab.canvas) : tab.canvas
            let minSide: CGFloat = tooSmall ? SkinLinter.minTouch : 1
            let fixed = AutoFix.conform(r, minSide: minSide, limit: limit)
            guard fixed != r else { continue }
            skin.setRect(id: node.id, to: fixed)
            if tooSmall { report.touchSize += 1 } else { report.moved += 1 }
        }
    }

    /// Switches, small controls and mismatched pictures inside shared definitions (and pictures on the pages),
    /// which the per-page fixes leave alone. New pictures are written next to the old ones; undo restores the
    /// references, the new files stay unused.
    private func fixSharedComponents(on skin: SkinDocument, into report: inout AutoFixReport) {
        // Each definition is fitted to the smallest size it is placed at.
        var sizes: [String: CGSize] = [:]
        for tab in skin.tabs {
            for node in tab.nodes where node.isContainer && !node.isImported {
                let s = node.rect.size
                sizes[node.type] = sizes[node.type].map { CGSize(width: min($0.width, s.width), height: min($0.height, s.height)) } ?? s
            }
        }
        let folder = skin.folder
        var tree = skin.tui
        let result = TouchFit.apply(to: &tree, instanceSizes: sizes) { try? Data(contentsOf: folder.appending(path: $0)) }
        guard result.report.total > 0 else { return }
        do {
            try AssetWriter.write(result.assets, into: folder)
        } catch {
            lastError = "Couldn't save the resized pictures: \(error.localizedDescription)"
            return
        }
        images.invalidate()
        skin.edit { $0 = tree }
        report.switches += result.report.switches
        report.touchSize += result.report.grown
        report.pictures += result.report.pictures
    }

    private func fixRadioCaptions(on skin: SkinDocument, into report: inout AutoFixReport) {
        guard let tab = skin.currentTab else { return }
        for fix in SkinLinter.radioCaptionFixes(tab.nodes.filter { !$0.isContainer }) {
            skin.setData("text", .string(fix.text), on: fix.node)
            report.captions += 1
        }
    }
}

// MARK: - Widgets the MPC may not be able to read

extension AppModel {
    /// The top-level entries (per page) that are, or contain, a widget the SDK lists as less tested.
    /// A widget inside a reusable group is removed together with that whole group.
    func unconfirmedWidgetRoots(in skin: SkinDocument) -> [(tab: Int, ids: Set<String>)] {
        var result: [(tab: Int, ids: Set<String>)] = []
        for (index, tab) in skin.tabs.enumerated() {
            var roots = Set<String>()
            for node in tab.nodes where !node.isContainer && SkinLinter.unconfirmedWidgets.contains(node.type) {
                var id = node.id
                while let parent = tab.nodes.first(where: { $0.id == id }), parent.depth > 0, let slash = id.lastIndex(of: "/") {
                    id = String(id[..<slash])
                }
                roots.insert(id)
            }
            if !roots.isEmpty { result.append((index, roots)) }
        }
        return result
    }

    /// How many unconfirmed widgets the skin has (for the Checks panel).
    func unconfirmedWidgetCount(in skin: SkinDocument) -> Int {
        skin.tabs.reduce(0) { total, tab in
            total + tab.nodes.filter { !$0.isContainer && SkinLinter.unconfirmedWidgets.contains($0.type) }.count
        }
    }

    /// Delete every unconfirmed widget (with the group it sits in) from every page. One undo step.
    @discardableResult
    func removeUnconfirmedWidgets() -> Int {
        guard let skin, skin.isEditable else { return 0 }
        let plan = unconfirmedWidgetRoots(in: skin)
        guard !plan.isEmpty else { return 0 }
        let original = skin.currentTabIndex
        var removed = 0
        skin.beginGesture()
        for entry in plan {
            skin.currentTabIndex = entry.tab
            skin.delete(ids: entry.ids)
            removed += entry.ids.count
        }
        skin.currentTabIndex = original
        skin.endGesture()
        statusMessage = "Removed \(removed) group\(removed == 1 ? "" : "s") with widgets the MPC may not read. Undo brings them back."
        return removed
    }
}
