//
//  PreviewSupport.swift
//  MPC UI Studio
//
//  Demo content for SwiftUI previews: a skin built entirely from the library,
//  written to a temporary folder so the canvas can load its artwork.
//

import SwiftUI

@MainActor
enum PreviewSupport {

    /// A model with a small demo skin open in the studio.
    static func demoModel(theme: Theme = .glowOnNight) -> AppModel {
        let model = AppModel()
        model.theme = theme
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-preview-\(theme.id)")
        try? FileManager.default.removeItem(at: folder)
        let skin = SkinDocument.blank(in: folder)
        skin.setTabBackground(colour: theme.page.argbString, image: "", tab: skin.tabs[0])

        func add(_ id: String, x: CGFloat, y: CGFloat, parameter: Int? = nil, configure: (inout LibraryOptions) -> Void = { _ in }) {
            guard let item = ComponentLibrary.items.first(where: { $0.id == id }) else { return }
            var options = LibraryOptions()
            options.origin = CGPoint(x: x, y: y)
            options.parameter = parameter
            options.frames = 40
            configure(&options)
            guard let component = item.make(theme, options) else { return }
            try? AssetWriter.write(component.assets, into: folder)
            skin.addComponent(component)
        }

        add("panel-card", x: 30, y: 40)
        add("panel-card", x: 350, y: 40)
        add("knob-arc", x: 120, y: 80, parameter: 0) { $0.knobSize = 128 }
        add("label-name", x: 100, y: 215, parameter: 0)
        add("knob-dial", x: 440, y: 80, parameter: 1) { $0.knobSize = 128 }
        add("knob-cap", x: 120, y: 280, parameter: 2) { $0.knobSize = 96 }
        add("knob-ring", x: 440, y: 280, parameter: 3) { $0.knobSize = 96 }
        add("radio-4", x: 650, y: 80, parameter: 4) { $0.captions = ["Sin", "Saw", "Sqr", "Pul"] }
        add("toggle-lamp", x: 650, y: 200, parameter: 5) { $0.captions = ["FX"] }
        add("fader-vertical", x: 1110, y: 60, parameter: 6)
        skin.selection = []
        model.setPreviewSkin(skin, folder: folder)
        return model
    }
}

extension AppModel {
    /// Used by previews only.
    func setPreviewSkin(_ doc: SkinDocument, folder: URL) {
        previewInstall(doc, folder: folder)
    }
}

#Preview("Studio — Glow on Night", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = PreviewSupport.demoModel(theme: .glowOnNight)
    StudioView()
        .environment(model)
}

#Preview("Studio — Ink on Paper", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = PreviewSupport.demoModel(theme: .inkOnPaper)
    StudioView()
        .environment(model)
}

#Preview("Studio — Library", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = PreviewSupport.demoModel(theme: .inkOnPaper)
    StudioView(initialTab: .library)
        .environment(model)
}

#Preview("Studio — Inspector (radio selected)", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = PreviewSupport.demoModel(theme: .glowOnNight)
    if let radio = model.skin?.currentTab?.nodes.first(where: { $0.type == "Button" }) {
        model.skin?.selection = [radio.id]
    }
    return StudioView(initialTab: .inspector)
        .environment(model)
}

#Preview("Studio — AIR Fabric Select", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = AppModel()
    model.openProject(URL(fileURLWithPath: "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select"))
    return StudioView().environment(model)
}

#Preview("Layout — SimpleSynth ui.json", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = AppModel()
    var table = ParameterTable()
    // SimpleSynth's real ui.json with stand-in choice labels (the plugin is not built here).
    table.parameters = [
        PluginParameter(index: 0, name: "Osc1 Wave", kind: .choice, choices: ["Sine", "Saw", "Square", "Triangle"]),
        PluginParameter(index: 1, name: "Osc2 Wave", kind: .choice, choices: ["Sine", "Saw", "Square", "Triangle"]),
        PluginParameter(index: 2, name: "Filter Mode", kind: .choice, choices: ["Low Pass", "High Pass", "Band Pass"]),
        PluginParameter(index: 3, name: "Cutoff", kind: .float, unit: "Hz"),
        PluginParameter(index: 4, name: "Resonance", kind: .float, unit: "%")
    ]
    let url = URL(fileURLWithPath: "/Users/dax/Development/sdks/mpc-plugin-builder-sdk/examples/SimpleSynth/ui.json")
    if let layout = try? LayoutDocument.open(url, params: table) {
        layout.selectedSlot = 0
        model.previewInstall(SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-preview-layout")),
                             folder: url.deletingLastPathComponent(), layout: layout)
    }
    return StudioView().environment(model)
}

#Preview("Setup", traits: .fixedLayout(width: 980, height: 820)) {
    SetupView()
        .environment(AppModel())
}

#Preview("Library — Overlays", traits: .fixedLayout(width: 360, height: 820)) {
    let model = PreviewSupport.demoModel(theme: .glowOnNight)
    return LibraryView(skin: model.skin!, initialCategory: .overlays)
        .environment(model)
}

#Preview("Inspector — Label (font editor)", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = PreviewSupport.demoModel(theme: .inkOnPaper)
    if let label = model.skin?.currentTab?.nodes.first(where: { $0.type == "Label" }) {
        model.skin?.selection = [label.id]
    }
    return StudioView(initialTab: .inspector)
        .environment(model)
}

#Preview("Desktop — AIR Fabric GUI.json", traits: .fixedLayout(width: 1500, height: 880)) {
    let model = AppModel()
    model.openProject(URL(fileURLWithPath: "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select"))
    model.openSkinFile(.desktop)
    return StudioView().environment(model)
}
