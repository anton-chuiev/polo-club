import Foundation

/// South African mobile numbers — the only ones the club issues memberships to.
enum PhoneNumber {
    /// `082 000 0001`, `82 000 0001` or `+27 82 000 0001` (spaces, dashes and brackets ignored) → `+27820000001`.
    /// `nil` for anything that isn't nine digits after the country code.
    static func normalized(_ input: String) -> String? {
        let compact = input.filter { !" -()".contains($0) }
        let national: Substring
        if compact.hasPrefix("+27") {
            national = compact.dropFirst(3)
        } else if compact.hasPrefix("0") {
            national = compact.dropFirst()
        } else {
            national = Substring(compact)
        }
        guard national.count == 9,
              national.allSatisfy({ $0.isASCII && $0.isNumber }),
              national.first != "0"
        else { return nil }
        return "+27" + national
    }
}
