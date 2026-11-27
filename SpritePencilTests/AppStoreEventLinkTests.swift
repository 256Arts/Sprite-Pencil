import Foundation
import Testing
@testable import Sprite_Pencil

struct AppStoreEventLinkTests {

    @Test func parsesTitleAndDestination() throws {
        let url = URL(string: "https://www.256arts.com/spritepencil/appstoreevent?title=New%20Tools&destination=palettes")!
        let link = try #require(AppStoreEventLink(url: url))

        #expect(link.title == "New Tools")
        #expect(link.destination == .palettes)
    }

    @Test func barePathHasNoTitleOrDestination() throws {
        let url = URL(string: "https://www.256arts.com/spritepencil/appstoreevent")!
        let link = try #require(AppStoreEventLink(url: url))

        #expect(link.title == nil)
        #expect(link.destination == nil)
    }

    @Test func unknownDestinationFallsBackToNilRatherThanFailing() throws {
        let url = URL(string: "https://www.256arts.com/spritepencil/appstoreevent?destination=somethingNew")!
        let link = try #require(AppStoreEventLink(url: url))

        #expect(link.destination == nil)
    }

    @Test func duplicateParamsKeepTheLastOne() throws {
        let url = URL(string: "https://www.256arts.com/spritepencil/appstoreevent?destination=settings&destination=help&title=A&title=B")!
        let link = try #require(AppStoreEventLink(url: url))

        #expect(link.destination == .help)
        #expect(link.title == "B")
    }

    @Test func blankTitleIsNilNotEmptyString() throws {
        let url = URL(string: "https://www.256arts.com/spritepencil/appstoreevent?title=%20&destination=settings")!
        let link = try #require(AppStoreEventLink(url: url))

        #expect(link.title == nil)
        #expect(link.destination == .settings)
    }

    @Test func wrongDomainIsRejected() {
        let url = URL(string: "https://evil.example.com/spritepencil/appstoreevent?destination=palettes")!

        #expect(AppStoreEventLink(url: url) == nil)
    }

    @Test func wrongPathIsRejected() {
        let url = URL(string: "https://www.256arts.com/spritepencil/somethingElse?destination=palettes")!

        #expect(AppStoreEventLink(url: url) == nil)
    }

    @Test func unrelatedURLIsRejected() {
        let url = URL(string: "spritepencil://importfromapp")!

        #expect(AppStoreEventLink(url: url) == nil)
    }

}
