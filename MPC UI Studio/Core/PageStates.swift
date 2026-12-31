//
//  PageStates.swift
//  MPC UI Studio
//
//  A page can look different depending on a parameter: the MPE page shows a cover while MPE is off, and the
//  Library's switchable backgrounds show one picture per choice. The skin does it with one page and conditions on
//  entries (SDK ui-reference §7.2 and §7.4): IndexedEnabling, RangedEnabling and NonZero handles, in the entry's
//  additionalInvalidatingHandles or as a mapping target on an entry that hides while invalid.
//
//  The Studio views such a page in one state at a time, so each state can be edited as if it were its own page,
//  while the file keeps its single page and conditions.
//

import Foundation

/// One condition on an entry: it shows while `parameter`, divided into `count` steps, is at one of `steps`.
nonisolated struct StateCondition: Equatable, Sendable {
    var parameter: Int
    var count: Int
    var steps: Set<Int>

    /// The condition a handle states, or nil when it is not one.
    static func parse(_ handle: String) -> StateCondition? {
        let parts = handle.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        func parameter(from index: Int) -> Int? {
            guard parts.count > index else { return nil }
            return ParameterTable.parameterIndex(of: parts[index...].joined(separator: "/"))
        }
        switch parts.first {
        case "IndexedEnabling":
            guard parts.count >= 4, let step = Int(parts[1]), let count = Int(parts[2]), count > 0,
                  let p = parameter(from: 3) else { return nil }
            return StateCondition(parameter: p, count: max(count, 2), steps: [step])
        case "RangedEnabling":
            guard parts.count >= 5, let low = Int(parts[1]), let high = Int(parts[2]), let count = Int(parts[3]),
                  low <= high, let p = parameter(from: 4) else { return nil }
            return StateCondition(parameter: p, count: max(count, 2), steps: Set(low...high))
        case "NonZero":
            guard let p = parameter(from: 1) else { return nil }
            return StateCondition(parameter: p, count: 2, steps: [1])
        default:
            return nil
        }
    }

    /// The conditions an entry carries: its invalidating handles, and the mapping targets of an entry that hides
    /// while its data is invalid.
    static func conditions(of entry: JSON) -> [StateCondition] {
        let bounds = entry["bounds"]
        var handles = bounds?["additionalInvalidatingHandles"]?.arrayValue?.compactMap(\.stringValue) ?? []
        if bounds?["showWhenDataModelInvalid"]?.stringValue == "Hide" {
            handles += entry["handle remapping"]?["map"]?.arrayValue?.compactMap { $0["value"]?.stringValue } ?? []
        }
        return handles.compactMap(parse)
    }

    func isMet(by step: Int) -> Bool { steps.contains(step) }
}

/// A parameter a page's look depends on, with the names of its states.
struct PageState: Identifiable, Equatable {
    var parameter: Int
    var name: String
    var labels: [String]
    var id: Int { parameter }
}

extension SkinDocument {

    /// The parameters the current page's look depends on, in the order they first appear.
    var pageStates: [PageState] {
        guard let tab = currentTab else { return [] }
        var counts: [Int: Int] = [:]
        var order: [Int] = []
        for node in tab.nodes where node.depth == 0 {
            for condition in StateCondition.conditions(of: entry(at: node.path) ?? .null) {
                if counts[condition.parameter] == nil { order.append(condition.parameter) }
                counts[condition.parameter] = max(counts[condition.parameter] ?? 0, condition.count)
            }
        }
        return order.map { p in
            let count = counts[p] ?? 2
            let parameter = params.parameter(at: p)
            let labels: [String]
            if let choices = parameter?.choices, choices.count == count { labels = choices }
            else if count == 2 { labels = ["Off", "On"] }
            else { labels = (1...count).map(String.init) }
            return PageState(parameter: p, name: parameter?.name ?? "Parameter \(p)", labels: labels)
        }
    }

    /// The step a state parameter is viewed at: the one chosen, else the parameter's default (what the MPC shows first).
    func viewedStep(of parameter: Int, count: Int) -> Int {
        if let chosen = viewedStates[parameter] { return min(max(chosen, 0), count - 1) }
        let value = params.parameter(at: parameter)?.defaultValue ?? 0
        return min(max(Int(value.rounded()), 0), count - 1)
    }

    /// True for an entry, or a part of one, that the MPC would not show in the viewed state.
    func isHiddenByState(_ node: SceneNode) -> Bool {
        let ids = stateHiddenIDs()
        return !ids.isEmpty && ids.contains { node.id == $0 || node.id.hasPrefix($0 + "/") }
    }

    /// "MPE On: Off" for an entry that shows only in some states; nil for one that always shows.
    func stateLabel(of node: SceneNode) -> String? {
        guard node.depth == 0, let condition = StateCondition.conditions(of: entry(at: node.path) ?? .null).first,
              let state = pageStates.first(where: { $0.parameter == condition.parameter }) else { return nil }
        let names = condition.steps.sorted().compactMap { state.labels.indices.contains($0) ? state.labels[$0] : nil }
        return names.isEmpty ? nil : names.joined(separator: ", ") + " only"
    }

    /// `entries` written to show only in the viewed state of the page's first state parameter, when new items
    /// are set to follow the state; otherwise unchanged.
    func applyingViewedState(to entries: [JSON]) -> [JSON] {
        guard newItemsInViewedStateOnly, let state = pageStates.first else { return entries }
        let count = state.labels.count
        let handle = "IndexedEnabling/\(viewedStep(of: state.parameter, count: count))/\(count)/Parameter \(state.parameter)"
        return entries.map { entry in
            var entry = entry
            entry.setValue(.int(2), at: [.key("bounds"), .key("version")])
            entry.setValue(.string("Hide"), at: [.key("bounds"), .key("showWhenDataModelInvalid")])
            entry.setValue(.array([.string(handle)]), at: [.key("bounds"), .key("additionalInvalidatingHandles")])
            return entry
        }
    }

    /// The top-level entries of the current page left out in the viewed state, worked out once per edit.
    private func stateHiddenIDs() -> Set<String> {
        guard let tab = currentTab else { return [] }
        let key = "\(revision)-\(currentTabIndex)-\(viewedStates.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })"
        if let cache = stateHiddenCache, cache.key == key { return cache.ids }
        var ids: Set<String> = []
        for node in tab.nodes where node.depth == 0 {
            let conditions = StateCondition.conditions(of: entry(at: node.path) ?? .null)
            if conditions.contains(where: { !$0.isMet(by: viewedStep(of: $0.parameter, count: $0.count)) }) {
                ids.insert(node.id)
            }
        }
        stateHiddenCache = (key, ids)
        return ids
    }
}
