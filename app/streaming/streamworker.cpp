#include "streamworker.h"

#include "backend/nvcomputer.h"
#include "streaming/session.h"

#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSslCertificate>

#include <thread>

#ifdef Q_OS_WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <Windows.h>
#endif

StreamWorker* StreamWorker::s_Instance;

StreamWorker::StreamWorker(void* input, void* output)
    : m_Input(input),
      m_Output(output)
{
    s_Instance = this;

    // It blocks in the read until the process ends, so nobody can wait for it
    std::thread(&StreamWorker::readCommands, this).detach();
}

void StreamWorker::readCommands()
{
#ifdef Q_OS_WIN32
    QByteArray buffer;
    char data[4096];
    DWORD length;
    while (ReadFile(m_Input, data, sizeof(data), &length, nullptr) && length > 0) {
        buffer.append(data, (int)length);

        int end;
        while ((end = buffer.indexOf('\n')) >= 0) {
            handleLine(buffer.left(end));
            buffer.remove(0, end + 1);
        }
    }

    // The main process is gone
    handleLine("{\"cmd\":\"quit\"}");
#endif
}

void StreamWorker::handleLine(const QByteArray& line)
{
    QJsonObject command = QJsonDocument::fromJson(line).object();
    QString name = command["cmd"].toString();

    if (name == "start") {
        m_Started = true;
        QMetaObject::invokeMethod(this, [this, command]() { start(command); }, Qt::QueuedConnection);
        return;
    }

    if (name == "pcs") {
        QVector<StreamMenu::Pc> pcs;
        const QJsonArray array = command["pcs"].toArray();
        for (const QJsonValue& value : array) {
            QJsonObject pc = value.toObject();
            pcs.append({ pc["uuid"].toString(), pc["name"].toString(), pc["number"].toInt(),
                         pc["current"].toBool(), pc["online"].toBool(), pc["connected"].toBool() });
        }
        QMutexLocker lock(&m_Lock);
        m_Pcs = pcs;
        return;
    }

    if (name == "quit" && !m_Started) {
        QMetaObject::invokeMethod(QCoreApplication::instance(), []() { QCoreApplication::quit(); }, Qt::QueuedConnection);
        return;
    }

    {
        QMutexLocker lock(&m_Lock);
        m_Commands.enqueue(command);
    }

    if (name == "quit") {
        // Don't wait for a connection that is still being made
        LiInterruptConnection();
    }

    // This fails before the stream has its window. The queue is looked at then anyway.
    SDL_Event event = {};
    event.type = SDL_USEREVENT;
    event.user.code = SDL_CODE_WORKER_COMMAND;
    SDL_PushEvent(&event);
}

bool StreamWorker::takeCommand(QJsonObject& command)
{
    QMutexLocker lock(&m_Lock);
    if (m_Commands.isEmpty()) {
        return false;
    }
    command = m_Commands.dequeue();
    return true;
}

QVector<StreamMenu::Pc> StreamWorker::pcs()
{
    QMutexLocker lock(&m_Lock);
    return m_Pcs;
}

void StreamWorker::send(const QString& command, QJsonObject arguments)
{
#ifdef Q_OS_WIN32
    arguments["cmd"] = command;
    QByteArray line = QJsonDocument(arguments).toJson(QJsonDocument::Compact) + '\n';

    static QMutex s_WriteLock;
    QMutexLocker lock(&s_WriteLock);
    DWORD written;
    WriteFile(m_Output, line.constData(), (DWORD)line.size(), &written, nullptr);
#else
    Q_UNUSED(command);
    Q_UNUSED(arguments);
#endif
}

void StreamWorker::start(const QJsonObject& arguments)
{
    // The main process knows the PC's state already, so there is no need to ask the PC again
    QJsonObject pc = arguments["pc"].toObject();
    auto computer = QSharedPointer<NvComputer>::create();
    computer->uuid = pc["uuid"].toString();
    computer->serverId = pc["serverId"].toString();
    computer->name = pc["name"].toString();
    computer->activeAddress = NvAddress(pc["address"].toString(), (uint16_t)pc["port"].toInt());
    computer->activeHttpsPort = (uint16_t)pc["httpsPort"].toInt();
    computer->serverCert = QSslCertificate(pc["certificate"].toString().toLatin1());
    computer->currentGameId = pc["currentGameId"].toInt();
    computer->appVersion = pc["appVersion"].toString();
    computer->gfeVersion = pc["gfeVersion"].toString();
    computer->gpuModel = pc["gpuModel"].toString();
    computer->serverCodecModeSupport = pc["codecs"].toInt();
    computer->maxLumaPixelsHEVC = (int)pc["maxLumaPixelsHEVC"].toDouble();
    computer->isSupportedServerVersion = pc["supported"].toBool();
    computer->isNvidiaServerSoftware = pc["nvidia"].toBool();
    computer->state = NvComputer::CS_ONLINE;
    computer->pairState = NvComputer::PS_PAIRED;
    const QJsonArray displayModes = pc["displayModes"].toArray();
    for (const QJsonValue& value : displayModes) {
        QJsonObject mode = value.toObject();
        computer->displayModes.append(NvDisplayMode { mode["width"].toInt(), mode["height"].toInt(), mode["fps"].toInt() });
    }

    QJsonObject appInfo = arguments["app"].toObject();
    NvApp app;
    app.id = appInfo["id"].toInt();
    app.name = appInfo["name"].toString();
    app.hdrSupported = appInfo["hdr"].toBool();
    app.isAppCollectorGame = appInfo["collector"].toBool();

    Session::setQuality(arguments["quality"].toInt());
    m_Session = new Session(computer, app);
    m_Session->setScreenPosition(QPoint(arguments["screenX"].toInt(), arguments["screenY"].toInt()));
    m_Session->setClipboardBaseline((uint32_t)arguments["clipboard"].toDouble());

    connect(m_Session, &Session::stageStarting, this, [this](QString stage) {
        send("stage", {{ "text", stage }});
    });
    connect(m_Session, &Session::stageFailed, this, [this](QString stage, int errorCode, QString failingPorts) {
        m_Error = tr("Starting %1 failed: Error %2").arg(stage).arg(errorCode);
        if (!failingPorts.isEmpty()) {
            m_Error += "\n\n" + tr("Check your firewall and port forwarding rules for port(s): %1").arg(failingPorts);
        }
    });
    connect(m_Session, &Session::displayLaunchError, this, [this](QString text) {
        m_Error = text;
    });
    connect(m_Session, &Session::sessionFinished, this, [this](int) {
        send("ended", {{ "error", m_Error }});

        // main() waits for the rest of the cleanup
        QCoreApplication::quit();
    });

    if (!m_Session->initialize(nullptr)) {
        send("ended", {{ "error", m_Error.isEmpty() ? tr("The stream couldn't be started.") : m_Error }});
        QCoreApplication::quit();
        return;
    }

    const QStringList warnings = m_Session->property("launchWarnings").toStringList();
    for (const QString& warning : warnings) {
        send("warning", {{ "text", warning }});
    }

    m_Session->start();
}
