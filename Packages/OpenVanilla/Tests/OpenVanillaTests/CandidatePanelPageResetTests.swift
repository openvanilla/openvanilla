// Regression tests for a user-reported bug with the Quick (速成, simplex.cin)
// input method:
//
//   1. Compose a Quick code whose candidates span several pages; page down
//      to page 2 and select a candidate there.
//   2. Compose the next character. The new candidate panel must start at
//      the first page. Instead, it initially opened below the first page.
//
// The panel-level tests replicate OVIMTableBasedContext::compose()'s call
// sequence on the real OVOneDimensionalCandidatePanelImpl. The engine-level
// tests drive the real OVIMTableBasedContext loaded from simplex.cin with
// keystrokes, mirroring OVInputMethodController::handleOVKey.

import Foundation
import Testing

import PanelTestSupport

// The candidate panel is backed by AppKit windows, so these tests must run
// on the main thread.
@MainActor
@Suite("Test that the candidate panel starts a new composition at the first page")
struct CandidatePanelPageResetTests {

    private static func cinPath(_ name: String) -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // OpenVanillaTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // OpenVanilla (package)
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("DataTables")
            .appendingPathComponent(name)
            .path
    }

    private static let candidatesPerPage = 9  // simplex.cin uses "%selkey 123456789"

    /// Waits while keeping the main run loop alive, so AppKit window and
    /// scroll animations can complete.
    private func pump(_ interval: TimeInterval) {
        let deadline = Date().addingTimeInterval(interval)
        while Date() < deadline {
            RunLoop.main.run(mode: .default, before: deadline)
        }
    }

    private func labels() -> [String] {
        (1...Self.candidatesPerPage).map { "\($0)" }
    }

    /// Replicates one OVIMTableBasedContext::compose() update.
    private func compose(_ driver: OVPanelTestDriver, candidates: [String]) {
        driver.setCandidates(candidates)
        driver.setCandidateKeysAndLabels(labels())
        driver.updateDisplay()
        driver.show()
        driver.yieldToCandidateEventHandler()
    }

    private func send(_ driver: OVPanelTestDriver, _ scalar: UnicodeScalar) -> Int {
        Int(driver.sendKeyCode(Int32(scalar.value)))
    }

    // MARK: - Panel-level tests

    @Test("Vertical panel: paging to page 2 of a previous composition must not affect the next one")
    func testVerticalPanelNextCompositionStartsAtFirstPage() {
        let driver = OVPanelTestDriver(verticalPanel: true)

        // Session 1: a Quick code whose candidates span several pages.
        compose(driver, candidates: (0..<30).map { "A\($0)" })
        pump(0.5)

        // Page down to page 2, then select the third candidate on that page.
        // (Space is a default next-page key; "3" is a candidate key.)
        #expect(send(driver, " ") == 0)  // Handled
        #expect(send(driver, "3") == 1)  // CandidateSelected
        pump(0.5)

        // Session 2: the next character, a shorter but still multi-page list.
        compose(driver, candidates: (0..<12).map { "B\($0)" })
        pump(0.5)

        // The new panel must highlight the first candidate on the first page,
        // and the first candidate visually at the top of the panel must be
        // candidate 0 of the new list.
        #expect(driver.highlightIndexValue == 0)
        #expect(driver.pageValue == 0)
        #expect(driver.firstVisibleIndexValue == 0)
    }

    @Test("Horizontal panel: paging to page 2 of a previous composition must not affect the next one")
    func testHorizontalPanelNextCompositionStartsAtFirstPage() {
        let driver = OVPanelTestDriver(verticalPanel: false)

        compose(driver, candidates: (0..<30).map { "A\($0)" })
        pump(0.5)

        #expect(send(driver, " ") == 0)  // Handled
        #expect(send(driver, "3") == 1)  // CandidateSelected
        pump(0.5)

        compose(driver, candidates: (0..<12).map { "B\($0)" })
        pump(0.5)

        #expect(driver.highlightIndexValue == 0)
        #expect(driver.pageValue == 0)
        #expect(driver.firstVisibleIndexValue == 0)
    }

    @Test("Paging within one composition still works (vertical, highlight math)")
    func testVerticalPanelPagingWithinOneCompositionStillWorks() {
        let driver = OVPanelTestDriver(verticalPanel: true)

        compose(driver, candidates: (0..<30).map { "A\($0)" })
        pump(0.5)

        #expect(send(driver, " ") == 0)  // Handled, page 2
        pump(0.3)
        #expect(driver.pageValue == 1)
        #expect(driver.highlightIndexValue == 9)

        #expect(send(driver, " ") == 0)  // Handled, page 3
        pump(0.3)
        #expect(driver.pageValue == 2)
        #expect(driver.highlightIndexValue == 18)

        // Selecting with a candidate key must be accepted (CandidateSelected).
        // On the vertical panel, key labels map relative to the visible area,
        // which depends on live scroll state, so we don't assert an exact
        // index here (the horizontal test below covers the exact mapping).
        #expect(send(driver, "2") == 1)  // CandidateSelected
    }

    @Test("Paging within one composition still works (horizontal, exact key mapping)")
    func testHorizontalPanelPagingWithinOneCompositionStillWorks() {
        let driver = OVPanelTestDriver(verticalPanel: false)

        compose(driver, candidates: (0..<30).map { "A\($0)" })
        pump(0.5)

        #expect(send(driver, " ") == 0)  // Handled, page 2
        #expect(driver.pageValue == 1)
        #expect(driver.highlightIndexValue == 9)

        #expect(send(driver, " ") == 0)  // Handled, page 3
        #expect(driver.pageValue == 2)
        #expect(driver.highlightIndexValue == 18)

        // On the horizontal panel, key labels map deterministically to the
        // current page's candidates: "2" on page 3 is candidate 19.
        #expect(send(driver, "2") == 1)  // CandidateSelected
        #expect(driver.highlightIndexValue == 19)
    }

    // MARK: - Engine-level tests (real Quick/速成 over simplex.cin)

    /// Drives the real OVIMTableBasedContext for simplex.cin:
    /// "kk" (17 candidates, two pages), page down, select "3" on page 2
    /// (which commits), then start the next composition "a"/"aa" and assert
    /// every newly opened panel starts at the first page.
    @Test("Quick engine (vertical): selecting on page 2 must not push the next composition off page 1", .timeLimit(.minutes(1)))
    func testQuickEngineVerticalNextCompositionStartsAtFirstPage() {
        let driver = OVPanelTestDriver(verticalPanel: true)
        defer { driver.dispose() }
        guard driver.loadTableBasedEngineFromCINFile(atPath: Self.cinPath("simplex.cin")) else {
            Issue.record("failed to load simplex.cin")
            return
        }

        // Type the two-letter Quick code "kk" (17 candidates, two pages).
        // With the Simplex defaults the panel only opens once the code is
        // complete (ComposeWhileTyping is off).
        for u in "kk".utf8 {
            #expect(Int(driver.engineSendKeyCode(Int32(u))) == 3)
        }
        pump(0.5)
        #expect(driver.engineHighlightIndex == 0)
        #expect(driver.firstVisibleIndexValue == 0)

        // Page down to page 2 (space), then select the 3rd candidate there
        // ("3" -> global index 11), which commits the selection.
        #expect(Int(driver.engineSendKeyCode(32)) == 3)
        pump(0.3)
        #expect(driver.engineHighlightIndex == 9)

        #expect(Int(driver.engineSendKeyCode(51)) == 1)  // committed
        #expect(!driver.takeEngineCommit().isEmpty)
        pump(0.5)

        // Start the next composition "aa" (12 candidates, two pages). The
        // panel must sit on the first page, not on the previous
        // composition's page 2.
        for u in "aa".utf8 {
            #expect(Int(driver.engineSendKeyCode(Int32(u))) == 3)
        }
        pump(0.5)
        #expect(driver.engineHighlightIndex == 0)
        #expect(driver.firstVisibleIndexValue == 0)
    }

    @Test("Quick engine (horizontal): selecting on page 2 must not push the next composition off page 1", .timeLimit(.minutes(1)))
    func testQuickEngineHorizontalNextCompositionStartsAtFirstPage() {
        let driver = OVPanelTestDriver(verticalPanel: false)
        defer { driver.dispose() }
        guard driver.loadTableBasedEngineFromCINFile(atPath: Self.cinPath("simplex.cin")) else {
            Issue.record("failed to load simplex.cin")
            return
        }

        // "kk": the panel opens once the code is complete.
        for u in "kk".utf8 {
            #expect(Int(driver.engineSendKeyCode(Int32(u))) == 3)
        }
        pump(0.5)
        #expect(driver.engineHighlightIndex == 0)
        #expect(driver.pageValue == 0)

        #expect(Int(driver.engineSendKeyCode(32)) == 3)
        pump(0.3)
        #expect(driver.engineHighlightIndex == 9)

        #expect(Int(driver.engineSendKeyCode(51)) == 1)
        #expect(!driver.takeEngineCommit().isEmpty)
        pump(0.5)

        // The next composition must start on page 1.
        for u in "aa".utf8 {
            #expect(Int(driver.engineSendKeyCode(Int32(u))) == 3)
        }
        pump(0.5)
        #expect(driver.engineHighlightIndex == 0)
        #expect(driver.pageValue == 0)
    }
}
