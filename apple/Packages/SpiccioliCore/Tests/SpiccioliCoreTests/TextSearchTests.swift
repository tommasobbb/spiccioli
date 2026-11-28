import Testing

@testable import SpiccioliCore

struct TextSearchTests {
    @Test(arguments: ["intesa", "INTESA", "sanpaolo", "  Intesa   Sanpaolo ", "esa san"])
    func aPartOfTheNameFindsIt(_ query: String) {
        #expect(TextSearch.matches("Intesa Sanpaolo", query: query))
    }

    @Test(arguments: ["caffe", "CAFFÈ", "càffé"])
    func accentsDoNotCount(_ query: String) {
        #expect(TextSearch.matches("Caffè Nero", query: query))
    }

    @Test(arguments: ["", " ", "\n"])
    func aBlankQueryMatchesEverything(_ query: String) {
        #expect(TextSearch.matches("FinecoBank", query: query))
    }

    @Test(arguments: ["fineco", "unicredito", "credit x"])
    func whatIsNotInTheNameDoesNotMatch(_ query: String) {
        #expect(!TextSearch.matches("UniCredit", query: query))
    }
}
