#pragma once

#include "backend/computermanager.h"
#include "settings/streamingpreferences.h"

#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>

// Runs streams in worker processes and decides which one is visible. The others stay connected in
// the background, so that going back to them takes no time. See StreamWorker for the other side.
class StreamHost : public QObject
{
    Q_OBJECT

    // Other systems stream within the main process
    Q_PROPERTY(bool available MEMBER m_Available CONSTANT)

public:
    explicit StreamHost(StreamingPreferences* preferences);
    ~StreamHost();

    // Shows a PC, and connects to it first if necessary. appId is 0 for what opens by default.
    // screenX and screenY tell on which screen.
    Q_INVOKABLE void open(ComputerManager* computerManager, QString uuid, int appId, int screenX, int screenY);

    // Ends all streams
    Q_INVOKABLE void closeAll();

signals:
    void stageChanged(QString text);
    void warning(QString text);

    // A stream is on the screen, so the main window can go away
    void streamShown();

    // No stream is on the screen while one connects again
    void reconnecting(QString name);

    // All streams have ended. The text is empty if the user wanted that.
    void streamsClosed(QString error);

    void exitRequested();

private:
    // Including the visible one
    static const int k_MaxStreams = 3;

    enum State { Connecting, Visible, Hidden, Ending };

    struct Worker {
        QProcess* process;
        QByteArray buffer;
        QString uuid;
        QString name;
        int appId;
        State state;
        QString error;
        bool reportedEnd;
        quint32 clipboard; // Its sequence number when the stream was hidden
        qint64 lastUsed;
    };

    void openNow(const QString& uuid, int appId);
    void startWorker(const QSharedPointer<NvComputer>& computer, const NvApp& app);
    void send(Worker* worker, const QString& command, QJsonObject arguments = QJsonObject());
    void handleOutput(Worker* worker);
    void handleCommand(Worker* worker, const QJsonObject& command);
    void handleFinished(Worker* worker);
    void show(Worker* worker);
    void handleShown(Worker* worker);
    void end(Worker* worker, bool keepApp);
    void endAll(bool keepApps);
    void failSwitch(const QString& text);
    void setMenuOpen(bool open);
    void sendPcs();
    Worker* find(const QString& uuid, bool ending = false);
    Worker* visible();
    QSharedPointer<NvComputer> findComputer(const QString& uuid);

    bool m_Available;
    StreamingPreferences* m_Preferences;
    QPointer<ComputerManager> m_ComputerManager;
    QVector<Worker*> m_Workers;
    QTimer m_MenuTimer;
    bool m_MenuOpen = false;
    int m_ScreenX = 0;
    int m_ScreenY = 0;
    int m_Quality = 0;
    quint32 m_FirstClipboard = 0; // Its sequence number when the user left the home screen

    // Opened as soon as the previous stream of the same PC has ended
    QString m_NextUuid;
    int m_NextAppId = 0;
};
