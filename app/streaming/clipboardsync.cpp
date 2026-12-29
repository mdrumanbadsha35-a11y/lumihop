#include "clipboardsync.h"

#include <QtGlobal>

#include <Limelight.h>
#include "SDL_compat.h"

#include <chrono>
#include <cstring>

#ifdef Q_OS_WIN32
#define WIN32_LEAN_AND_MEAN
#include <Windows.h>
#endif

#define POLL_INTERVAL std::chrono::milliseconds(200)

// Some programs touch the clipboard right after we set it
#define ECHO_TIME std::chrono::seconds(1)

// How often to look again while another program has the clipboard open
#define MAX_BUSY_READS 25

namespace {

enum class ReadResult {
    Text,
    Skipped, // There is no text, it is too long, or its owner asked not to share it
    Busy,    // Another program has the clipboard open
};

#ifdef Q_OS_WIN32

uint32_t clipboardSequence()
{
    return GetClipboardSequenceNumber();
}

// Checks a DWORD format by which programs allow or forbid copies elsewhere
bool isDeniedBy(const wchar_t* name)
{
    UINT format = RegisterClipboardFormatW(name);
    if (!format || !IsClipboardFormatAvailable(format)) {
        return false;
    }

    // Anything we can't read counts as a no
    HANDLE data = GetClipboardData(format);
    if (!data || GlobalSize(data) < sizeof(DWORD)) {
        return true;
    }
    void* value = GlobalLock(data);
    if (!value) {
        return true;
    }
    DWORD allowed;
    memcpy(&allowed, value, sizeof(allowed));
    GlobalUnlock(data);
    return allowed == 0;
}

// Checks whether the owner marked the clipboard as private, as password managers do
bool isClipboardPrivate()
{
    for (const wchar_t* name : { L"ExcludeClipboardContentFromMonitorProcessing", L"Clipboard Viewer Ignore" }) {
        UINT format = RegisterClipboardFormatW(name);
        if (format && IsClipboardFormatAvailable(format)) {
            return true;
        }
    }
    return isDeniedBy(L"CanIncludeInClipboardHistory") || isDeniedBy(L"CanUploadToCloudClipboard");
}

ReadResult readOpenClipboard(std::string& text)
{
    if (isClipboardPrivate() || !IsClipboardFormatAvailable(CF_UNICODETEXT)) {
        return ReadResult::Skipped;
    }
    HANDLE data = GetClipboardData(CF_UNICODETEXT);
    if (!data) {
        return ReadResult::Skipped;
    }
    const wchar_t* wide = static_cast<const wchar_t*>(GlobalLock(data));
    if (!wide) {
        return ReadResult::Skipped;
    }

    // UTF-8 never has fewer bytes than UTF-16 has units, so longer texts can't fit
    size_t length = wcsnlen(wide, GlobalSize(data) / sizeof(wchar_t));
    int bytes = 0;
    if (length > 0 && length <= LI_CLIPBOARD_MAX_TEXT_LENGTH) {
        bytes = WideCharToMultiByte(CP_UTF8, 0, wide, (int)length, nullptr, 0, nullptr, nullptr);
    }
    bool fits = bytes > 0 && bytes <= LI_CLIPBOARD_MAX_TEXT_LENGTH;
    if (fits) {
        text.resize(bytes);
        WideCharToMultiByte(CP_UTF8, 0, wide, (int)length, &text[0], bytes, nullptr, nullptr);
    }
    GlobalUnlock(data);
    return fits ? ReadResult::Text : ReadResult::Skipped;
}

ReadResult readClipboard(std::string& text)
{
    if (!OpenClipboard(nullptr)) {
        return ReadResult::Busy;
    }
    ReadResult result = readOpenClipboard(text);
    CloseClipboard();
    return result;
}

bool writeClipboard(const std::string& text)
{
    int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), (int)text.size(), nullptr, 0);
    if (length <= 0) {
        return false;
    }

    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, ((size_t)length + 1) * sizeof(wchar_t));
    if (!memory) {
        return false;
    }

    bool written = false;
    if (wchar_t* wide = static_cast<wchar_t*>(GlobalLock(memory))) {
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), (int)text.size(), wide, length);
        wide[length] = L'\0';
        GlobalUnlock(memory);

        // The clipboard needs an owner window to be written. It only exists during the write, because
        // this thread doesn't process the messages that Windows sends to a clipboard owner.
        HWND window = CreateWindowExW(0, L"STATIC", nullptr, 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, nullptr, nullptr);
        if (window) {
            for (int attempt = 0; attempt < 20; attempt++) {
                if (OpenClipboard(window)) {
                    written = EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, memory);
                    CloseClipboard();
                    break;
                }
                Sleep(10);
            }
            DestroyWindow(window);
        }
    }

    // Once written, the memory belongs to the clipboard
    if (!written) {
        GlobalFree(memory);
    }
    return written;
}

#else

uint32_t clipboardSequence() { return 0; }
ReadResult readClipboard(std::string&) { return ReadResult::Skipped; }
bool writeClipboard(const std::string&) { return false; }

#endif

}

bool ClipboardSync::isSupported()
{
#ifdef Q_OS_WIN32
    return true;
#else
    return false;
#endif
}

ClipboardSync::~ClipboardSync()
{
    stop();
}

void ClipboardSync::start()
{
    if (!m_Thread.joinable()) {
        m_Thread = std::thread(&ClipboardSync::run, this);
    }
}

void ClipboardSync::stop()
{
    {
        std::lock_guard<std::mutex> lock(m_Mutex);
        m_Stopping = true;
    }
    m_Wake.notify_all();
    if (m_Thread.joinable()) {
        m_Thread.join();
    }
}

uint32_t ClipboardSync::currentSequence()
{
    return clipboardSequence();
}

void ClipboardSync::activateSince(uint32_t sequence)
{
    {
        std::lock_guard<std::mutex> lock(m_Mutex);
        m_Active = true;
        m_SinceSequence = sequence;
    }
    m_Wake.notify_all();
}

void ClipboardSync::setActive(bool active)
{
    {
        std::lock_guard<std::mutex> lock(m_Mutex);
        m_Active = active;
        m_SinceSequence.reset();
        if (!active) {
            m_RemoteText.reset();
        }
    }
    m_Wake.notify_all();
}

void ClipboardSync::setRemoteText(const char* text, uint32_t length)
{
    SDL_LogInfo(SDL_LOG_CATEGORY_APPLICATION, "Received clipboard text (%u bytes)", length);

    {
        std::lock_guard<std::mutex> lock(m_Mutex);
        if (!m_Active) {
            // The host sent this before it knew
            return;
        }
        m_RemoteText.emplace(text, length);
    }
    m_Wake.notify_all();
}

void ClipboardSync::run()
{
    uint32_t lastSequence = clipboardSequence();
    bool active = false;
    int busyReads = 0;
    std::string echo;
    std::chrono::steady_clock::time_point echoUntil;

    for (;;) {
        std::optional<std::string> remoteText;
        std::optional<uint32_t> sinceSequence;
        bool activeChanged;
        {
            std::unique_lock<std::mutex> lock(m_Mutex);
            m_Wake.wait_for(lock, POLL_INTERVAL, [&] { return m_Stopping || m_Active != active || m_RemoteText.has_value(); });
            if (m_Stopping) {
                return;
            }
            remoteText.swap(m_RemoteText);
            activeChanged = m_Active != active;
            active = m_Active;
            sinceSequence.swap(m_SinceSequence);
        }

        if (activeChanged) {
            // What was copied while it was off stays here, unless we were told otherwise
            lastSequence = active && sinceSequence ? *sinceSequence : clipboardSequence();
            busyReads = 0;

            int err = LiSendClipboardState(active);
            if (err != 0) {
                SDL_LogWarn(SDL_LOG_CATEGORY_APPLICATION, "Couldn't turn the clipboard %s: %d", active ? "on" : "off", err);
            }
        }
        if (!active) {
            continue;
        }

        if (remoteText) {
            // Writing the same text again would bounce it around forever when two computers stream each other
            std::string current;
            bool hasText = readClipboard(current) == ReadResult::Text && current == *remoteText;
            if (hasText || writeClipboard(*remoteText)) {
                lastSequence = clipboardSequence();
                echo = std::move(*remoteText);
                echoUntil = std::chrono::steady_clock::now() + ECHO_TIME;
                busyReads = 0;
            }
            else {
                SDL_LogWarn(SDL_LOG_CATEGORY_APPLICATION, "Couldn't put the host's text on the clipboard");
            }
            continue;
        }

        uint32_t sequence = clipboardSequence();
        if (sequence == 0 || sequence == lastSequence) {
            continue;
        }

        std::string text;
        ReadResult result = readClipboard(text);
        if (result == ReadResult::Busy && ++busyReads < MAX_BUSY_READS) {
            continue;
        }

        busyReads = 0;
        lastSequence = sequence;
        if (result != ReadResult::Text || (text == echo && std::chrono::steady_clock::now() < echoUntil)) {
            continue;
        }

        // The text itself must never be logged
        int err = LiSendClipboardText(text.data(), (uint32_t)text.size());
        if (err != 0) {
            SDL_LogWarn(SDL_LOG_CATEGORY_APPLICATION, "Couldn't send the clipboard to the host: %d", err);
        }
    }
}
