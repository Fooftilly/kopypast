// SPDX-License-Identifier: GPL-3.0-or-later
#include "clipboard.h"

#include <QClipboard>
#include <QElapsedTimer>
#include <QEvent>
#include <QGuiApplication>
#include <QMimeData>
#include <QPainter>
#include <QRasterWindow>
#include <QTimer>

#include <cstdio>
#include <memory>

namespace {
void marker(const char *value)
{
    std::puts(value);
    std::fflush(stdout);
}

// Wayland compositors map a surface only after it commits a buffer, so a
// bare QWindow never receives pointer focus or activation. Paint a frame.
// It is the program's only, top-level window, so it never has a parent.
class PeerWindow : public QRasterWindow // clazy:exclude=ctor-missing-parent-argument
{
    Q_OBJECT
public:
    int clicks = 0;
protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter(this).fillRect(QRect(QPoint(), size()), Qt::white);
    }
    bool event(QEvent *event) override
    {
        if (event->type() == QEvent::MouseButtonRelease)
            ++clicks;
        return QRasterWindow::event(event);
    }
};
}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    if (app.arguments().size() != 3)
        return 2;
    const auto role = app.arguments().at(1);
    const auto kind = app.arguments().at(2);
    if ((role != QStringLiteral("writer") && role != QStringLiteral("reader"))
            || (kind != QStringLiteral("text") && kind != QStringLiteral("empty")))
        return 2;
    const bool writer = role == QStringLiteral("writer");
    const auto expected = kind == QStringLiteral("empty") ? QString()
        : QStringLiteral("    Kopypast native clipboard\n<b>literal</b>\tčćž 日本語 😀\n\n");
    const bool wayland = QGuiApplication::platformName().startsWith(QStringLiteral("wayland"));
    PeerWindow window;
    window.resize(640, 480);
    if (wayland)
        window.showFullScreen();
    else
        window.show();

    bool waiting = false;
    bool started = false;
    bool sentinel = false;
    int sentinelClicks = 0;
    QElapsedTimer readTime;
    QTimer timer;
    timer.setInterval(50);
    QObject::connect(&timer, &QTimer::timeout, &app, [&] {
        if (!started) {
            if (!window.isExposed() || (wayland && window.width() < 1000))
                return;
            if (wayland) {
                if (!waiting) {
                    marker(writer ? "KOPYPAST_NATIVE_WRITER_WAITING" : "KOPYPAST_NATIVE_READER_WAITING");
                    waiting = true;
                }
                if (window.clicks == 0 || !window.isActive())
                    return;
            }
            if (writer && !sentinel) {
                // Set a nonempty sentinel first; copying an empty string
                // must not leave the previous value available.
                QGuiApplication::clipboard()->setText(QStringLiteral("previous clipboard contents"));
                sentinel = true;
                sentinelClicks = window.clicks;
            }
            // Compositors such as Weston ignore a second selection that
            // reuses the input serial of the current one. A user's later copy
            // comes from new input, so wait for another click on Wayland.
            if (writer && wayland && window.clicks == sentinelClicks)
                return;
            started = true;
            if (writer) {
                {
                    Clipboard candidate;
                    if (!candidate.copyText(expected)) {
                        app.exit(3);
                        return;
                    }
                }
                marker("KOPYPAST_NATIVE_WRITER_READY");
                timer.stop();
                return;
            }
            marker("KOPYPAST_NATIVE_READER_READY");
            readTime.start();
        }

        const auto *clipboard = QGuiApplication::clipboard();
        const auto *mime = clipboard->mimeData(QClipboard::Clipboard);
        // Require an actual text offer, including for empty text. An absent
        // selection is not evidence that the writer transferred empty text.
        if (mime && mime->hasText() && clipboard->text(QClipboard::Clipboard) == expected) {
            marker("KOPYPAST_NATIVE_TRANSFER_OK");
            app.quit();
        } else if (readTime.elapsed() > 10000) {
            std::fprintf(stderr, "Clipboard did not transfer expected %s value\n", kind.toUtf8().constData());
            app.exit(4);
        }
    });
    timer.start();
    QTimer::singleShot(65000, &app, [&] { app.exit(5); });
    return app.exec();
}

#include "clipboardpeer.moc"
