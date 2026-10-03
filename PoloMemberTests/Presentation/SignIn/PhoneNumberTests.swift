import Testing
@testable import PoloMember

@MainActor
struct PhoneNumberTests {
    @Test(
        "South African mobile numbers in common formats are normalised",
        arguments: ["082 000 0001", "0820000001", "82 000 0001", "+27 82 000 0001", "+27820000001", "(082) 000-0001"]
    )
    func normalisesCommonFormats(input: String) {
        #expect(PhoneNumber.normalized(input) == "+27820000001")
    }

    @Test(
        "Anything that isn't nine digits after the country code is rejected",
        arguments: ["", "082 000 000", "082 000 00011", "+44 7700 900123", "27820000001", "+27 082 000 0001", "082 000 OO01", "٠٨٢٠٠٠٠٠٠١"]
    )
    func rejectsInvalidNumbers(input: String) {
        #expect(PhoneNumber.normalized(input) == nil)
    }
}
