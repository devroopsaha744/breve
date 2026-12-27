import Testing
@testable import BreveCore

@Suite struct TextPolishTests {
    @Test(arguments: [
        ("I was, um, thinking about it.", "I was thinking about it."),
        ("Um, hello there.", "Hello there."),
        ("Done. Uh, next one.", "Done. Next one."),
        ("Done. Um. Next one.", "Done. Next one."),
        ("I think, uhm.", "I think."),
        ("Um. Uh.", ""),
        ("The umbrella said uh-huh.", "The umbrella said uh-huh."),
    ])
    func fillers(raw: String, clean: String) {
        #expect(TextPolish(removeFillers: true).apply(to: raw) == clean)
    }

    @Test func fillersStayWhenOff() {
        #expect(TextPolish().apply(to: "Um, gegen um acht.") == "Um, gegen um acht.")
    }

    @Test func capitalizesTheStartButKeepsYourSpelling() {
        #expect(TextPolish().apply(to: "so I think") == "So I think")
        #expect(TextPolish(replacements: [.init(heard: "cube control", written: "kubectl")]).apply(to: "cube control works") == "kubectl works")
    }

    @Test func breaks() {
        let polish = TextPolish(spokenBreaks: true)
        #expect(polish.apply(to: "Hi Sam, new paragraph, thanks for this. New line. see you") == "Hi Sam\n\nThanks for this.\nSee you")
    }

    @Test func replacements() {
        let polish = TextPolish(replacements: [
            .init(heard: "cube control", written: "kubectl"),
            .init(heard: "price", written: "$1"),
            .init(heard: " ", written: "x"),
        ])
        #expect(polish.apply(to: "Run Cube Control, prices and price.") == "Run kubectl, prices and $1.")
    }
}
