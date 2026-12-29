#include "autoupdatechecker.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QProcess>
#include <QProcessEnvironment>
#include <QSettings>
#include <QThreadPool>

#ifdef Q_OS_WIN32
#include <qt_windows.h>
#endif

#define RELEASES_URL "https://api.github.com/repos/mdrumanbadsha35-a11y/lumihop/releases"
#define DOWNLOAD_URL "https://github.com/mdrumanbadsha35-a11y/lumihop/releases/download/"
#define ASSET_NAME "LumiHop-x64.zip"
#define EXE_NAME "LumiHop.exe"

#define CHECK_INTERVAL_MS (6 * 60 * 60 * 1000)
#define SER_TESTVERSIONS "testversions"

// Tells the new version which process it replaces
#define ENV_REPLACES "LUMIHOP_REPLACES"

static QProcessEnvironment s_OriginalEnvironment;
static bool s_JustUpdated = false;

AutoUpdateChecker::AutoUpdateChecker(QObject *parent) :
    QObject(parent),
    m_CurrentVersion(QVersionNumber::fromString(VERSION_STR)),
    m_State(Idle),
    m_Hash(QCryptographicHash::Sha256),
    m_Progress(0),
    m_CheckAgain(false),
    m_JustUpdated(s_JustUpdated)
{
    // Never communicate over HTTP
    m_Nam.setStrictTransportSecurityEnabled(true);
    m_Nam.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);

    qDebug() << "Current version:" << VERSION_STR;

    // Should at least have a 1.0-style version number
    Q_ASSERT(m_CurrentVersion.segmentCount() > 1);

    m_Timer.setInterval(CHECK_INTERVAL_MS);
    connect(&m_Timer, &QTimer::timeout, this, &AutoUpdateChecker::check);

    if (canInstall()) {
        // What the last update left. Its files were in use until the old version ended.
        QTimer::singleShot(10000, this, [this]() {
            if (m_State != Downloading && m_State != Installing) {
                QString folder = workFolder();
                QThreadPool::globalInstance()->start([folder]() { QDir(folder).removeRecursively(); });
            }
        });
    }
}

void AutoUpdateChecker::prepareProcess()
{
#ifdef Q_OS_WIN32
    DWORD replaced = qEnvironmentVariableIntValue(ENV_REPLACES);
    qunsetenv(ENV_REPLACES);
    if (replaced != 0) {
        s_JustUpdated = true;

        // The old version may still save its settings
        HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, replaced);
        if (process != nullptr) {
            WaitForSingleObject(process, 10000);
            CloseHandle(process);
        }
    }
#endif

    s_OriginalEnvironment = QProcessEnvironment::systemEnvironment();
}

QString AutoUpdateChecker::installFolder()
{
    return QDir::fromNativeSeparators(qEnvironmentVariable("LOCALAPPDATA")) + "/Programs/LumiHop";
}

QString AutoUpdateChecker::workFolder()
{
    // Beside the installation, because files can only be moved at once on the same drive
    return installFolder() + ".update";
}

bool AutoUpdateChecker::canInstall() const
{
#ifdef Q_OS_WIN32
    return QCoreApplication::applicationDirPath().compare(installFolder(), Qt::CaseInsensitive) == 0 &&
            QCoreApplication::applicationFilePath().endsWith("/" EXE_NAME, Qt::CaseInsensitive) &&
            // Portable versions keep their settings between the program files
            !QFile::exists(installFolder() + "/portable.dat");
#else
    return false;
#endif
}

bool AutoUpdateChecker::testVersions() const
{
    return QSettings().value(SER_TESTVERSIONS, false).toBool();
}

void AutoUpdateChecker::setTestVersions(bool on)
{
    if (on != testVersions()) {
        QSettings().setValue(SER_TESTVERSIONS, on);
        emit testVersionsChanged();
        check();
    }
}

void AutoUpdateChecker::setState(State state)
{
    m_State = state;
    emit stateChanged();
}

void AutoUpdateChecker::fail(const QString& error)
{
    qWarning() << "Update failed:" << error;
    m_File.close();
    m_Error = error;
    setState(InstallFailed);
}

void AutoUpdateChecker::start()
{
    check();
    m_Timer.start();
}

void AutoUpdateChecker::check()
{
    if (m_State == Downloading || m_State == Installing) {
        return;
    }
    if (m_State == Checking) {
        // The user changed what to look for
        m_CheckAgain = true;
        return;
    }

    setState(Checking);

    // "latest" never is a test version
    QNetworkRequest request(QUrl(testVersions() ? RELEASES_URL "?per_page=20" : RELEASES_URL "/latest"));
    request.setTransferTimeout(15000);
    QNetworkReply* reply = m_Nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() { handleReleases(reply); });
}

void AutoUpdateChecker::handleReleases(QNetworkReply* reply)
{
    reply->deleteLater();

    if (m_CheckAgain) {
        m_CheckAgain = false;
        m_State = Idle;
        check();
        return;
    }

    if (reply->error() != QNetworkReply::NoError) {
        qWarning() << "Update checking failed with error:" << reply->error();
        setState(CheckFailed);
        return;
    }

    QJsonDocument document = QJsonDocument::fromJson(reply->readAll());
    const QJsonArray releases = document.isArray() ? document.array() : QJsonArray { document.object() };

    QVersionNumber newest;
    for (const QJsonValue& value : releases) {
        QJsonObject release = value.toObject();
        QString tag = release["tag_name"].toString();
        QVersionNumber version = QVersionNumber::fromString(tag.startsWith('v') ? tag.mid(1) : tag);
        if (version.isNull() || release["draft"].toBool() || version.normalized() <= newest.normalized()) {
            continue;
        }

        const QJsonArray assets = release["assets"].toArray();
        for (const QJsonValue& assetValue : assets) {
            QJsonObject asset = assetValue.toObject();
            QString url = asset["browser_download_url"].toString();
            QString digest = asset["digest"].toString();
            if (asset["name"].toString() == ASSET_NAME && url.startsWith(DOWNLOAD_URL) && digest.startsWith("sha256:")) {
                newest = version;
                m_Download = url;
                m_Sha256 = QByteArray::fromHex(digest.mid(7).toLatin1());
                m_Page = release["html_url"].toString();
            }
        }
    }

    if (newest.isNull()) {
        qWarning() << "Update check found no usable release";
        setState(CheckFailed);
        return;
    }

    qDebug() << "Latest version:" << newest.toString();
    m_Version = newest.toString();
    setState(m_CurrentVersion.normalized() < newest.normalized() ? Available : UpToDate);
}

void AutoUpdateChecker::install()
{
    if (!canInstall() || m_Download.isEmpty() || (m_State != Available && m_State != InstallFailed)) {
        return;
    }

    // Whatever a previous attempt left
    QDir(workFolder()).removeRecursively();
    m_File.setFileName(workFolder() + "/" ASSET_NAME);
    if (!QDir().mkpath(workFolder()) || !m_File.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        fail(tr("LumiHop can't write to its folder."));
        return;
    }

    m_Hash.reset();
    m_Progress = 0;
    emit progressChanged();
    setState(Downloading);
    qInfo() << "Downloading version" << m_Version;

    QNetworkRequest request(m_Download);
    // Without any data in between
    request.setTransferTimeout(30000);
    QNetworkReply* reply = m_Nam.get(request);
    connect(reply, &QNetworkReply::readyRead, this, [this, reply]() {
        QByteArray data = reply->readAll();
        m_Hash.addData(data);
        if (m_File.write(data) != data.size()) {
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
        int progress = total > 0 ? int(received * 100 / total) : 0;
        if (progress != m_Progress) {
            m_Progress = progress;
            emit progressChanged();
        }
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply]() { handleDownloaded(reply); });
}

void AutoUpdateChecker::handleDownloaded(QNetworkReply* reply)
{
    reply->deleteLater();

    if (m_File.error() != QFileDevice::NoError) {
        fail(tr("The update doesn't fit on this PC's drive."));
        return;
    }
    if (reply->error() != QNetworkReply::NoError) {
        qWarning() << "Download failed with error:" << reply->error();
        fail(tr("The download stopped. Check your internet connection."));
        return;
    }
    if (!m_File.flush() || m_Hash.result() != m_Sha256) {
        fail(tr("The download was damaged."));
        return;
    }
    m_File.close();

    setState(Installing);
    unpack();
}

void AutoUpdateChecker::unpack()
{
    QString target = workFolder() + "/new";
    QDir().mkpath(target);

    // Part of Windows since 2018
    QProcess* tar = new QProcess(this);
    tar->setProgram(QDir::fromNativeSeparators(qEnvironmentVariable("SystemRoot")) + "/System32/tar.exe");
    tar->setArguments({ "-xf", QDir::toNativeSeparators(m_File.fileName()), "-C", QDir::toNativeSeparators(target) });
    connect(tar, &QProcess::errorOccurred, this, [this, tar](QProcess::ProcessError error) {
        // Otherwise finished() comes as well
        if (error == QProcess::FailedToStart) {
            tar->deleteLater();
            fail(tr("The update couldn't be unpacked."));
        }
    });
    connect(tar, &QProcess::finished, this, [this, tar, target](int exitCode, QProcess::ExitStatus status) {
        tar->deleteLater();
        if (status != QProcess::NormalExit || exitCode != 0 || !QFile::exists(target + "/" EXE_NAME)) {
            qWarning() << "tar:" << exitCode << tar->readAllStandardError();
            fail(tr("The update couldn't be unpacked."));
            return;
        }
        replaceAndRestart();
    });
    tar->start();
}

#ifdef Q_OS_WIN32
// Moves all files to another folder, or none of them. Windows allows that even for
// programs and libraries that are running, but not for the folders that they are in.
static bool moveFiles(const QString& from, const QString& to)
{
    QStringList files;
    QDirIterator iterator(from, QDir::Files | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
    while (iterator.hasNext()) {
        files.append(iterator.next().mid(from.size()));
    }

    auto move = [](const QString& source, const QString& target) {
        QDir().mkpath(QFileInfo(target).path());
        return MoveFileExW(reinterpret_cast<LPCWSTR>(QDir::toNativeSeparators(source).utf16()),
                           reinterpret_cast<LPCWSTR>(QDir::toNativeSeparators(target).utf16()), 0) != FALSE;
    };

    for (int i = 0; i < files.size(); i++) {
        if (!move(from + files[i], to + files[i])) {
            qWarning() << "Unable to move" << files[i] << "error" << GetLastError();
            while (--i >= 0) {
                move(to + files[i], from + files[i]);
            }
            return false;
        }
    }
    return !files.isEmpty();
}
#endif

void AutoUpdateChecker::replaceAndRestart()
{
#ifdef Q_OS_WIN32
    QString folder = installFolder();
    QString oldFiles = workFolder() + "/old";
    QString newFiles = workFolder() + "/new";

    if (!moveFiles(folder, oldFiles)) {
        fail(tr("A file of LumiHop is in use by another program."));
        return;
    }
    if (!moveFiles(newFiles, folder)) {
        moveFiles(oldFiles, folder);
        fail(tr("The new files couldn't be put in place."));
        return;
    }

    QProcess next;
    QProcessEnvironment environment = s_OriginalEnvironment;
    environment.insert(ENV_REPLACES, QString::number(QCoreApplication::applicationPid()));
    next.setProcessEnvironment(environment);
    next.setProgram(folder + "/" EXE_NAME);
    next.setWorkingDirectory(folder);
    if (!next.startDetached()) {
        // Back to the version that works
        moveFiles(folder, newFiles);
        moveFiles(oldFiles, folder);
        fail(tr("The new version didn't start."));
        return;
    }

    // For the list of apps in the Windows settings
    QSettings entry("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\LumiHop", QSettings::NativeFormat);
    if (entry.contains("DisplayVersion")) {
        entry.setValue("DisplayVersion", m_Version);
    }

    qInfo() << "Restarting as version" << m_Version;
    QCoreApplication::quit();
#endif
}
