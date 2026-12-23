import CoreGraphics
import Testing
@testable import MypetilCore

@Suite struct VersionTests {
    @Test func comparesNumerically() throws {
        #expect(try #require(Version("1.9.0")) < #require(Version("v1.10")))
        #expect(Version("1") == Version("1.0.0"))
        #expect(try !(#require(Version("2.0")) < #require(Version("1.9.9"))))
    }

    @Test func rejectsOtherTags() {
        for text in ["", "v", "nightly", "1.0-beta", "1..2", "1.2.3.4", "-1"] { #expect(Version(text) == nil, "\(text)") }
    }
}

@Suite struct DirectionTests {
    let left = CGRect(x: 0, y: 0, width: 100, height: 100)
    let topRight = CGRect(x: 106, y: 0, width: 100, height: 30)
    let bottomRight = CGRect(x: 106, y: 36, width: 100, height: 64)

    @Test func prefersTheLargerSharedEdge() {
        #expect(Direction.right.nearest(to: left, among: [("top", topRight), ("bottom", bottomRight)]) == "bottom")
    }

    @Test func prefersTheCloserOne() {
        let far = CGRect(x: 300, y: 0, width: 100, height: 100)
        #expect(Direction.right.nearest(to: left, among: [("far", far), ("near", topRight)]) == "near")
    }

    @Test func nothingBesideOrDiagonal() {
        #expect(Direction.left.nearest(to: left, among: [("a", topRight)]) == nil)
        #expect(Direction.down.nearest(to: topRight, among: [("a", left)]) == nil)
    }
}
