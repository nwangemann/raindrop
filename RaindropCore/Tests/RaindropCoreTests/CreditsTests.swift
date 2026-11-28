import Testing

@testable import RaindropCore

@Test func everySourceThatRequiresCreditIsCredited() {
    let names = AboutText.credits.map(\.name)
    // GeoNames and GEOGLOWS are CC BY: leaving either out would break their licence.
    #expect(names.contains("GeoNames"))
    #expect(names.contains("GEOGLOWS"))
    #expect(AboutText.credits.first { $0.name == "GEOGLOWS" }?.use.contains("TDX-Hydro") == true)
    #expect(Set(names).count == names.count)
}

@Test func creditsAreCompleteAndLinkOverHTTPS() {
    for credit in AboutText.credits {
        #expect(!credit.use.isEmpty)
        #expect(!credit.licence.isEmpty)
        #expect(credit.url.scheme == "https")
        #expect(credit.url.host?.isEmpty == false)
    }
    #expect(!AboutText.summary.isEmpty)
    #expect(AboutText.caveats.count >= 2)
}
