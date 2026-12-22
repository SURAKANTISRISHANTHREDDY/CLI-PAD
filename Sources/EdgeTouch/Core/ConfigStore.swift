import Foundation
import EdgeTouchCore

struct ConfigStore {
    let directory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("EdgeTouch")

    private var file: URL { directory.appendingPathComponent("config.json") }

    func load() -> AppConfig {
        let rawVersion = (try? Data(contentsOf: file))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            .flatMap { $0["configVersion"] as? Int }
        let loaded = JSONFile.load(AppConfig.self, from: file) ?? AppConfig()
        if let rawVersion, rawVersion < AppConfig.currentVersion {
            save(loaded)
        } else if rawVersion == nil, FileManager.default.fileExists(atPath: file.path) {
            save(loaded)
        }
        return loaded
    }

    func save(_ config: AppConfig) { JSONFile.save(config, to: file) }
}
