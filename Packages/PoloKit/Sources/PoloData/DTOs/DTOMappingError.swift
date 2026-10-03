import Foundation

/// A DTO decoded fine but holds a value the domain can't represent (unknown enum case, missing field).
struct DTOMappingError: Error {
    let field: String
}
