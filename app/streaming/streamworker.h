#pragma once

#include "streaming/streammenu.h"

#include <QJsonObject>
#include <QMutex>
#include <QObject>
#include <QQueue>
#include <QVector>

#include <atomic>

#define SDL_CODE_WORKER_COMMAND 107

class Session;

// One stream in a process of its own ("LumiHop.exe --stream-worker"). StreamHost in the main process
// starts it and talks to it over stdin and stdout, with one JSON object per line. Streams can stay
// connected in the background this way, which the connection library doesn't support within a process.
//
// The worker ends when stdin is closed, so it never outlives the main process.
class StreamWorker : public QObject
{
    Q_OBJECT

public:
    // Null in the main process
    static StreamWorker* get() { return s_Instance; }

    // Handles of the pipes to the main process
    StreamWorker(void* input, void* output);

    // Can be called on any thread
    void send(const QString& command, QJsonObject arguments = QJsonObject());

    // Called on the thread that runs the stream. SDL_CODE_WORKER_COMMAND says that there is something.
    bool takeCommand(QJsonObject& command);

    // For the stream menu
    QVector<StreamMenu::Pc> pcs();

private:
    void readCommands();
    void handleLine(const QByteArray& line);
    void start(const QJsonObject& arguments);

    static StreamWorker* s_Instance;

    void* m_Input;
    void* m_Output;
    Session* m_Session = nullptr;
    std::atomic<bool> m_Started { false };
    QString m_Error;

    QMutex m_Lock; // For the members below
    QQueue<QJsonObject> m_Commands;
    QVector<StreamMenu::Pc> m_Pcs;
};
