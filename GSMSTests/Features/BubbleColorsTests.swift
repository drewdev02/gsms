import Testing
@testable import GSMS

struct BubbleColorsTests {
    /// Approximate controlBackgroundColor in dark mode.
    private static let darkWindow = BubbleColors.RGB(red: 0.118, green: 0.118, blue: 0.118)
    private static let lightWindow = BubbleColors.RGB.white

    private static let fillCases: [(usesRCS: Bool, failed: Bool)] = [
        (true, false), (false, false), (true, true), (false, true),
    ]

    @Test func outgoingTextMeetsAAInStandardContrast() {
        for fillCase in Self.fillCases {
            let fill = BubbleColors.outgoingFill(
                usesRCS: fillCase.usesRCS,
                failed: fillCase.failed,
                increasedContrast: false
            )
            #expect(BubbleColors.RGB.white.contrastRatio(with: fill) >= 4.5)
        }
    }

    @Test func outgoingTextMeetsAAAWithIncreasedContrast() {
        for fillCase in Self.fillCases {
            let fill = BubbleColors.outgoingFill(
                usesRCS: fillCase.usesRCS,
                failed: fillCase.failed,
                increasedContrast: true
            )
            #expect(BubbleColors.RGB.white.contrastRatio(with: fill) >= 7)
        }
    }

    @Test func quotePreviewInsideOutgoingBubbleMeetsContrastTargets() {
        for fillCase in Self.fillCases {
            for increased in [false, true] {
                let fill = BubbleColors.outgoingFill(
                    usesRCS: fillCase.usesRCS,
                    failed: fillCase.failed,
                    increasedContrast: increased
                )
                let inset = BubbleColors.outgoingInsetFill(over: fill)
                let target: Double = increased ? 7 : 4.5
                #expect(BubbleColors.RGB.white.contrastRatio(with: inset) >= target)
            }
        }
    }

    @Test func failedFooterTextMeetsContrastOnBothAppearances() {
        #expect(BubbleColors.failedTextLight.standard.contrastRatio(with: Self.lightWindow) >= 4.5)
        #expect(BubbleColors.failedTextDark.standard.contrastRatio(with: Self.darkWindow) >= 4.5)
        #expect(BubbleColors.failedTextLight.increasedContrast.contrastRatio(with: Self.lightWindow) >= 7)
        #expect(BubbleColors.failedTextDark.increasedContrast.contrastRatio(with: Self.darkWindow) >= 7)
    }

    @Test func rcsAndSMSFillsAreDifferentHues() {
        let rcs = BubbleColors.outgoingFill(usesRCS: true, failed: false, increasedContrast: false)
        let sms = BubbleColors.outgoingFill(usesRCS: false, failed: false, increasedContrast: false)
        #expect(rcs != sms)
    }
}
