import Testing
@testable import SelectTranslate

@Suite struct HistoryTests {
    @Test func keepsOnlyTwentyMostRecent() {
        let items = (0..<25).map {
            HistoryStore.Item(mode: .translate, source: "\($0)", translation: "", replies: [])
        }
        #expect(HistoryStore.recent(items).map(\.source) == (0..<20).map(String.init))
    }
}
