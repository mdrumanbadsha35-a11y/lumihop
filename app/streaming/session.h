#pragma once

#include <atomic>

#include <QSemaphore>
#include <QQuickWindow>

#include <Limelight.h>
#include <opus_multistream.h>
#include "backend/nvcomputer.h"
#include "settings/streamingpreferences.h"
#include "input/input.h"
#include "clipboardsync.h"
#include "streammenu.h"
#include "video/decoder.h"
#include "audio/renderers/renderer.h"
#include "video/overlaymanager.h"

class Session : public QObject
{
    Q_OBJECT

    friend class SdlInputHandler;
    friend class DeferredSessionCleanupTask;
    friend class AsyncConnectionStartThread;

public:
    explicit Session(QSharedPointer<NvComputer> computer, NvApp& app, StreamingPreferences *preferences = nullptr);
    virtual ~Session();

    Q_INVOKABLE bool initialize(QQuickWindow* qtWindow);
    Q_INVOKABLE void start();
    Q_INVOKABLE void interrupt();
    Q_PROPERTY(QStringList launchWarnings MEMBER m_LaunchWarnings NOTIFY launchWarningsChanged);

    static
    void getDecoderInfo(SDL_Window* window,
                        bool& isHardwareAccelerated, bool& isFullScreenOnly,
                        bool& isHdrSupported, QSize& maxResolution);

    static Session* get()
    {
        return s_ActiveSession;
    }

    Overlay::OverlayManager& getOverlayManager()
    {
        return m_OverlayManager;
    }

    void flushWindowEvents();

    void setShouldExit(bool quitHostApp = false);

    // For decoders. They must drop frames that the session doesn't want, and report the others.
    // Both can be called on any thread.
    bool wantsFrame(PDECODE_UNIT du);
    void frameSubmitted(int result);

    void openStreamMenu();

    // The PCs that the stream menu offers. Without this, it can't switch to another one.
    Q_INVOKABLE void setComputerManager(ComputerManager* computerManager);

    // After sessionFinished(), this returns the stream that the user picked in the stream menu,
    // or null if this was the last one
    Q_INVOKABLE Session* createNextSession();
    Q_INVOKABLE QString getComputerName();

    // For streams in a worker process, which have no main window
    void setScreenPosition(QPoint position) { m_ScreenPosition = position; }
    void setClipboardBaseline(uint32_t sequence) { m_ClipboardBaseline = sequence; }
    static void setQuality(int quality) { s_Quality = qBound(0, quality, 2); }

signals:
    void stageStarting(QString stage);

    void stageFailed(QString stage, int errorCode, QString failingPorts);

    void connectionStarted();

    void displayLaunchError(QString text);

    void quitStarting();

    void sessionFinished(int portTestResult);

    void launchWarningsChanged();

private:
    void exec();

    void closeStreamMenu();

    void refreshStreamMenu();

    StreamMenu::Content getStreamMenuContent();

    // Returns true if the event was for the stream menu
    bool handleStreamMenuEvent(const SDL_Event& event);

    void performStreamMenuAction(const StreamMenu::Result& result);

    void leaveForNextStream(const QString& computerUuid);

    void handleWorkerCommands();

    // The stream stays connected while it is hidden, but uses as little as possible
    void showStream(uint32_t clipboardBaseline);
    void hideStream();

    void handleConnectionTerminated(int errorCode);

    void dispatchDeferredCleanup();

    bool startConnectionAsync();

    bool validateLaunch(SDL_Window* testWindow);

    void emitLaunchWarning(QString text);

    IAudioRenderer* createAudioRenderer(const POPUS_MULTISTREAM_CONFIGURATION opusConfig);

    bool initializeAudioRenderer();

    bool testAudio(int audioConfiguration);

    int getAudioRendererCapabilities(int audioConfiguration);

    void getWindowDimensions(int desiredWidth, int desiredHeight, bool onlyPixelPerfect,
                             int& x, int& y,
                             int& width, int& height);

    void toggleFullscreen();

    void notifyMouseEmulationMode(bool enabled);

    void updateOptimalWindowDisplayMode();

    static
    bool chooseDecoder(StreamingPreferences::VideoDecoderSelection vds,
                       StreamingPreferences::RendererSelection renderer,
                       SDL_Window* window, int videoFormat, int width, int height,
                       int frameRate, bool enableVsync, bool enableFramePacing,
                       bool testOnly,
                       IVideoDecoder*& chosenDecoder);

    static
    void clStageStarting(int stage);

    static
    void clStageFailed(int stage, int errorCode);

    static
    void clConnectionTerminated(int errorCode);

    static
    void clRumble(unsigned short controllerNumber, unsigned short lowFreqMotor, unsigned short highFreqMotor);

    static
    void clConnectionStatusUpdate(int connectionStatus);

    static
    void clSetHdrMode(bool enabled);

    static
    void clRumbleTriggers(uint16_t controllerNumber, uint16_t leftTrigger, uint16_t rightTrigger);

    static
    void clSetMotionEventState(uint16_t controllerNumber, uint8_t motionType, uint16_t reportRateHz);

    static
    void clSetControllerLED(uint16_t controllerNumber, uint8_t r, uint8_t g, uint8_t b);

    static
    void clSetAdaptiveTriggers(uint16_t controllerNumber, uint8_t eventFlags, uint8_t typeLeft, uint8_t typeRight, uint8_t *left, uint8_t *right);

    static
    void clClipboardText(const char* text, uint32_t length);

    static
    int arInit(int audioConfiguration,
               const POPUS_MULTISTREAM_CONFIGURATION opusConfig,
               void* arContext, int arFlags);

    static
    void arCleanup();

    static
    void arDecodeAndPlaySample(char* sampleData, int sampleLength);

    static
    int drSetup(int videoFormat, int width, int height, int frameRate, void*, int);

    static
    void drCleanup();

    static
    int drSubmitDecodeUnit(PDECODE_UNIT du);

    StreamingPreferences* m_Preferences;
    bool m_IsFullScreen;
    STREAM_CONFIGURATION m_StreamConfig;
    DECODER_RENDERER_CALLBACKS m_VideoCallbacks;
    AUDIO_RENDERER_CALLBACKS m_AudioCallbacks;
    QSharedPointer<NvComputer> m_Computer;
    NvApp m_App;
    SDL_Window* m_Window;
    IVideoDecoder* m_VideoDecoder;
    SDL_mutex* m_DecoderLock;
    std::atomic<bool> m_AudioMuted;
    Uint32 m_FullScreenFlag;
    QQuickWindow* m_QtWindow;
    bool m_UnexpectedTermination;
    int m_TerminationErrorCode;
    SdlInputHandler* m_InputHandler;
    ClipboardSync m_ClipboardSync;

    StreamMenu m_StreamMenu;
    bool m_StreamMenuHadCapture;
    Uint32 m_StreamMenuRefreshTime;
    bool m_PreviewCaptured;
    ComputerManager* m_ComputerManager;
    QString m_NextComputerUuid; // Empty if no stream follows this one
    int m_FullBitrateKbps;

    QPoint m_ScreenPosition;
    uint32_t m_ClipboardBaseline;
    std::atomic<bool> m_Hidden;
    std::atomic<bool> m_WaitingForIdr; // After it was hidden
    std::atomic<bool> m_FirstFrameSeen;
    std::atomic<Uint32> m_ShownTime;
    bool m_EndedByHost; // StreamHost, not the PC
    bool m_KeepAppRunning;
    int m_MouseEmulationRefCount;
    int m_FlushingWindowEventsRef;
    QStringList m_LaunchWarnings;
    bool m_ShouldExit;

    bool m_AsyncConnectionSuccess;
    int m_PortTestResults;

    int m_ActiveVideoFormat;
    int m_ActiveVideoWidth;
    int m_ActiveVideoHeight;
    int m_ActiveVideoFrameRate;

    OpusMSDecoder* m_OpusDecoder;
    IAudioRenderer* m_AudioRenderer;
    OPUS_MULTISTREAM_CONFIGURATION m_ActiveAudioConfig;
    OPUS_MULTISTREAM_CONFIGURATION m_OriginalAudioConfig;
    int m_AudioSampleCount;
    Uint32 m_DropAudioEndTime;

    Overlay::OverlayManager m_OverlayManager;

    static CONNECTION_LISTENER_CALLBACKS k_ConnCallbacks;
    static Session* s_ActiveSession;
    static QSemaphore s_ActiveSessionSemaphore;

    // Chosen in the stream menu. Applies to all streams until Moonlight exits.
    static int s_Quality;
};
