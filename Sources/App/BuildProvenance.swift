import Foundation

/// Immutable source/build identity embedded by the exact-SHA CI workflow.
struct BuildProvenance: Equatable {
    let gitSHA: String
    let builtAtUTC: String
    let isDirty: Bool

    static var current: BuildProvenance {
        BuildProvenance(infoDictionary: Bundle.main.infoDictionary ?? [:])
    }

    init(infoDictionary: [String: Any]) {
        gitSHA = infoDictionary["ComuxGitSHA"] as? String ?? "unknown"
        builtAtUTC = infoDictionary["ComuxBuildUTC"] as? String ?? "unknown"
        isDirty = (infoDictionary["ComuxGitDirty"] as? NSNumber)?.boolValue
            ?? (infoDictionary["ComuxGitDirty"] as? Bool)
            ?? (infoDictionary["ComuxGitDirty"] as? String).map { $0 != "false" }
            ?? true
    }

    var shortSHA: String {
        guard gitSHA != "unknown" else { return gitSHA }
        return String(gitSHA.prefix(12))
    }
}
