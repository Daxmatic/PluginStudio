//
//  SkinDocument+MovePage.swift
//  MPC UI Studio
//
//  Moving components to another page, with the Q-Link knobs that edit them. A component is a page-level entry
//  and the parts that belong to it; the shared definitions it refers to are the skin's, so they need no change.
//  Q-Links are per page: the knob beside the component's old slot is freed on the old page, and the knob beside
//  its new slot gets the same parameter on the new one. Skin and Q-Links change together, as one undo step.
//

import CoreGraphics
import Foundation

extension SkinDocument {

    struct PageMoveResult: Equatable {
        var moved = 0
        /// With a chosen slot: components that landed on slots already in use.
        var overlaps = 0
        /// Knobs on the new page that already edit something else and were left alone.
        var qlinkConflicts = 0
        /// The new page had no focus frames; the old page's were copied.
        var copiedFrames = false
        /// Components already on the new page that moved aside to free slots.
        var movedAside = 0
    }

    enum PageMoveOutcome: Equatable {
        case moved(PageMoveResult)
        case refused(String)
    }

    /// The pages `nodes` can move to: every other page, as long as it does not share the page's components.
    func pagesToMoveTo() -> [SkinTab] {
        guard isEditable, let source = currentTab else { return [] }
        return tabs.filter { $0.index != source.index && $0.rootPath != source.rootPath }
    }

    /// The rectangles of what already sits on the slot grid of `tab`.
    func occupiedRects(on tab: SkinTab) -> [CGRect] {
        tab.nodes.filter { SlotGrid.applies(to: $0) && !$0.isGroupOutline }.map(\.rect)
    }

    /// The components among `nodes`: each one's page-level entries (the component and its parts), in file order.
    private func movingEntries(of nodes: [SceneNode]) -> [[SceneNode]] {
        componentTops(of: nodes).filter { !$0.isGroupOutline }.map { [$0] + companions(of: $0) }
    }

    @discardableResult
    func moveToPage(_ nodes: [SceneNode], to destination: SkinTab, placement: PageMove.Placement, moveAside: Bool = true) -> PageMoveOutcome {
        guard isEditable, let source = currentTab else { return .refused("This skin can't be edited") }
        guard source.index != destination.index, source.rootPath != destination.rootPath else {
            return .refused("Choose another page: these components are already on it")
        }
        let groups = movingEntries(of: nodes)
        guard !groups.isEmpty else { return .refused("Select the components to move first") }
        let touch = file == .touch
        let rects = groups.map { group in group.dropFirst().reduce(group[0].rect) { $0.union($1.rect) } }

        let plan: PageMove.Plan
        // For twin slots: where each component's twin is (Osc A Pitch for Osc B Pitch).
        let twinAreas: [SlotGrid.Area?] = placement == .twinSlots ? groups.map { group in
            group.lazy.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.first.flatMap { twinArea(ofParameter: $0) }
        } : []
        switch PageMove.plan(units: rects, placement: touch ? placement : .samePlace, occupied: occupiedRects(on: destination), twinAreas: twinAreas) {
        case .success(let made): plan = made
        case .failure(.noRoom(let needed, let free)):
            return .refused("No room on \(keyLabel(of: destination)) · \(destination.name): the components need \(needed) free slot\(needed == 1 ? "" : "s") and it has \(free)")
        case .failure(.outsideGrid):
            return .refused("The selection doesn't fit from that slot: part of it would be off the slot grid")
        }

        // What is already on the new page where the components land moves aside to free slots.
        var asideMoves: [(block: SlotBlock, offset: CGSize)] = []
        var stuck = 0
        if touch && moveAside {
            var landing = Set<Int>()
            for (index, rect) in rects.enumerated() {
                if let area = SlotGrid.area(for: rect.offsetBy(dx: plan.offsets[index].width, dy: plan.offsets[index].height)) {
                    landing.formUnion(PageMove.cellsOf(area))
                }
            }
            let blocks = slotBlocks(on: destination)
            let inWay = blocks.filter { !PageMove.cellsOf($0.area).isDisjoint(with: landing) }
            let others = blocks.filter { PageMove.cellsOf($0.area).isDisjoint(with: landing) }.reduce(into: Set<Int>()) { $0.formUnion(PageMove.cellsOf($1.area)) }
            for (block, target) in zip(inWay, PageMove.moveAside(inWay.map(\.area), blocked: landing, occupied: others)) {
                guard let target else { stuck += 1; continue }
                asideMoves.append((block, CGSize(width: target.rect.minX - block.area.rect.minX, height: target.rect.minY - block.area.rect.minY)))
            }
        }

        // The knob beside each component before and after the move, for the parameters its widgets edit.
        struct LinkMove { var parameter: Int; var from: Int?; var to: Int? }
        var linkMoves: [LinkMove] = []
        var seen = Set<Int>()
        for (index, group) in groups.enumerated() {
            let offset = plan.offsets[index]
            for node in group {
                guard let handle = node.handle, let parameter = ParameterTable.parameterIndex(of: handle), seen.insert(parameter).inserted else { continue }
                let was = CGPoint(x: node.rect.midX, y: node.rect.midY)
                linkMoves.append(LinkMove(parameter: parameter, from: QLinks.link(at: was),
                                          to: QLinks.link(at: CGPoint(x: was.x + offset.width, y: was.y + offset.height))))
            }
        }

        // Entries to take, by their place in the source page's list.
        var picked: [(index: Int, offset: CGSize)] = []
        var done = Set<Int>()
        for (index, group) in groups.enumerated() {
            for node in group {
                guard case .index(let at)? = node.path.last, done.insert(at).inserted else { continue }
                picked.append((at, plan.offsets[index]))
            }
        }
        picked.sort { $0.index < $1.index }

        let sourceList = source.rootPath + [.key("componentsData")]
        let destinationList = destination.rootPath + [.key("componentsData")]
        let copyFrames = touch && destination.qlinkBounds.isEmpty && !source.qlinkBounds.isEmpty
        let frameText = source.qlinkBounds.map { JSON.string(RectString.format($0)) }
        let direction = qlinkDirection(for: source)
        var result = PageMoveResult(moved: groups.count, overlaps: moveAside && touch ? stuck : plan.overlaps,
                                    copiedFrames: copyFrames, movedAside: asideMoves.count)
        // Their knobs on the new page move with them.
        let asideLinks: [(parameter: Int, from: Int?, to: Int?)] = asideMoves.compactMap { move in
            guard let parameter = move.block.parameter else { return nil }
            let was = CGPoint(x: move.block.rect.midX, y: move.block.rect.midY)
            return (parameter, QLinks.link(at: was), QLinks.link(at: CGPoint(x: was.x + move.offset.width, y: was.y + move.offset.height)))
        }
        var conflicts = 0

        let hasQLinks = touch && qlinks != nil
        edit({ tree in
            guard var from = tree.value(at: sourceList)?.arrayValue, var to = tree.value(at: destinationList)?.arrayValue else { return }
            var taken: [JSON] = []
            for pick in picked where from.indices.contains(pick.index) {
                var entry = from[pick.index]
                let boundsPath: JSONPath = [.key("bounds"), .key("bounds")]
                // Entries with proportional or relative bounds are carried over as they are.
                if (entry.value(at: [.key("bounds"), .key("boundsType")])?.stringValue ?? "Absolute") == "Absolute",
                   let text = entry.value(at: boundsPath)?.stringValue, var r = RectString.parse(text) {
                    r.origin.x += pick.offset.width
                    r.origin.y += pick.offset.height
                    entry.setValue(.string(RectString.format(r)), at: boundsPath)
                }
                taken.append(entry)
            }
            for move in asideMoves {
                for node in move.block.nodes {
                    guard node.boundsKind == "Absolute", case .index(let at)? = node.path.last, to.indices.contains(at) else { continue }
                    let boundsPath: JSONPath = [.key("bounds"), .key("bounds")]
                    if let text = to[at].value(at: boundsPath)?.stringValue, var r = RectString.parse(text) {
                        r.origin.x += move.offset.width
                        r.origin.y += move.offset.height
                        to[at].setValue(.string(RectString.format(r)), at: boundsPath)
                    }
                }
            }
            for pick in picked.reversed() where from.indices.contains(pick.index) { from.remove(at: pick.index) }
            to.append(contentsOf: taken)
            tree.setValue(.array(from), at: sourceList)
            tree.setValue(.array(to), at: destinationList)
            if copyFrames { tree.setValue(.array(frameText), at: destination.tabPath + [.key("qlinkBoundsData")]) }
        }, qlinks: hasQLinks ? { q in
            if let i = QLinks.entryIndex(in: q, for: source) {
                for move in linkMoves {
                    guard let old = move.from, (1...16).contains(old) else { continue }
                    let path = Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(old)")]
                    if q.value(at: path)?.intValue == move.parameter { q.setValue(.int(-1), at: path) }
                }
            }
            let j = Self.ensureEntry(&q, for: destination)
            // Knobs of what moved aside: freed first, then set at the new places, before the moved components claim theirs.
            for link in asideLinks {
                guard let old = link.from, (1...16).contains(old) else { continue }
                let path = Self.entryPath(j) + [.key("Q-Links"), .key("Q-Link \(old)")]
                if q.value(at: path)?.intValue == link.parameter { q.setValue(.int(-1), at: path) }
            }
            for link in asideLinks {
                guard let new = link.to, (1...16).contains(new) else { continue }
                let path = Self.entryPath(j) + [.key("Q-Links"), .key("Q-Link \(new)")]
                if (q.value(at: path)?.intValue ?? -1) == -1 { q.setValue(.int(link.parameter), at: path) }
            }
            if copyFrames, let direction { q.setValue(.string(direction.rawValue), at: Self.entryPath(j) + [.key("Bank Direction")]) }
            for move in linkMoves {
                guard let new = move.to, (1...16).contains(new) else { continue }
                let path = Self.entryPath(j) + [.key("Q-Links"), .key("Q-Link \(new)")]
                let current = q.value(at: path)?.intValue ?? -1
                if current == -1 || current == move.parameter { q.setValue(.int(move.parameter), at: path) } else { conflicts += 1 }
            }
        } : nil)

        result.qlinkConflicts = conflicts
        selection = []
        return .moved(result)
    }
}

extension SkinDocument {

    /// Bring components from other pages (by page index, their entry ids) to the first free slots of the current page,
    /// with their Q-Links, as one undo step. Returns how many came and the reasons any could not.
    func bringToCurrentPage(_ picks: [(tab: Int, nodeIDs: [String])]) -> (moved: Int, problems: [String]) {
        guard isEditable, let here = currentTab else { return (0, ["This skin can't be edited"]) }
        let home = here.index
        let mark = undoMark
        var moved = 0
        var problems: [String] = []
        for pick in picks.sorted(by: { $0.tab < $1.tab }) where pick.tab != home && tabs.indices.contains(pick.tab) {
            currentTabIndex = pick.tab
            let ids = Set(pick.nodeIDs)
            let nodes = currentTab?.nodes.filter { ids.contains($0.id) } ?? []
            guard tabs.indices.contains(home) else { break }
            switch moveToPage(nodes, to: tabs[home], placement: .firstFreeSlots, moveAside: false) {
            case .moved(let result): moved += result.moved
            case .refused(let reason): problems.append(reason)
            }
        }
        currentTabIndex = home
        collapseUndo(since: mark)
        return (moved, problems)
    }
}
