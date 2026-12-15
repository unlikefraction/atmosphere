import Foundation

/// A backend owns one event stream, even when it offers several models.
enum AssistantProvider: String, CaseIterable, Sendable {
    case openAI
    case anthropic

    var name: String { self == .openAI ? "OpenAI" : "Anthropic" }
    var next: Self { self == .openAI ? .anthropic : .openAI }
    var defaultModel: AssistantModel { self == .openAI ? .latestAstra : .latestOpus }
}

/// Store a rolling choice separately from the concrete version it resolves to.
struct AssistantModel: Hashable, Sendable {
    let provider: AssistantProvider
    let id: String

    static let effort = "high"
    static let latestAstra = Self(provider: .openAI, id: "latest-astra")
    // Claude Code resolves its family alias when it starts a session.
    static let latestOpus = Self(provider: .anthropic, id: "opus")

    var title: String {
        if self == .latestAstra { return "Latest Astra" }
        if self == .latestOpus { return "Latest Opus" }

        if let match = id.wholeMatch(of: #/gpt-([0-9]+(?:\.[0-9]+)*)-([a-z]+)/#) {
            return "GPT‑\(match.1) \(match.2.capitalized)"
        }
        if let match = id.wholeMatch(of: #/claude-([a-z]+)-([0-9]+(?:-[0-9]+)?)(?:\[1m\])?/#) {
            let version = match.2.replacingOccurrences(of: "-", with: ".")
            return "Claude \(match.1.capitalized) \(version)"
        }
        return id
    }

    /// Restrict saved choices to model identifiers, never arbitrary CLI flags.
    static func version(_ id: String, for provider: AssistantProvider) -> Self? {
        let prefix = provider == .openAI ? "gpt-" : "claude-"
        guard id.hasPrefix(prefix),
              id.wholeMatch(of: #/[a-z0-9]+(?:-[a-z0-9.]+)+(?:\[1m\])?/#) != nil else { return nil }
        return Self(provider: provider, id: id)
    }

    static func newestAstra(in models: [Self]) -> Self? {
        models.filter {
            $0.provider == .openAI &&
                $0.id.wholeMatch(of: #/gpt-[0-9]+(?:\.[0-9]+)*-astra/#) != nil
        }.max { $0.id.compare($1.id, options: .numeric) == .orderedAscending }
    }
}

/// The startup provider and each provider's preferred model are independent.
/// A temporary selection changes neither.
struct AssistantModelPreference {
    static let defaultStorageKey = "assistantModel"

    private let userDefaults: UserDefaults
    private let storageKey: String

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = Self.defaultStorageKey
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
    }

    func value() -> AssistantModel {
        let saved = userDefaults.string(forKey: storageKey) ?? ""
        // Previous releases stored "gptTerra" or "claudeOpus".
        let provider = AssistantProvider(rawValue: saved) ?? (saved == "claudeOpus" ? .anthropic : .openAI)
        return model(for: provider)
    }

    func model(for provider: AssistantProvider) -> AssistantModel {
        guard let id = userDefaults.string(forKey: "\(storageKey).\(provider.rawValue)"),
              let model = AssistantModel.version(id, for: provider) else {
            return provider.defaultModel
        }
        return model
    }

    func save(_ model: AssistantModel) {
        let key = "\(storageKey).\(model.provider.rawValue)"
        if model == model.provider.defaultModel {
            userDefaults.removeObject(forKey: key)
        } else {
            userDefaults.set(model.id, forKey: key)
        }
        userDefaults.set(model.provider.rawValue, forKey: storageKey)
    }
}
