import Foundation
import PoloData
import PoloMockServer
import Testing

struct AccountRepositoryTests {
    @Test("The export reaches the member byte for byte, without being parsed")
    func exportPassesBytesThrough() async throws {
        let document = "{\n  \"member\" : { \"fullName\" : \"Thandi Mokoena\" }\n}"
        let stub = StubbedClient { _ in MockResponse(status: 200, json: document) }

        let data = try await AccountRepository(api: stub.client).exportData()

        #expect(data == Data(document.utf8))
        let request = try #require(await stub.request)
        #expect(request.method == "GET")
        #expect(request.path == "/members/me/export")
    }

    @Test("Deleting the account sends DELETE to the member")
    func deleteSendsDelete() async throws {
        let stub = StubbedClient { _ in .noContent }

        try await AccountRepository(api: stub.client).deleteAccount()

        let request = try #require(await stub.request)
        #expect(request.method == "DELETE")
        #expect(request.path == "/members/me")
    }
}
