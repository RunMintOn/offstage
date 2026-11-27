import CoreGraphics
import Testing
@testable import OffstageHost

struct DisplayCornerTests {
    private let size = CGSize(width: 1920, height: 1080)

    @Test func eachChoiceTouchesTheNamedCornerOfOneScreen() {
        let screens = [CGRect(x: 0, y: 0, width: 1728, height: 1117)]

        #expect(DisplayCorner.topLeft.origin(for: size, beside: screens) == CGPoint(x: -1920, y: -1080))
        #expect(DisplayCorner.topRight.origin(for: size, beside: screens) == CGPoint(x: 1728, y: -1080))
        #expect(DisplayCorner.bottomLeft.origin(for: size, beside: screens) == CGPoint(x: -1920, y: 1117))
        #expect(DisplayCorner.bottomRight.origin(for: size, beside: screens) == CGPoint(x: 1728, y: 1117))
    }

    @Test func staggeredDisplaysUseARealOuterCornerWithoutSharingAnEdge() {
        let screens = [
            CGRect(x: 0, y: 0, width: 1728, height: 1117),
            CGRect(x: -1280, y: 300, width: 1280, height: 800),
            CGRect(x: -1280, y: -500, width: 1280, height: 800),
            CGRect(x: 350, y: -900, width: 900, height: 900),
        ]

        #expect(DisplayCorner.topLeft.origin(for: size, beside: screens) == CGPoint(x: -3200, y: -1580))
        #expect(DisplayCorner.bottomLeft.origin(for: size, beside: screens) == CGPoint(x: -3200, y: 1100))
        #expect(DisplayCorner.topRight.origin(for: size, beside: screens) == CGPoint(x: 1728, y: -1080))
    }
}
