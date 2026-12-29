#include "streamhost.h"
#include "clipboardsync.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>

#ifdef Q_OS_WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <Windows.h>
#endif

StreamHost::StreamHost(StreamingPreferences* preferences)
    : m_Preferences(preferences)
{
#ifdef Q_OS_WIN32
    m_Available = true;
#else
    m_Available = false;
#endif

    m_MenuTimer.setInterval(500);
    connect(&m_MenuTimer, &QTimer::timeout, this, &StreamHost::sendPcs);
}

StreamHost::~StreamHost()
{
    // Workers end by themselves when their stdin is closed
    for (Worker* worker : std::as_const(m_Workers)) {
        worker->process->disconnect(this);
        worker->process->closeWriteChannel();
        if (!worker->process->waitForFinished(3000)) {
            worker->process->kill();
            worker->process->waitForFinished(1000);
        }
        delete worker->process;
        delete worker;
    }
}

StreamHost::Worker* StreamHost::find(const QString& uuid, bool ending)
{
    for (Worker* worker : std::as_const(m_Workers)) {
        if (worker->uuid == uuid && (worker->state == Ending) == ending) {
            return worker;
        }
    }
    return nullptr;
}

StreamHost::Worker* StreamHost::visible()
{
    for (Worker* worker : std::as_const(m_Workers)) {
        if (worker->state == Visible) {
            return worker;
        }
    }
    return nullptr;
}

QSharedPointer<NvComputer> StreamHost::findComputer(const QString& uuid)
{
    if (m_ComputerManager) {
        const auto computers = m_ComputerManager->getComputers();
        for (const QSharedPointer<NvComputer>& computer : computers) {
            if (computer->uuid == uuid) {
                return computer;
            }
        }
    }
    return QSharedPointer<NvComputer>();
}

void StreamHost::open(ComputerManager* computerManager, QString uuid, int appId, int screenX, int screenY)
{
    m_ComputerManager = computerManager;
    m_ScreenX = screenX;
    m_ScreenY = screenY;
    m_FirstClipboard = ClipboardSync::currentSequence();
    openNow(uuid, appId);
}

void StreamHost::openNow(const QString& uuid, int appId)
{
    if (find(uuid, true) != nullptr) {
        // The PC has to be done with the previous stream first
        m_NextUuid = uuid;
        m_NextAppId = appId;
        return;
    }
    m_NextUuid.clear();

    Worker* worker = find(uuid);
    if (worker != nullptr) {
        if (worker->state == Hidden) {
            show(worker);
        }
        return;
    }

    // The user may change their mind while another PC connects
    for (Worker* other : std::as_const(m_Workers)) {
        if (other->state == Connecting) {
            end(other, true);
        }
    }

    QSharedPointer<NvComputer> computer = findComputer(uuid);
    NvApp app;
    if (computer) {
        QReadLocker lock(&computer->lock);
        if (appId == 0) {
            app = computer->getDefaultApp();
        }
        else {
            for (const NvApp& candidate : std::as_const(computer->appList)) {
                if (candidate.id == appId) {
                    app = candidate;
                    break;
                }
            }
        }
    }
    if (!app.isInitialized()) {
        failSwitch(tr("This PC doesn't offer that app any more."));
        return;
    }

    startWorker(computer, app);
}

void StreamHost::startWorker(const QSharedPointer<NvComputer>& computer, const NvApp& app)
{
    QJsonObject pc, arguments;
    {
        QReadLocker lock(&computer->lock);
        pc["uuid"] = computer->uuid;
        pc["serverId"] = computer->serverId;
        pc["name"] = computer->name;
        pc["address"] = computer->activeAddress.address();
        pc["port"] = computer->activeAddress.port();
        pc["httpsPort"] = computer->activeHttpsPort;
        pc["certificate"] = QString::fromLatin1(computer->serverCert.toPem());
        pc["currentGameId"] = computer->currentGameId;
        pc["appVersion"] = computer->appVersion;
        pc["gfeVersion"] = computer->gfeVersion;
        pc["gpuModel"] = computer->gpuModel;
        pc["codecs"] = computer->serverCodecModeSupport;
        pc["maxLumaPixelsHEVC"] = computer->maxLumaPixelsHEVC;
        pc["supported"] = computer->isSupportedServerVersion;
        pc["nvidia"] = computer->isNvidiaServerSoftware;
        QJsonArray displayModes;
        for (const NvDisplayMode& mode : std::as_const(computer->displayModes)) {
            displayModes.append(QJsonObject {{ "width", mode.width }, { "height", mode.height }, { "fps", mode.refreshRate }});
        }
        pc["displayModes"] = displayModes;
    }
    arguments["pc"] = pc;
    arguments["app"] = QJsonObject {{ "id", app.id }, { "name", app.name }, { "hdr", app.hdrSupported }, { "collector", app.isAppCollectorGame }};
    arguments["quality"] = m_Quality;
    arguments["screenX"] = m_ScreenX;
    arguments["screenY"] = m_ScreenY;
    arguments["clipboard"] = (double)m_FirstClipboard;

    Worker* worker = new Worker { new QProcess(this), QByteArray(), pc["uuid"].toString(), pc["name"].toString(),
                                  app.id, Connecting, QString(), false, m_FirstClipboard, QDateTime::currentMSecsSinceEpoch() };
    m_Workers.append(worker);

    // Workers have their own log files
    worker->process->setStandardErrorFile(QProcess::nullDevice());
    connect(worker->process, &QProcess::readyReadStandardOutput, this, [this, worker]() { handleOutput(worker); });
    connect(worker->process, &QProcess::finished, this, [this, worker]() { handleFinished(worker); });
    connect(worker->process, &QProcess::errorOccurred, this, [this, worker](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            handleFinished(worker);
        }
    }, Qt::QueuedConnection);

    worker->process->start(QCoreApplication::applicationFilePath(), { "--stream-worker" });
#ifdef Q_OS_WIN32
    // Windows only lets the process in front bring another one there
    AllowSetForegroundWindow(ASFW_ANY);
#endif
    send(worker, "start", arguments);
    sendPcs();
}

void StreamHost::send(Worker* worker, const QString& command, QJsonObject arguments)
{
    arguments["cmd"] = command;
    if (command != "pcs") {
        qInfo() << "Telling stream of" << worker->name << "to" << command;
    }
    worker->process->write(QJsonDocument(arguments).toJson(QJsonDocument::Compact) + '\n');
}

void StreamHost::handleOutput(Worker* worker)
{
    worker->buffer += worker->process->readAllStandardOutput();

    int end;
    while ((end = worker->buffer.indexOf('\n')) >= 0) {
        QByteArray line = worker->buffer.left(end);
        worker->buffer.remove(0, end + 1);

        QJsonObject command = QJsonDocument::fromJson(line).object();
        if (!command.isEmpty()) {
            handleCommand(worker, command);
        }
    }
}

void StreamHost::handleCommand(Worker* worker, const QJsonObject& command)
{
    QString name = command["cmd"].toString();
    qInfo() << "Stream of" << worker->name << "in state" << worker->state << "says" << name;

    if (name == "stage") {
        if (worker->state == Connecting && visible() == nullptr) {
            emit stageChanged(command["text"].toString());
        }
    }
    else if (name == "warning") {
        if (visible() == nullptr) {
            emit warning(command["text"].toString());
        }
    }
    else if (name == "shown") {
        handleShown(worker);
    }
    else if (name == "hidden") {
        worker->clipboard = (quint32)command["clipboard"].toDouble();
    }
    else if (name == "ended") {
        worker->error = command["error"].toString();
        worker->reportedEnd = true;
    }
    else if (worker->state != Visible) {
        // The rest is for the user, who only sees the visible stream
    }
    else if (name == "menu") {
        setMenuOpen(command["open"].toBool());
    }
    else if (name == "switch") {
        openNow(command["uuid"].toString(), 0);
    }
    else if (name == "clipboard") {
        // Only this process writes the settings
        bool on = command["on"].toBool();
        m_Preferences->clipboardSync = on;
        emit m_Preferences->clipboardSyncChanged();
        m_Preferences->save();
        for (Worker* other : std::as_const(m_Workers)) {
            if (other != worker) {
                send(other, "clipboard", {{ "on", on }});
            }
        }
    }
    else if (name == "quality") {
        // The other streams would still have the old quality
        m_Quality = command["value"].toInt();
        m_NextUuid = worker->uuid;
        m_NextAppId = worker->appId;
        QString pcName = worker->name;
        endAll(true);
        emit reconnecting(pcName);
    }
    else if (name == "leave") {
        // This one ends by itself
        worker->state = Ending;
        bool exit = command["exit"].toBool();
        endAll(!m_Preferences->quitAppAfter && !exit);
        emit streamsClosed(QString());
        if (exit) {
            emit exitRequested();
        }
    }
}

void StreamHost::show(Worker* worker)
{
    send(worker, "show", {{ "clipboard", (double)worker->clipboard }});
}

void StreamHost::handleShown(Worker* worker)
{
    if (worker->state == Ending) {
        return;
    }

    Worker* previous = visible();
    if (previous == worker) {
        return;
    }

    setMenuOpen(false);
    worker->state = Visible;
    worker->lastUsed = QDateTime::currentMSecsSinceEpoch();

    if (previous != nullptr) {
        // The new stream covers it by now, so the desktop doesn't shine through
        previous->state = Hidden;
        previous->lastUsed = worker->lastUsed;
        send(previous, "hide");
    }

    QSharedPointer<NvComputer> computer = findComputer(worker->uuid);
    if (computer) {
        // Nobody polls while we stream, and the worker has its own copy of this
        QWriteLocker lock(&computer->lock);
        computer->currentGameId = worker->appId;
    }

    // Only keep the ones that were used last
    for (;;) {
        Worker* oldest = nullptr;
        int count = 0;
        for (Worker* other : std::as_const(m_Workers)) {
            if (other->state == Visible || other->state == Hidden) {
                count++;
                if (other->state == Hidden && other != previous && (oldest == nullptr || other->lastUsed < oldest->lastUsed)) {
                    oldest = other;
                }
            }
        }
        if (count <= k_MaxStreams || oldest == nullptr) {
            break;
        }
        end(oldest, true);
    }

    sendPcs();
    emit streamShown();
}

void StreamHost::end(Worker* worker, bool keepApp)
{
    if (worker->state == Ending) {
        return;
    }

    worker->state = Ending;
    send(worker, "quit", {{ "keepApp", keepApp }});

    QPointer<QProcess> process = worker->process;
    QTimer::singleShot(10000, this, [process]() {
        if (process && process->state() != QProcess::NotRunning) {
            qWarning() << "A stream didn't end in time";
            process->kill();
        }
    });
}

void StreamHost::endAll(bool keepApps)
{
    setMenuOpen(false);
    for (Worker* worker : std::as_const(m_Workers)) {
        end(worker, keepApps);
    }
}

void StreamHost::closeAll()
{
    m_NextUuid.clear();
    endAll(true);
    emit streamsClosed(QString());
}

void StreamHost::failSwitch(const QString& text)
{
    Worker* current = visible();
    if (current != nullptr) {
        // The user stays where they are
        send(current, "message", {{ "text", text }});
    }
    else {
        endAll(true);
        emit streamsClosed(text);
    }
}

void StreamHost::handleFinished(Worker* worker)
{
    if (!m_Workers.contains(worker)) {
        return;
    }

    // There may be something left to read
    handleOutput(worker);

    State state = worker->state;
    QString uuid = worker->uuid;
    QString error = worker->error;
    if (error.isEmpty() && !worker->reportedEnd) {
        error = tr("The stream of %1 stopped working.").arg(worker->name);
    }
    else if (error.isEmpty()) {
        error = tr("The connection to %1 has ended.").arg(worker->name);
    }

    m_Workers.removeOne(worker);
    worker->process->deleteLater();
    delete worker;

    if (state == Visible) {
        endAll(true);
        emit streamsClosed(error);
    }
    else if (state == Connecting) {
        failSwitch(error);
    }
    else if (state == Ending && uuid == m_NextUuid) {
        openNow(uuid, m_NextAppId);
    }

    sendPcs();
}

void StreamHost::setMenuOpen(bool open)
{
    if (m_MenuOpen == open || !m_ComputerManager) {
        return;
    }
    m_MenuOpen = open;

    // Find out which PCs are online right now
    if (open) {
        m_ComputerManager->startPolling();
        m_MenuTimer.start();
        sendPcs();
    }
    else {
        m_MenuTimer.stop();
        m_ComputerManager->stopPollingAsync();
    }
}

void StreamHost::sendPcs()
{
    if (!m_ComputerManager) {
        return;
    }

    const auto computers = m_ComputerManager->getComputers();
    for (Worker* worker : std::as_const(m_Workers)) {
        if (worker->state == Ending) {
            continue;
        }

        // The numbers are the same as on the home screen, so count PCs that we skip too
        QJsonArray pcs;
        for (int i = 0; i < computers.size(); i++) {
            const QSharedPointer<NvComputer>& computer = computers[i];
            QReadLocker lock(&computer->lock);
            bool current = computer->uuid == worker->uuid;
            Worker* other = find(computer->uuid);
            bool connected = other != nullptr && (other->state == Hidden || other->state == Visible);
            if (current || connected || (computer->pairState != NvComputer::PS_NOT_PAIRED && computer->getDefaultApp().isInitialized())) {
                bool online = connected || (computer->state == NvComputer::CS_ONLINE && computer->pairState == NvComputer::PS_PAIRED);
                pcs.append(QJsonObject {{ "uuid", computer->uuid }, { "name", computer->name }, { "number", i + 1 },
                                        { "current", current }, { "online", online }, { "connected", connected }});
            }
        }
        send(worker, "pcs", {{ "pcs", pcs }});
    }
}
