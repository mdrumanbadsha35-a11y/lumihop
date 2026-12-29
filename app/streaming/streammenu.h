#pragma once

#include <QFont>
#include <QImage>
#include <QRect>
#include <QString>
#include <QVector>

#include "SDL_compat.h"

// The menu that opens over the stream. This class only knows what it looks like and
// which button the user picked. Session does the rest.
class StreamMenu
{
public:
    struct Pc {
        QString uuid;
        QString name;
        int number;
        bool current;
        bool online;
        bool connected = false; // In the background, so switching takes no time

        bool operator==(const Pc& o) const
        {
            return uuid == o.uuid && name == o.name && number == o.number && current == o.current &&
                    online == o.online && connected == o.connected;
        }
    };

    struct Content {
        QVector<Pc> pcs;
        bool clipboardAvailable = false;
        bool clipboardOn = false;
        int quality = 0;
        int megabits[3] = {};
        bool fullScreen = false;
        bool closesApp = false; // When the user leaves
        int width = 0;
        double scale = 1;

        bool operator==(const Content& o) const
        {
            return pcs == o.pcs && clipboardAvailable == o.clipboardAvailable && clipboardOn == o.clipboardOn &&
                    quality == o.quality && fullScreen == o.fullScreen && width == o.width && scale == o.scale;
        }
    };

    enum class Action {
        None,
        Redraw,
        Close,
        SwitchPc,
        ToggleClipboard,
        SetQuality,
        ToggleFullScreen,
        Leave,
    };

    struct Result {
        Action action = Action::None;
        int quality = 0;
        QString uuid;
    };

    bool isOpen() const { return m_Open; }
    void open(const Content& content);
    void close() { m_Open = false; }

    // Returns true if the menu looks different now
    bool update(const Content& content);

    // Shown instead of the hint until the user selects something else
    void setMessage(const QString& message) { m_Message = message; }

    // The picture goes to the top of the window, in the middle
    QImage draw() const;

    Result handleKey(const SDL_Keysym& key);
    Result handleMouseMove(int x, int y);
    Result handleClick(int x, int y);

private:
    struct Button {
        Action action;
        int value; // Quality, or index of the PC
        int row;
        QString text;
        QString hint;
        bool current;
        bool enabled;
        QRect rect;
    };

    void layout();
    int px(double size) const { return qRound(size * m_Content.scale); }
    QFont font(double size) const;
    int buttonAt(int x, int y) const;
    Result press(int index) const;
    Result focus(int index);

    bool m_Open = false;
    Content m_Content;
    QVector<Button> m_Buttons;
    int m_Focus = 0;
    QSize m_Size;
    int m_HintY = 0;
    QString m_Message;
};
