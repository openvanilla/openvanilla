// OVPanelTestDriver.mm
//
// Test support implementation. Instantiates the real
// OVOneDimensionalCandidatePanelImpl with either the vertical or the
// horizontal candidate controller and exposes a plain Objective-C API for
// Swift tests. The table-based engine methods drive the real
// OVIMTableBasedContext (Quick/速成 over simplex.cin) through the same
// two-phase (panel-first) dispatch OVInputMethodController::handleOVKey uses.

@import AppKit;
@import CandidateUI;

#import "OVPanelTestDriver.h"
#import "OVOneDimensionalCandidatePanelImpl.h"
#import "OVLoaderServiceImpl.h"
#import "OVIMTableBased.h"

using namespace OpenVanilla;

// Subclass only to expose the protected controller for introspection.
class OVTestCandidatePanelImpl : public OVOneDimensionalCandidatePanelImpl
{
public:
    OVTestCandidatePanelImpl(Class panelClass, OVLoaderService* loaderService)
        : OVOneDimensionalCandidatePanelImpl(panelClass, loaderService)
    {
    }

    VTCandidateController *controller()
    {
        return m_candidateController;
    }
};

// Minimal candidate service that always hands out the driver's own panel,
// so the engine context and the test observe the very same panel instance.
class OVTestCandidateService : public OVCandidateService
{
public:
    OVTestCandidateService(OVOneDimensionalCandidatePanelImpl* panel)
        : m_panel(panel)
    {
    }

    virtual OVOneDimensionalCandidatePanel* useOneDimensionalCandidatePanel()
    {
        return m_panel;
    }

    virtual OVOneDimensionalCandidatePanel* useHorizontalCandidatePanel()
    {
        return m_panel;
    }

    virtual OVOneDimensionalCandidatePanel* useVerticalCandidatePanel()
    {
        return m_panel;
    }

protected:
    OVOneDimensionalCandidatePanelImpl* m_panel;
};

@interface OVPanelTestDriver ()
{
    OVLoaderServiceImpl *_loaderService;
    OVTestCandidatePanelImpl *_panel;

    // The real table-based input method engine (Quick/速成), plus the text
    // buffers and commit sink that OVInputMethodController drives it with.
    OVIMTableBased *_imeTableBased;
    OVEventHandlingContext *_imeContext;
    OVTestCandidateService *_candidateService;
    OVTextBufferImpl _readingText;
    OVTextBufferImpl _composingText;
    vector<string> _commitBuffer;
}

- (void)_freeTableBased;

@end

@implementation OVPanelTestDriver

- (instancetype)initWithVerticalPanel:(BOOL)vertical
{
    self = [super init];
    if (self) {
        _loaderService = new OVLoaderServiceImpl();
        Class panelClass = vertical ? [VTVerticalCandidateController class] : [VTHorizontalCandidateController class];
        _panel = new OVTestCandidatePanelImpl(panelClass, _loaderService);
    }
    return self;
}

- (void)dealloc
{
    [self _freeTableBased];
    delete _panel;
    delete _loaderService;
}

- (void)setCandidates:(NSArray<NSString *> *)candidates
{
    vector<string> results;
    for (NSString *str in candidates) {
        results.push_back(string(str.UTF8String));
    }
    _panel->candidateList()->setCandidates(results);
}

- (void)setCandidateKeysAndLabels:(NSArray<NSString *> *)labels
{
    vector<pair<OVKey, string> > keyLabelPairs;
    for (NSString *str in labels) {
        string label(str.UTF8String);
        keyLabelPairs.push_back(make_pair(_loaderService->makeOVKey(label), label));
    }
    _panel->setCandidateKeysAndLabels(keyLabelPairs);
}

- (void)updateDisplay
{
    _panel->updateDisplay();
}

- (void)show
{
    _panel->show();
}

- (void)hide
{
    _panel->hide();
}

- (void)yieldToCandidateEventHandler
{
    _panel->yieldToCandidateEventHandler();
}

- (void)cancelEventHandler
{
    _panel->cancelEventHandler();
}

- (void)reset
{
    _panel->reset();
}

- (NSInteger)sendKeyCode:(int)characterCode
{
    if (!_panel->isInControl()) {
        return -1;
    }

    OVKey key = _loaderService->makeOVKey(characterCode);
    switch (_panel->handleKey(&key)) {
        case OVOneDimensionalCandidatePanelImpl::Handled:
            return 0;
        case OVOneDimensionalCandidatePanelImpl::CandidateSelected:
            return 1;
        case OVOneDimensionalCandidatePanelImpl::Canceled:
            return 2;
        case OVOneDimensionalCandidatePanelImpl::NonCandidatePanelKeyReceived:
            return 3;
        case OVOneDimensionalCandidatePanelImpl::Invalid:
            return 4;
    }
    return -1;
}

- (NSUInteger)highlightIndexValue
{
    return (NSUInteger)_panel->currentHighlightIndexInCandidateList();
}

- (NSUInteger)firstVisibleIndexValue
{
    return (NSUInteger)[_panel->controller() candidateIndexAtKeyLabelIndex:0];
}

- (NSUInteger)pageValue
{
    return (NSUInteger)_panel->currentPage();
}

#pragma mark - Real OVIMTableBasedContext (Quick/速成) driving

- (void)_freeTableBased
{
    if (_imeContext) {
        _imeContext->stopSession(_loaderService);
        delete _imeContext;
        _imeContext = nullptr;
    }
    delete _candidateService;
    _candidateService = nullptr;
    if (_imeTableBased) {
        delete _imeTableBased;
        _imeTableBased = nullptr;
    }
    _readingText.clear();
    _composingText.clear();
    _commitBuffer.clear();
    _panel->reset();
}

- (BOOL)loadTableBasedEngineFromCINFileAtPath:(NSString *)path
{
    [self _freeTableBased];

    _imeTableBased = new OVIMTableBased(string(path.UTF8String));
    if (!_imeTableBased->initialize(nullptr, _loaderService)) {
        delete _imeTableBased;
        _imeTableBased = nullptr;
        return NO;
    }

    _candidateService = new OVTestCandidateService(_panel);

    _imeContext = _imeTableBased->createContext();
    _imeContext->startSession(_loaderService);
    return YES;
}

- (void)dispose
{
    [self _freeTableBased];
}

- (NSInteger)engineSendKeyCode:(int)characterCode
{
    if (!_imeContext) {
        return -1;
    }

    // Mirrors OVInputMethodController::handleOVKey: when the panel is in
    // control, the panel gets the key first; only then the engine context.
    bool handled = false;
    bool candidatePanelFallThrough = false;
    bool committed = false;

    if (_panel->isInControl()) {
        OVKey key = _loaderService->makeOVKey(characterCode);
        switch (_panel->handleKey(&key)) {
            case OVOneDimensionalCandidatePanelImpl::Handled:
                _panel->updateVisibility();
                return 3;
            case OVOneDimensionalCandidatePanelImpl::CandidateSelected: {
                size_t index = _panel->currentHighlightIndexInCandidateList();
                string candidate = _panel->candidateList()->candidateAtIndex(index);
                handled = _imeContext->candidateSelected(
                    _candidateService, candidate, index, &_readingText, &_composingText,
                    _loaderService);
                candidatePanelFallThrough = true;
                break;
            }
            case OVOneDimensionalCandidatePanelImpl::Canceled:
                _imeContext->candidateCanceled(
                    _candidateService, &_readingText, &_composingText, _loaderService);
                handled = true;
                candidatePanelFallThrough = true;
                break;
            case OVOneDimensionalCandidatePanelImpl::NonCandidatePanelKeyReceived:
                handled = _imeContext->candidateNonPanelKeyReceived(
                    _candidateService, &key, &_readingText, &_composingText, _loaderService);
                candidatePanelFallThrough = true;
                break;
            case OVOneDimensionalCandidatePanelImpl::Invalid:
                _panel->updateVisibility();
                return 3;
        }
    }

    if (!candidatePanelFallThrough) {
        OVKey key = _loaderService->makeOVKey(characterCode);
        handled = _imeContext->handleKey(
            &key, &_readingText, &_composingText, _candidateService, _loaderService);
    }

    if (_composingText.isCommitted()) {
        string commitText = _composingText.composedCommittedText();
        _commitBuffer.push_back(commitText);
        _composingText.finishCommit();
        committed = true;
    }

    // Mirrors updateClientComposingBuffer:, which syncs panel visibility to
    // the reading/composing buffers after every keystroke.
    _panel->updateVisibility();

    if (committed) {
        return 1;
    }
    return handled ? 3 : 0;
}

- (NSString *)takeEngineCommit
{
    NSMutableString *result = [NSMutableString string];
    for (const string& s : _commitBuffer) {
        [result appendString:[NSString stringWithUTF8String:s.c_str()]];
    }
    _commitBuffer.clear();
    return result;
}

- (NSUInteger)engineHighlightIndex
{
    if (!_panel->isInControl()) {
        return NSNotFound;
    }
    return (NSUInteger)_panel->currentHighlightIndexInCandidateList();
}

@end
