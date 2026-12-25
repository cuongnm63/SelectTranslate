import Foundation

/// Dòng model; luôn dùng bản mới nhất. `rawValue` cũng là alias mà `claude --model` nhận.
enum ModelFamily: String, CaseIterable, Identifiable {
    case haiku, sonnet, opus

    var id: String { rawValue }

    var name: String { rawValue.capitalized }

    var note: String {
        switch self {
        case .haiku: return "nhanh, rẻ"
        case .sonnet: return "cân bằng"
        case .opus: return "chất lượng cao nhất"
        }
    }

    /// Dùng khi chưa lấy được danh sách model từ API.
    var fallbackID: String {
        switch self {
        case .haiku: return "claude-haiku-5-5"
        case .sonnet: return "claude-sonnet-5-6"
        case .opus: return "claude-opus-5-6"
        }
    }

    /// Đọc cả ID đầy đủ mà bản cũ đã lưu, vd "claude-opus-5-5".
    init?(stored: String) {
        guard let family = Self.allCases.first(where: { stored.contains($0.rawValue) }) else { return nil }
        self = family
    }

    /// `ids` xếp mới nhất trước, đúng thứ tự `/v1/models` trả về.
    func latest(in ids: [String]) -> String? {
        ids.first { $0.hasPrefix("claude-\(rawValue)-") }
    }

    /// "claude-opus-5-6" → "5.6"; bỏ hậu tố ngày.
    static func version(of id: String) -> String {
        id.split(separator: "-").filter { $0.count <= 2 && $0.allSatisfy(\.isNumber) }.joined(separator: ".")
    }
}

/// Nhớ phiên bản cụ thể của từng dòng model, riêng cho mỗi nguồn vì hai bên có thể khác nhau.
final class ModelCatalog: ObservableObject {
    static let shared = ModelCatalog()

    @Published private(set) var ids: [String: String]

    private static let idsKey = "latestModelIDs"
    private static let checkedKey = "modelsCheckedAt"
    private static let refreshInterval: TimeInterval = 24 * 60 * 60

    private init() {
        ids = UserDefaults.standard.dictionary(forKey: Self.idsKey) as? [String: String] ?? [:]
    }

    func label(for family: ModelFamily, provider: Provider) -> String {
        let id = ids[Self.key(family, provider)] ?? (provider == .apiKey ? family.fallbackID : nil)
        let version = id.map { " " + ModelFamily.version(of: $0) } ?? ""
        return "\(family.name)\(version) — \(family.note)"
    }

    func apiModelID(for family: ModelFamily) -> String {
        ids[Self.key(family, .apiKey)] ?? family.fallbackID
    }

    /// Gọi từ thread bất kỳ.
    func record(_ id: String, family: ModelFamily, provider: Provider) {
        DispatchQueue.main.async {
            let key = Self.key(family, provider)
            guard self.ids[key] != id else { return }
            self.ids[key] = id
            UserDefaults.standard.set(self.ids, forKey: Self.idsKey)
        }
    }

    /// Hỏi API tối đa một lần mỗi ngày, chạy nền để không làm chậm lần dịch.
    func refreshIfNeeded(apiKey: String) {
        let defaults = UserDefaults.standard
        let elapsed = Date().timeIntervalSince1970 - defaults.double(forKey: Self.checkedKey)
        guard !apiKey.isEmpty, elapsed > Self.refreshInterval else { return }
        Task {
            guard let available = try? await ClaudeClient.modelIDs(apiKey: apiKey) else { return }
            for family in ModelFamily.allCases {
                if let id = family.latest(in: available) { record(id, family: family, provider: .apiKey) }
            }
            defaults.set(Date().timeIntervalSince1970, forKey: Self.checkedKey)
        }
    }

    private static func key(_ family: ModelFamily, _ provider: Provider) -> String {
        "\(provider.rawValue).\(family.rawValue)"
    }
}
