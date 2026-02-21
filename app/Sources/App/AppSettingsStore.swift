import Foundation

final class AppSettingsStore {
    private enum Keys {
        static let pasteMode = "stmd.settings.pasteMode"
    }

    private let userDefaults: UserDefaults
    private let dotEnvStore: DotEnvConfigStore

    init(
        userDefaults: UserDefaults = .standard,
        dotEnvStore: DotEnvConfigStore = DotEnvConfigStore()
    ) {
        self.userDefaults = userDefaults
        self.dotEnvStore = dotEnvStore
    }

    var dotEnvPath: URL {
        dotEnvStore.dotEnvPath
    }

    func load() -> AppSettings {
        let envValues = dotEnvStore.loadValues(keys: FormatterEnvKeys.managed)

        let pasteMode = PasteMode(rawValue: userDefaults.string(forKey: Keys.pasteMode) ?? "")
            ?? .defaultMode

        return AppSettings(
            pasteMode: pasteMode,
            formatterModel: envValues[FormatterEnvKeys.model]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? envValues[FormatterEnvKeys.model] ?? AppSettings.defaultFormatterModel
                : AppSettings.defaultFormatterModel,
            formatterAPIBase: envValues[FormatterEnvKeys.apiBase] ?? "",
            formatterAPIKey: envValues[FormatterEnvKeys.apiKey] ?? ""
        )
    }

    func save(_ settings: AppSettings) throws {
        userDefaults.set(settings.pasteMode.rawValue, forKey: Keys.pasteMode)

        let formatterValues: [String: String] = [
            FormatterEnvKeys.model: settings.formatterModel,
            FormatterEnvKeys.apiBase: settings.formatterAPIBase,
            FormatterEnvKeys.apiKey: settings.formatterAPIKey,
        ]

        try dotEnvStore.update(values: formatterValues)
    }
}
