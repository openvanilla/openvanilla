// OVPanelTestDriver.h
//
// Test support: drives the real OVOneDimensionalCandidatePanelImpl (the
// candidate panel wrapper used by OpenVanilla's input methods) in the same
// sequence OVIMTableBasedContext uses during composition, so that regressions
// like a new composition opening on a previous composition's candidate page
// can be caught from Swift tests.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface OVPanelTestDriver : NSObject

- (instancetype)initWithVerticalPanel:(BOOL)vertical;

- (void)setCandidates:(NSArray<NSString *> *)candidates;
- (void)setCandidateKeysAndLabels:(NSArray<NSString *> *)labels;
- (void)updateDisplay;
- (void)show;
- (void)hide;
- (void)yieldToCandidateEventHandler;
- (void)cancelEventHandler;
- (void)reset;

// Sends a key to the panel, the way OVInputMethodController does when the
// panel is in control. Returns the panel's KeyHandlerResult as an integer
// (0=Handled, 1=CandidateSelected, 2=Canceled, 3=NonCandidatePanelKeyReceived,
// 4=Invalid), or -1 if the panel is not in control.
- (NSInteger)sendKeyCode:(int)characterCode;

// The currently highlighted candidate index in the candidate list.
@property (readonly, nonatomic) NSUInteger highlightIndexValue;

// The candidate index the first key label currently maps to, i.e. the first
// candidate visually displayed at the top of the panel.
@property (readonly, nonatomic) NSUInteger firstVisibleIndexValue;

@property (readonly, nonatomic) NSUInteger pageValue;

// Drives the real OVIMTableBasedContext (the engine behind Quick/速成),
// loaded from a .cin file, with a live OVPanelTestDriver panel, exactly the
// way OVInputMethodController does: composing a reading, selecting via a
// candidate key, and letting the engine compose the next reading.
//
// These are intentionally C functions (not methods) because the C++ OVKey
// type cannot appear in an Objective-C method signature.

// Loads the table-based engine from the .cin file at path. Pass nil to
// release it. Returns NO on load failure.
- (BOOL)loadTableBasedEngineFromCINFileAtPath:(NSString *)path;

// Releases the engine if still alive.
- (void)dispose;

// Sends a keystroke (character code, e.g. 'a') to the engine through the
// same two-phase dispatch used by OVInputMethodController::handleOVKey:
// the engine consumes the key first, then the panel gets to control it.
// Returns the controller's OVKeyHandlingResult as an integer
// (0=NotConsumed, 1=Empty, 2=Rejected, 3=Handled, 4=Deferred).
- (NSInteger)engineSendKeyCode:(int)characterCode;

// The engine's committed text since the last call (UTF-8).
- (NSString *)takeEngineCommit;

// The candidate index currently highlighted in the live panel, from the
// engine's point of view, or NSNotFound when no composition is active.
@property (readonly, nonatomic) NSUInteger engineHighlightIndex;

@end

NS_ASSUME_NONNULL_END
