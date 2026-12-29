#pragma once

#include <QByteArray>
#include <QImage>
#include <QMutex>

#include <atomic>
#include <string>

#include "SDL_compat.h"
#include <SDL_ttf.h>

namespace Overlay {

enum OverlayType {
    OverlayDebug,
    OverlayStatusUpdate,
#ifdef Q_OS_WIN32
    // An image at the top, in the middle. The renderers of other platforms don't support it yet.
    OverlayMenu,
#endif
    OverlayMax
};

class IOverlayRenderer
{
public:
    virtual ~IOverlayRenderer() = default;

    virtual void notifyOverlayUpdated(OverlayType type) = 0;
};

class OverlayManager
{
public:
    OverlayManager();
    ~OverlayManager();

    bool isOverlayEnabled(OverlayType type);
    std::string getOverlayText(OverlayType type);
    void updateOverlayText(OverlayType type, const char* text);
    void setOverlayState(OverlayType type, bool enabled);
    SDL_Color getOverlayColor(OverlayType type);
    int getOverlayFontSize(OverlayType type);
    SDL_Surface* getUpdatedOverlaySurface(OverlayType type);

    // Shows an image as OverlayMenu, or hides it if the image is null
    void setMenuImage(const QImage& image);

    void setOverlayRenderer(IOverlayRenderer* renderer);

private:
    void notifyOverlayUpdatedLocked(OverlayType type);
    SDL_Surface* RenderTextOutlinedWrapped(TTF_Font* font, const char* text, SDL_Color textColor, SDL_Color outlineColor, int outlineWidth, int wrapWidth);

    struct {
        std::atomic<bool> enabled {false};
        int fontSize = 0;
        SDL_Color color = {};
        char text[1024] = {};

        TTF_Font* font = nullptr;
        SDL_Surface* surface = nullptr;
    } m_Overlays[OverlayMax];
    IOverlayRenderer* m_Renderer;
    QImage m_MenuImage;
    QByteArray m_FontData;
    QMutex m_OverlayLock;
};

}
