#pragma once

#include <QImage>
#include <QString>
#include <QUrl>

struct SDL_Window;

// What the home screen shows about past streams: when each PC was last used
// and a small picture of how it looked at the end.
//
// Pictures stay on this computer. They can show private things, so the user can
// turn them off for each PC, which also deletes the saved one.
class PcPreview
{
public:
    static void markUsed(const QString& uuid);

    // In milliseconds since the epoch, or 0 if the PC was never used
    static qint64 lastUsed(const QString& uuid);

    static bool isEnabled(const QString& uuid);
    static void setEnabled(const QString& uuid, bool enabled);

    // Empty if there is no picture. Changes whenever the picture does.
    static QUrl pictureUrl(const QString& uuid);

    // Saves what the streaming window shows. Does nothing if pictures are off for
    // this PC, or if the window is covered by others.
    static void capture(const QString& uuid, SDL_Window* window);

    static void remove(const QString& uuid);

private:
    static QString picturePath(const QString& uuid);
};
