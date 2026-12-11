import StarHubCore
import Testing

@Test func geminiAbreOAgy() {
    #expect(ProviderID.gemini.executableName == "agy")
}

@Test func saoTresIAs() {
    #expect(ProviderID.allCases.map(\.executableName) == ["claude", "codex", "agy"])
}
