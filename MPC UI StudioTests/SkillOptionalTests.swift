import Testing
@testable import MPC_UI_Studio

struct SkillOptionalTests {

    private func toolchain(skill: String) -> AgentToolchain {
        AgentToolchain(builderSDK: "/b", mpcSDK: "/m", python: "/p", zig: "/z", claude: "/c", projects: "/pr",
                       environment: [:], skillFolder: skill)
    }

    @Test func theSkillIsNotNeededToBuild() {
        #expect(!ToolchainItem.skills.isRequiredForBuilding)
        #expect(!ToolchainItem.claude.isRequiredForBuilding)
        #expect(ToolchainItem.builderSDK.isRequiredForBuilding && ToolchainItem.python.isRequiredForBuilding)
    }

    @Test func withoutASkillTheBriefDoesNotDemandOne() {
        let none = AgentBrief.systemPrompt(toolchain(skill: ""))
        #expect(!none.contains("invoke the `mpc-plugin-dev` skill"))
        #expect(none.contains("No skill is configured"))
        #expect(!AnthropicAPIEngine.systemPrompt(toolchain(skill: "")).contains("SKILL.md"))
    }

    @Test func withASkillItIsStillMandatory() {
        let some = AgentBrief.systemPrompt(toolchain(skill: "/skills/dev"))
        #expect(some.contains("invoke the `mpc-plugin-dev` skill"))
        #expect(AnthropicAPIEngine.systemPrompt(toolchain(skill: "/skills/dev")).contains("/skills/dev/SKILL.md"))
    }
}
