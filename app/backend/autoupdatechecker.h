#pragma once

#include <QCryptographicHash>
#include <QFile>
#include <QNetworkAccessManager>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVersionNumber>

// Looks for new versions on GitHub, and installs them if LumiHop was
// installed by install.ps1
class AutoUpdateChecker : public QObject
{
    Q_OBJECT

    Q_PROPERTY(State state MEMBER m_State NOTIFY stateChanged)
    Q_PROPERTY(QString version MEMBER m_Version NOTIFY stateChanged)
    Q_PROPERTY(QString error MEMBER m_Error NOTIFY stateChanged)
    Q_PROPERTY(QUrl page MEMBER m_Page NOTIFY stateChanged)
    // In percent
    Q_PROPERTY(int progress MEMBER m_Progress NOTIFY progressChanged)
    Q_PROPERTY(bool canInstall READ canInstall CONSTANT)
    Q_PROPERTY(bool justUpdated MEMBER m_JustUpdated CONSTANT)
    Q_PROPERTY(bool testVersions READ testVersions WRITE setTestVersions NOTIFY testVersionsChanged)

public:
    enum State {
        Idle,
        Checking,
        UpToDate,
        CheckFailed,
        Available,
        Downloading,
        Installing,
        InstallFailed
    };
    Q_ENUM(State)

    explicit AutoUpdateChecker(QObject *parent = nullptr);

    // Must be called before main() changes the environment or loads the settings
    static void prepareProcess();

    // Checks now and then every few hours
    Q_INVOKABLE void start();
    Q_INVOKABLE void check();
    Q_INVOKABLE void install();

    bool canInstall() const;
    bool testVersions() const;
    void setTestVersions(bool on);

signals:
    void stateChanged();
    void progressChanged();
    void testVersionsChanged();

private:
    void setState(State state);
    void fail(const QString& error);
    void handleReleases(QNetworkReply* reply);
    void handleDownloaded(QNetworkReply* reply);
    void unpack();
    void replaceAndRestart();

    static QString installFolder();
    static QString workFolder();

    QVersionNumber m_CurrentVersion;
    QNetworkAccessManager m_Nam;
    QTimer m_Timer;
    State m_State;
    QString m_Version;
    QString m_Error;
    QUrl m_Page;
    QUrl m_Download;
    QByteArray m_Sha256;
    QFile m_File;
    QCryptographicHash m_Hash;
    int m_Progress;
    bool m_CheckAgain;
    bool m_JustUpdated;
};
