import Testing
@testable import SelectTranslate

@Suite struct ModelTests {
    @Test func picksNewestOfFamily() {
        let ids = ["claude-opus-5-6", "claude-sonnet-5-6", "claude-opus-5-5", "claude-3-5-haiku-20241022"]
        #expect(ModelFamily.opus.latest(in: ids) == "claude-opus-5-6")
        #expect(ModelFamily.haiku.latest(in: ids) == nil)
    }

    @Test func migratesOldSetting() {
        #expect(ModelFamily(stored: "claude-opus-5-5") == .opus)
        #expect(ModelFamily(stored: "claude-haiku-4-5-20251001") == .haiku)
        #expect(ModelFamily(stored: "sonnet") == .sonnet)
        #expect(ModelFamily(stored: "") == nil)
    }

    @Test func version() {
        #expect(ModelFamily.version(of: "claude-opus-5-6") == "5.6")
        #expect(ModelFamily.version(of: "claude-haiku-4-5-20251001") == "4.5")
        #expect(ModelFamily.version(of: "claude-sonnet-5") == "5")
    }
}
