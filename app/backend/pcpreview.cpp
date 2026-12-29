#include "pcpreview.h"
#include "path.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QSettings>

#include "SDL_compat.h"
#include <SDL_syswm.h>

#ifdef Q_OS_WIN32
#define WIN32_LEAN_AND_MEAN
#include <Windows.h>
#endif

#define PICTURE_WIDTH 960

#define SER_PCPREVIEW "pcpreview"
#define SER_LASTUSED "lastused"
#define SER_ENABLED "enabled"

namespace {

// UUIDs come from the host, so they must not end up in paths or setting names as they are
QString keyFor(const QString& uuid)
{
    return QString::fromLatin1(QCryptographicHash::hash(uuid.toUtf8(), QCryptographicHash::Sha256).toHex().left(32));
}

QString settingFor(const QString& uuid, const char* name)
{
    return QStringLiteral(SER_PCPREVIEW "/%1/%2").arg(keyFor(uuid), QLatin1String(name));
}

#ifdef Q_OS_WIN32
QImage grabWindow(HWND window)
{
    RECT rect;
    if (GetForegroundWindow() != window || IsIconic(window) || !GetClientRect(window, &rect)) {
        return QImage();
    }

    int width = rect.right - rect.left;
    int height = rect.bottom - rect.top;
    if (width <= 0 || height <= 0) {
        return QImage();
    }

    int pictureWidth = qMin(width, PICTURE_WIDTH);
    int pictureHeight = qMax(1, MulDiv(pictureWidth, height, width));
    QImage picture;

    // Video is presented by the GPU, so it can only be read back from the screen
    POINT origin = { 0, 0 };
    ClientToScreen(window, &origin);

    HDC screen = GetDC(nullptr);
    HDC memory = screen ? CreateCompatibleDC(screen) : nullptr;
    if (memory) {
        BITMAPINFO info = {};
        info.bmiHeader.biSize = sizeof(info.bmiHeader);
        info.bmiHeader.biWidth = pictureWidth;
        info.bmiHeader.biHeight = -pictureHeight;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = BI_RGB;

        void* bits = nullptr;
        HBITMAP bitmap = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
        if (bitmap) {
            HGDIOBJ previous = SelectObject(memory, bitmap);
            SetStretchBltMode(memory, HALFTONE);
            SetBrushOrgEx(memory, 0, 0, nullptr);
            if (StretchBlt(memory, 0, 0, pictureWidth, pictureHeight, screen, origin.x, origin.y, width, height, SRCCOPY)) {
                GdiFlush();
                picture = QImage(static_cast<const uchar*>(bits), pictureWidth, pictureHeight,
                                 pictureWidth * 4, QImage::Format_RGB32).copy();
            }
            SelectObject(memory, previous);
            DeleteObject(bitmap);
        }
        DeleteDC(memory);
    }
    if (screen) {
        ReleaseDC(nullptr, screen);
    }
    return picture;
}
#endif

// Exclusive full-screen modes can't be read back and give a black picture
bool isBlank(const QImage& picture)
{
    for (int y = 0; y < picture.height(); y += 8) {
        const QRgb* line = reinterpret_cast<const QRgb*>(picture.constScanLine(y));
        for (int x = 0; x < picture.width(); x += 8) {
            if (qGray(line[x]) > 8) {
                return false;
            }
        }
    }
    return true;
}

}

QString PcPreview::picturePath(const QString& uuid)
{
    return QDir(Path::getPreviewDir()).filePath(keyFor(uuid) + ".jpg");
}

void PcPreview::markUsed(const QString& uuid)
{
    QSettings().setValue(settingFor(uuid, SER_LASTUSED), QDateTime::currentMSecsSinceEpoch());
}

qint64 PcPreview::lastUsed(const QString& uuid)
{
    return QSettings().value(settingFor(uuid, SER_LASTUSED), 0).toLongLong();
}

bool PcPreview::isEnabled(const QString& uuid)
{
    return QSettings().value(settingFor(uuid, SER_ENABLED), true).toBool();
}

void PcPreview::setEnabled(const QString& uuid, bool enabled)
{
    QSettings().setValue(settingFor(uuid, SER_ENABLED), enabled);
    if (!enabled) {
        QFile::remove(picturePath(uuid));
    }
}

QUrl PcPreview::pictureUrl(const QString& uuid)
{
    QFileInfo file(picturePath(uuid));
    if (!isEnabled(uuid) || !file.exists()) {
        return QUrl();
    }

    // The query keeps QML from showing an older picture from its cache
    QUrl url = QUrl::fromLocalFile(file.absoluteFilePath());
    url.setQuery(QString::number(file.lastModified().toMSecsSinceEpoch()));
    return url;
}

void PcPreview::capture(const QString& uuid, SDL_Window* window)
{
#ifdef Q_OS_WIN32
    if (window == nullptr || !isEnabled(uuid)) {
        return;
    }

    SDL_SysWMinfo info;
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(window, &info) || info.subsystem != SDL_SYSWM_WINDOWS) {
        return;
    }

    QImage picture = grabWindow(info.info.win.window);
    if (picture.isNull() || isBlank(picture)) {
        return;
    }

    QDir().mkpath(Path::getPreviewDir());
    QSaveFile file(picturePath(uuid));
    if (file.open(QIODevice::WriteOnly) && picture.save(&file, "JPG", 80)) {
        file.commit();
    }
#else
    Q_UNUSED(uuid);
    Q_UNUSED(window);
#endif
}

void PcPreview::remove(const QString& uuid)
{
    QFile::remove(picturePath(uuid));
    QSettings().remove(QStringLiteral(SER_PCPREVIEW "/%1").arg(keyFor(uuid)));
}
