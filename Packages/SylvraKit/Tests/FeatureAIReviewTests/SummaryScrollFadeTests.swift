import Foundation
import Testing

@testable import FeatureAIReview

struct SummaryScrollFadeTests {
    /// Regression: the expanded summary dimmed its first line although nothing was above it.
    @Test func fadesOnlyTheEdgesWithTextBeyondThem() {
        let atTop = ScrollFade.Edges(offset: 0, visible: 220, content: 400)
        #expect(atTop == ScrollFade.Edges(top: false, bottom: true))
        let inTheMiddle = ScrollFade.Edges(offset: 90, visible: 220, content: 400)
        #expect(inTheMiddle == ScrollFade.Edges(top: true, bottom: true))
        let atTheEnd = ScrollFade.Edges(offset: 180, visible: 220, content: 400)
        #expect(atTheEnd == ScrollFade.Edges(top: true, bottom: false))
        let fits = ScrollFade.Edges(offset: 0, visible: 120, content: 120)
        #expect(fits == ScrollFade.Edges())
    }
}
