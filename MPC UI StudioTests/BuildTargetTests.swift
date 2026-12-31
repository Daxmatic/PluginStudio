//
//  BuildTargetTests.swift
//  MPC UI StudioTests
//

import Testing
@testable import MPC_UI_Studio

struct BuildTargetTests {

    @Test func everythingIsTheSDKDefault() {
        #expect(BuildRunner.targetArguments(mpc: .all, desktop: false, platforms: .all).isEmpty)
        #expect(BuildRunner.targetArguments(mpc: .all, desktop: true, platforms: .all) == ["--desktop"])
    }

    @Test func oneMPCAndThisMacOnly() {
        #expect(BuildRunner.targetArguments(mpc: .arm64, desktop: false, platforms: .this) == ["--target", "arm64"])
        #expect(BuildRunner.targetArguments(mpc: .arm64, desktop: true, platforms: .this)
                == ["--target", "arm64", "--desktop", "--desktop-platforms", "this"])
    }
}
