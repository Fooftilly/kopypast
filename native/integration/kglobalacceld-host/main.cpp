// SPDX-License-Identifier: GPL-3.0-or-later
// Runs KDE's global shortcut service on the session bus until killed.
// It grabs no keys: tests press shortcuts through its D-Bus interface.
#include <KGlobalAccelD/kglobalacceld.h>

#include <QGuiApplication>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    KGlobalAccelD daemon;
    if (!daemon.init())
        return 1;
    return app.exec();
}
