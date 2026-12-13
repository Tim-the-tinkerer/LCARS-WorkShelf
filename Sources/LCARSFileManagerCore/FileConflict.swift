import Foundation

public enum ConflictResolution: Equatable, Sendable {
    case keepBoth
    case replace
    case skip
}