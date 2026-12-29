#include "streammenu.h"

#include <QCoreApplication>
#include <QFontMetrics>
#include <QPainter>

// Keep these in sync with Theme.qml
#define COLOR_INK QColor(0x1d, 0x2b, 0x38)
#define COLOR_DECK QColor(0x28, 0x3a, 0x4a)
#define COLOR_LINE QColor(0x3f, 0x55, 0x68)
#define COLOR_MIST QColor(0xe3, 0xeb, 0xf1)
#define COLOR_DIM QColor(0xa9, 0xba, 0xc8)
#define COLOR_MOON QColor(0xf3, 0xd5, 0x82)
#define COLOR_MOON_TEXT QColor(0x3a, 0x2d, 0x06)

static QString tr(const char* text)
{
    return QCoreApplication::translate("StreamMenu", text);
}

QFont StreamMenu::font(double size) const
{
    QFont font;
    font.setFamilies({ "Bahnschrift", "Segoe UI" });
    font.setPixelSize(px(size));
    return font;
}

void StreamMenu::open(const Content& content)
{
    m_Open = true;
    m_Content = content;
    m_Buttons.clear();
    m_Focus = 0;
    m_Message.clear();
    layout();

    // Start on another PC, because switching is what the menu is mostly for
    for (int i = 0; i < m_Buttons.size(); i++) {
        if (m_Buttons[i].action == Action::SwitchPc && m_Buttons[i].enabled && !m_Buttons[i].current) {
            m_Focus = i;
            break;
        }
    }
}

bool StreamMenu::update(const Content& content)
{
    if (m_Content == content) {
        return false;
    }

    // PCs can come and go, so remember the button and not its position
    Button focused = m_Buttons.value(m_Focus);
    QString focusedUuid = focused.action == Action::SwitchPc ? m_Content.pcs.value(focused.value).uuid : QString();

    m_Content = content;
    layout();

    m_Focus = 0;
    for (int i = 0; i < m_Buttons.size(); i++) {
        const Button& button = m_Buttons[i];
        if (button.action == focused.action &&
                (button.action == Action::SwitchPc ? m_Content.pcs[button.value].uuid == focusedUuid : button.value == focused.value)) {
            m_Focus = i;
            break;
        }
    }
    return true;
}

void StreamMenu::layout()
{
    m_Buttons.clear();

    for (int i = 0; i < m_Content.pcs.size(); i++) {
        const Pc& pc = m_Content.pcs[i];
        QString name = QFontMetrics(font(16)).elidedText(pc.name, Qt::ElideRight, px(170));
        m_Buttons.append({ Action::SwitchPc, i, 0,
                           pc.number <= 9 ? QString("%1  %2").arg(pc.number).arg(name) : name,
                           pc.current ? tr("You are here")
                                      : pc.connected ? tr("Switch to %1").arg(name)
                                      : pc.online ? tr("Connect to %1. This takes a few seconds.").arg(name)
                                                  : tr("%1 is offline").arg(name),
                           pc.current, pc.online || pc.current, QRect() });
    }

    if (m_Content.clipboardAvailable) {
        m_Buttons.append({ Action::ToggleClipboard, 0, 1,
                           m_Content.clipboardOn ? tr("Clipboard on") : tr("Clipboard off"),
                           m_Content.clipboardOn ? tr("Copied text is shared. Select to stop sharing it.")
                                                 : tr("Nothing you copy is shared. Select to share copied text."),
                           false, true, QRect() });
    }

    const QString qualities[] = { tr("Sharp"), tr("Balanced"), tr("Low data") };
    for (int i = 0; i < 3; i++) {
        bool current = m_Content.quality == i;
        m_Buttons.append({ Action::SetQuality, i, 1, qualities[i],
                           current ? tr("In use now: %1 Mbps").arg(m_Content.megabits[i])
                                   : tr("%1 Mbps. Reconnects, which takes a few seconds.").arg(m_Content.megabits[i]),
                           current, true, QRect() });
    }

    m_Buttons.append({ Action::ToggleFullScreen, 0, 1,
                       m_Content.fullScreen ? tr("Window") : tr("Full screen"),
                       m_Content.fullScreen ? tr("Show the stream in a window") : tr("Fill the screen with the stream"),
                       false, true, QRect() });
    m_Buttons.append({ Action::Leave, 0, 1, tr("Leave"), m_Content.closesApp ? tr("Go back to your PCs. This closes the app there, with any unsaved work.")
                                            : tr("Go back to your PCs. Everything keeps running there."),
                       false, true, QRect() });

    // Place the buttons in rows. Rows that don't fit the window continue on the next line.
    const QFontMetrics metrics(font(16));
    const int margin = px(12), gap = px(4), height = px(36), padding = px(14);
    const int maxWidth = qMax(px(200), qMin(m_Content.width - px(24), px(1100)));

    int x = margin, y = margin, row = m_Buttons.first().row, right = 0;
    for (Button& button : m_Buttons) {
        int width = metrics.horizontalAdvance(button.text) + 2 * padding;
        if (button.row != row) {
            x = margin;
            y += height + px(8);
            row = button.row;
        }
        else if (x > margin && x + width + margin > maxWidth) {
            x = margin;
            y += height + gap;
        }
        button.rect = QRect(x, y, width, height);
        x += width + gap;
        right = qMax(right, button.rect.x() + width);
    }

    m_HintY = y + height + px(8);
    m_Size = QSize(qMax(right + margin, qMin(maxWidth, px(440))), m_HintY + px(20) + px(10));
}

QImage StreamMenu::draw() const
{
    QImage image(m_Size, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);

    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setPen(Qt::NoPen);

    // The menu hangs from the top of the window, so only its lower corners are round
    const int radius = px(10);
    painter.setBrush(COLOR_INK);
    painter.drawRoundedRect(QRect(0, -radius, m_Size.width(), m_Size.height() + radius), radius, radius);

    painter.setFont(font(16));
    for (int i = 0; i < m_Buttons.size(); i++) {
        const Button& button = m_Buttons[i];
        bool focused = i == m_Focus;

        painter.setPen(focused ? QPen(COLOR_MOON, px(2)) : Qt::NoPen);
        painter.setBrush(button.current ? COLOR_MOON : COLOR_DECK);
        QRectF rect = QRectF(button.rect).adjusted(px(1), px(1), -px(1), -px(1));
        if (focused && button.current) {
            // The same color can't show the focus
            painter.setPen(QPen(COLOR_MIST, px(2)));
        }
        painter.drawRoundedRect(rect, px(4), px(4));

        painter.setPen(button.current ? COLOR_MOON_TEXT : button.enabled ? COLOR_MIST : COLOR_LINE.lighter(140));
        painter.drawText(button.rect, Qt::AlignCenter, button.text);
    }

    painter.setFont(font(13));
    painter.setPen(COLOR_DIM);
    QRect hintRect(px(14), m_HintY, m_Size.width() - px(28), px(20));
    painter.drawText(hintRect, Qt::AlignLeft | Qt::AlignVCenter,
                     painter.fontMetrics().elidedText(m_Message.isEmpty() ? m_Buttons[m_Focus].hint : m_Message, Qt::ElideRight, hintRect.width()));

    painter.end();

    // Renderers blend overlays with straight alpha
    return image.convertToFormat(QImage::Format_ARGB32);
}

int StreamMenu::buttonAt(int x, int y) const
{
    x -= (m_Content.width - m_Size.width()) / 2;
    for (int i = 0; i < m_Buttons.size(); i++) {
        if (m_Buttons[i].rect.contains(x, y)) {
            return i;
        }
    }
    return -1;
}

StreamMenu::Result StreamMenu::press(int index) const
{
    Result result;
    const Button& button = m_Buttons[index];

    if (!button.enabled) {
        return result;
    }
    if (button.current) {
        // There is nothing to change
        result.action = Action::Close;
        return result;
    }

    result.action = button.action;
    if (button.action == Action::SwitchPc) {
        result.uuid = m_Content.pcs[button.value].uuid;
    }
    else {
        result.quality = button.value;
    }
    return result;
}

StreamMenu::Result StreamMenu::focus(int index)
{
    Result result;
    if (index >= 0 && index < m_Buttons.size() && index != m_Focus) {
        m_Focus = index;
        m_Message.clear();
        result.action = Action::Redraw;
    }
    return result;
}

StreamMenu::Result StreamMenu::handleKey(const SDL_Keysym& key)
{
    Result result;

    switch (key.sym) {
    case SDLK_ESCAPE:
        result.action = Action::Close;
        return result;
    case SDLK_RETURN:
    case SDLK_KP_ENTER:
    case SDLK_SPACE:
        return press(m_Focus);
    case SDLK_LEFT:
        return focus(m_Focus - 1);
    case SDLK_RIGHT:
        return focus(m_Focus + 1);
    case SDLK_TAB:
        return focus((m_Focus + (key.mod & KMOD_SHIFT ? m_Buttons.size() - 1 : 1)) % m_Buttons.size());
    case SDLK_UP:
    case SDLK_DOWN: {
        // Go to the closest button on the next line
        bool down = key.sym == SDLK_DOWN;
        QPoint from = m_Buttons[m_Focus].rect.center();
        int best = -1, bestDistance = 0;
        for (int i = 0; i < m_Buttons.size(); i++) {
            QPoint to = m_Buttons[i].rect.center();
            int rise = down ? to.y() - from.y() : from.y() - to.y();
            if (rise > 0) {
                int distance = rise * 100 + qAbs(to.x() - from.x());
                if (best < 0 || distance < bestDistance) {
                    best = i;
                    bestDistance = distance;
                }
            }
        }
        return focus(best);
    }
    default:
        break;
    }

    // The same numbers as on the home screen
    if (key.sym >= SDLK_1 && key.sym <= SDLK_9) {
        for (int i = 0; i < m_Buttons.size(); i++) {
            if (m_Buttons[i].action == Action::SwitchPc && m_Content.pcs[m_Buttons[i].value].number == key.sym - SDLK_0) {
                if (!m_Buttons[i].enabled) {
                    // Show that it is offline
                    return focus(i);
                }
                return press(i);
            }
        }
    }
    return result;
}

StreamMenu::Result StreamMenu::handleMouseMove(int x, int y)
{
    return focus(buttonAt(x, y));
}

StreamMenu::Result StreamMenu::handleClick(int x, int y)
{
    int index = buttonAt(x, y);
    if (index >= 0) {
        return press(index);
    }

    // A click next to the menu closes it
    Result result;
    int left = (m_Content.width - m_Size.width()) / 2;
    if (!QRect(QPoint(left, 0), m_Size).contains(x, y)) {
        result.action = Action::Close;
    }
    return result;
}
