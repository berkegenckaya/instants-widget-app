import Testing
@testable import InstantsKit
import Foundation

@Test func profileDecodesSupabaseSnakeCaseKeys() throws {
    let json = """
    {
        "id": "9d1b6b0a-1b8e-4f34-9b0a-0f1e2d3c4b5a",
        "username": "berke",
        "display_name": "Berke",
        "avatar_url": null,
        "created_at": "2026-09-22T10:00:00Z"
    }
    """.data(using: .utf8)!

    let decoder = JSONDecoder.instantsDecoder
    let profile = try decoder.decode(Profile.self, from: json)

    #expect(profile.username == "berke")
    #expect(profile.displayName == "Berke")
    #expect(profile.avatarURL == nil)
}
