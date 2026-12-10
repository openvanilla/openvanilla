import XCTest

// The package's C++/ObjC++ targets cannot be imported directly from Swift.
// Panel-specific tests drive them through PanelTestSupport's Objective-C
// API (see CandidatePanelPageResetTests.swift).
final class OpenVanillaPlaceholderTests: XCTestCase {}
