//
//  ContentView.swift
//  MPC UI Studio
//
//  Created by Daxmatic on 24/12/2026.
//

import SwiftUI

/// Kept so previews have a single entry point; the real shell is `RootView`.
struct ContentView: View {
    var body: some View {
        RootView()
            .environment(AppModel())
    }
}

#Preview {
    ContentView()
}
