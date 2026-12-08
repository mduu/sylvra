import Foundation
import Testing

@testable import FeatureAIReview

/// `.github/sylvra.yml`: what a team sets for everyone reviewing its repository.
struct TeamSettingsTests {
    static let full = """
        # Sylvra team settings
        bar: very-strict
        fix:
          maxRounds: 5
          minors: all   # every minor
        hints:
          - "Migrations stay backwards compatible: old code runs against the new schema"
          - Money is never a Double
        ignore: ["**/Generated/**", '*.snap', Vendor/]
        focus:
          - Billing/**
        ratingComment:
          mode: auto-own
        language: German
        """

    @Test func readsEverySetting() {
        let settings = TeamSettings.parse(Self.full)
        #expect(settings.problems.isEmpty)
        #expect(settings.bar == .veryStrict)
        #expect(settings.fixMaxRounds == 5)
        #expect(settings.fixMinors == .all)
        #expect(
            settings.hints == [
                "Migrations stay backwards compatible: old code runs against the new schema", "Money is never a Double",
            ])
        #expect(settings.ignore == ["**/Generated/**", "*.snap", "Vendor/"])
        #expect(settings.focus == ["Billing/**"])
        #expect(settings.ratingComment == .autoOwn)
        #expect(settings.language == "German")
    }

    @Test func theTemplateReadsBackWithoutProblems() {
        let settings = TeamSettings.parse(TeamSettings.template(bar: .strict, language: "English"))
        #expect(settings.problems.isEmpty)
        #expect(settings.bar == .strict)
        #expect(settings.fixMinors == .important)
        #expect(settings.ratingComment == .ask)
        #expect(settings.hints.isEmpty)
    }

    @Test func saysWhatItCouldntRead() {
        let settings = TeamSettings.parse(
            """
            bar: relaxed
            fix:
              maxRounds: 99
              colour: blue
            models: opus
            """)
        #expect(
            settings.problems == [
                "bar: 'relaxed' is not one of lenient, standard, strict, very-strict",
                "fix.colour: unknown setting", "fix.maxRounds: '99' is not a number from 1 to 10",
                "models: unknown setting",
            ])
        #expect(TeamSettings.parse("bar strict").problems == ["Line 1: expected 'key: value'"])
        #expect(TeamSettings.parse("bar: strict\n   fix: x").problems == ["Line 2: unexpected indentation"])
    }

    @Test func ignoresPathsByGlob() {
        let settings = TeamSettings.parse(Self.full)
        #expect(settings.ignores("App/Generated/Api.swift"))
        #expect(settings.ignores("Tests/__snapshots__/view.snap"))
        #expect(settings.ignores("Vendor/lib/a.c"))
        #expect(!settings.ignores("App/Vendor/a.c"))
        #expect(!settings.ignores("Billing/Invoice.swift"))
        #expect(Glob.matches("Billing/*.swift", "Billing/Invoice.swift"))
        #expect(!Glob.matches("Billing/*.swift", "Billing/Tax/Rate.swift"))
        #expect(Glob.matches("Billing/**", "Billing/Tax/Rate.swift"))
    }

    @Test func theTeamsBarIsAMinimumAndFocusBecomesAHint() {
        var settings = TeamSettings()
        settings.bar = .strict
        #expect(settings.bar(personal: .lenient) == .strict)
        #expect(settings.bar(personal: .veryStrict) == .veryStrict)
        #expect(TeamSettings().bar(personal: .standard) == .standard)
        settings.focus = ["Billing/**", "Auth/**"]
        #expect(settings.reviewHints.last?.hasSuffix("with extra care: Billing/**, Auth/**") == true)
    }
}
