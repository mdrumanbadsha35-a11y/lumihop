#pragma once

#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <optional>
#include <string>
#include <thread>

// Keeps the text on this computer's clipboard and the host's the same during a stream.
//
// All clipboard access and sending happens on a separate thread, so neither can delay the stream.
// Only text that is copied after start() is sent.
class ClipboardSync
{
public:
    static bool isSupported();

    ClipboardSync() = default;
    ~ClipboardSync();

    ClipboardSync(const ClipboardSync&) = delete;
    ClipboardSync& operator=(const ClipboardSync&) = delete;

    // The connection must be established
    void start();

    bool isRunning() const { return m_Thread.joinable(); }

    // While inactive, neither PC sends its clipboard to the other. Copies made meanwhile are never sent.
    void setActive(bool active);

    // LiInterruptConnection() must be called before, or this may wait for a text that is being sent
    void stop();

    // Puts text from the host on the clipboard. Returns immediately and can be called on any thread.
    void setRemoteText(const char* text, uint32_t length);

private:
    void run();

    std::mutex m_Mutex;
    std::condition_variable m_Wake;
    std::optional<std::string> m_RemoteText;
    bool m_Active = false;
    bool m_Stopping = false;
    std::thread m_Thread;
};
