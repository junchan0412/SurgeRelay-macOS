import Foundation

struct SharedModuleRegistryStatus: Equatable, Sendable {
    var isEnabled: Bool
    var directoryPath: String
    var deviceID: UUID?
    var deviceCount: Int
    var mergedModuleCount: Int
    var conflictCount: Int
    var isIncomplete: Bool
    var lastError: String?

    static let disabled = SharedModuleRegistryStatus(
        isEnabled: false,
        directoryPath: "",
        deviceID: nil,
        deviceCount: 0,
        mergedModuleCount: 0,
        conflictCount: 0,
        isIncomplete: false,
        lastError: nil
    )
}
