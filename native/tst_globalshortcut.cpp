// SPDX-License-Identifier: GPL-3.0-or-later
#include "globalshortcut.h"

#include <KGlobalAccel>
#include <QAction>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QProcess>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QSignalSpy>
#include <QTest>

namespace {
// Set by CI, where the test runs in its own D-Bus session with the KDE
// global shortcut daemon. Without it the test never reaches the user's
// session, so building the package cannot add shortcuts to it.
bool useDaemon()
{
    return qEnvironmentVariableIntValue("KOPYPAST_TEST_KGLOBALACCEL") == 1;
}

constexpr QLatin1String component("kopypast-test");

QAction *actionOf(GlobalShortcut &shortcut)
{
    return shortcut.findChild<QAction *>(QString(), Qt::FindDirectChildrenOnly);
}

constexpr QLatin1String service("org.kde.kglobalaccel");

bool serviceUp()
{
    return QDBusConnection::sessionBus().interface()->isServiceRegistered(service).value();
}

bool waitForRegistration(GlobalShortcut &shortcut)
{
    return QTest::qWaitFor([&] { return shortcut.registered(); }, 2000);
}
}

// QTEST_MAIN-style object on the stack, so it never has a parent.
class GlobalShortcutTest : public QObject // clazy:exclude=ctor-missing-parent-argument
{
    Q_OBJECT
    // The daemon from KOPYPAST_KGLOBALACCELD, run by the test so that it
    // can stop and restart it.
    QProcess m_daemon;

    bool startDaemon()
    {
        if (serviceUp())
            return true;
        m_daemon.setProcessChannelMode(QProcess::ForwardedChannels);
        m_daemon.start(QString::fromLocal8Bit(qgetenv("KOPYPAST_KGLOBALACCELD")), {});
        return m_daemon.waitForStarted(5000) && QTest::qWaitFor(serviceUp, 10000);
    }

    bool stopDaemon()
    {
        m_daemon.terminate();
        if (!m_daemon.waitForFinished(5000))
            m_daemon.kill();
        return QTest::qWaitFor([] { return !serviceUp(); }, 5000);
    }

private slots:
    void cleanupTestCase()
    {
        if (m_daemon.state() != QProcess::NotRunning)
            stopDaemon();
    }

    void normalized_data()
    {
        QTest::addColumn<QString>("input");
        QTest::addColumn<QString>("expected");
        QTest::newRow("empty") << QString() << QString();
        QTest::newRow("blank") << QStringLiteral("  ") << QString();
        QTest::newRow("portable") << QStringLiteral("Meta+Shift+V") << QStringLiteral("Meta+Shift+V");
        QTest::newRow("trimmed") << QStringLiteral(" Ctrl+Alt+K ") << QStringLiteral("Ctrl+Alt+K");
        QTest::newRow("reordered") << QStringLiteral("Shift+Ctrl+F5") << QStringLiteral("Ctrl+Shift+F5");
        QTest::newRow("unknown") << QStringLiteral("Ctrl+NoSuchKey") << QString();
    }

    void normalized()
    {
        QFETCH(QString, input);
        QFETCH(QString, expected);
        QCOMPARE(GlobalShortcut::normalized(input), expected);
    }

    void registersOnceBothNamesAreSet()
    {
        GlobalShortcut shortcut;
        QSignalSpy registeredSpy(&shortcut, &GlobalShortcut::registeredChanged);
        shortcut.setComponentName(component);
        QTest::qWait(10);
        QVERIFY(!shortcut.registered());
        shortcut.setText(QStringLiteral("Copy again"));
        shortcut.setActionName(QStringLiteral("names"));
        QVERIFY(waitForRegistration(shortcut));
        QCOMPARE(registeredSpy.count(), 1);
        QAction *action = actionOf(shortcut);
        QVERIFY(action);
        QCOMPARE(action->objectName(), QStringLiteral("names"));
        QCOMPARE(action->text(), QStringLiteral("Copy again"));
        QCOMPARE(action->property("componentName").toString(), component);
        // Without a display name the component shows its own name.
        QCOMPARE(action->property("componentDisplayName").toString(), component);
        shortcut.setText(QStringLiteral("Renamed"));
        QCOMPARE(action->text(), QStringLiteral("Renamed"));
    }

    void renamingRegistersANewAction()
    {
        GlobalShortcut shortcut;
        shortcut.setComponentName(component);
        shortcut.setActionName(QStringLiteral("first"));
        QVERIFY(waitForRegistration(shortcut));
        QPointer<QAction> first = actionOf(shortcut);
        shortcut.setActionName(QStringLiteral("second"));
        QVERIFY(QTest::qWaitFor([&] { return first.isNull(); }, 2000));
        QVERIFY(shortcut.registered());
        QCOMPARE(actionOf(shortcut)->objectName(), QStringLiteral("second"));
        shortcut.setActionName(QString());
        QVERIFY(QTest::qWaitFor([&] { return !shortcut.registered(); }, 2000));
        QVERIFY(!actionOf(shortcut));
    }

    void removedUnregistersUntilUndone()
    {
        GlobalShortcut shortcut;
        shortcut.setComponentName(component);
        shortcut.setActionName(QStringLiteral("removed"));
        shortcut.setShortcut(QStringLiteral("Meta+Ctrl+F6"));
        QVERIFY(waitForRegistration(shortcut));
        QSignalSpy removedSpy(&shortcut, &GlobalShortcut::removedChanged);
        shortcut.setRemoved(true);
        QVERIFY(!shortcut.registered());
        QVERIFY(!actionOf(shortcut));
        QCOMPARE(shortcut.status(), QStringLiteral("inactive"));
        // A name that changes meanwhile does not bring the action back.
        shortcut.setActionName(QStringLiteral("removed-2"));
        QTest::qWait(10);
        QVERIFY(!shortcut.registered());
        // The configured key is kept for an undo.
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Ctrl+F6"));
        shortcut.setRemoved(false);
        QVERIFY(waitForRegistration(shortcut));
        QCOMPARE(removedSpy.count(), 2);
        shortcut.setRemoved(true);
    }

    void statusWithoutTheService()
    {
        if (useDaemon())
            QSKIP("Checks the state without the shortcut service");
        GlobalShortcut shortcut;
        QCOMPARE(shortcut.status(), QStringLiteral("inactive"));
        shortcut.setComponentName(component);
        shortcut.setActionName(QStringLiteral("offline"));
        shortcut.setShortcut(QStringLiteral("Meta+Ctrl+F8"));
        QVERIFY(waitForRegistration(shortcut));
        // The configured key is kept, but nothing claims it works.
        QCOMPARE(shortcut.status(), QStringLiteral("unavailable"));
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Ctrl+F8"));
        QCOMPARE(shortcut.conflictFor(QStringLiteral("Meta+Ctrl+F8"), component, QStringLiteral("other")),
                 QString());
    }

    void triggerActivates()
    {
        GlobalShortcut shortcut;
        QSignalSpy activated(&shortcut, &GlobalShortcut::activated);
        shortcut.trigger();
        QCOMPARE(activated.count(), 0);
        shortcut.setComponentName(component);
        shortcut.setActionName(QStringLiteral("trigger"));
        QVERIFY(waitForRegistration(shortcut));
        shortcut.trigger();
        QCOMPARE(activated.count(), 1);
    }

    void shortcutPropertyIsNormalized()
    {
        GlobalShortcut shortcut;
        QSignalSpy changed(&shortcut, &GlobalShortcut::shortcutChanged);
        shortcut.setShortcut(QStringLiteral("Shift+Meta+C"));
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Shift+C"));
        QCOMPARE(changed.count(), 1);
        shortcut.setShortcut(QStringLiteral("Meta+Shift+C"));
        QCOMPARE(changed.count(), 1);
        shortcut.setShortcut(QString());
        QCOMPARE(shortcut.shortcut(), QString());
        QCOMPARE(changed.count(), 2);
    }

    void qmlImport()
    {
        QQmlEngine engine;
        engine.addImportPath(QString::fromUtf8(qgetenv("KOPYPAST_TEST_QML_PATH")));
        QQmlComponent qml(&engine);
        qml.setData("import io.github.fooftilly.kopypast.fileio 1.0\n"
                    "GlobalShortcut { componentName: \"kopypast-test\"; actionName: \"qml\";"
                    " text: \"From QML\"; shortcut: \"Meta+Alt+F7\" }",
                    QUrl());
        QScopedPointer<QObject> object(qml.create());
        QVERIFY2(object, qPrintable(qml.errorString()));
        auto *shortcut = qobject_cast<GlobalShortcut *>(object.data());
        QVERIFY(shortcut);
        QVERIFY(waitForRegistration(*shortcut));
        QCOMPARE(shortcut->shortcut(), QStringLiteral("Meta+Alt+F7"));
        QSignalSpy activated(shortcut, &GlobalShortcut::activated);
        QMetaObject::invokeMethod(shortcut, "trigger");
        QCOMPARE(activated.count(), 1);
    }

    // The service starts after the widget and later stops, without the
    // object being recreated. The configured key survives both.
    void followsServiceRestarts()
    {
        if (!useDaemon())
            QSKIP("Set KOPYPAST_TEST_KGLOBALACCEL=1 and KOPYPAST_KGLOBALACCELD in a private D-Bus session");
        QVERIFY(QDBusConnection::sessionBus().isConnected());
        QVERIFY(!serviceUp());

        GlobalShortcut shortcut;
        QSignalSpy stateSpy(&shortcut, &GlobalShortcut::stateChanged);
        shortcut.setComponentName(component);
        shortcut.setActionName(QStringLiteral("restart"));
        shortcut.setText(QStringLiteral("Restart test"));
        shortcut.setShortcut(QStringLiteral("Meta+Ctrl+F10"));
        QVERIFY(waitForRegistration(shortcut));
        QCOMPARE(shortcut.status(), QStringLiteral("unavailable"));
        QCOMPARE(shortcut.activeShortcut(), QString());

        QVERIFY(startDaemon());
        QTRY_COMPARE_WITH_TIMEOUT(shortcut.status(), QStringLiteral("active"), 10000);
        QCOMPARE(shortcut.activeShortcut(), QStringLiteral("Meta+Ctrl+F10"));
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Ctrl+F10"));

        stateSpy.clear();
        QVERIFY(stopDaemon());
        QTRY_COMPARE(shortcut.status(), QStringLiteral("unavailable"));
        QVERIFY(stateSpy.count() > 0);
        QCOMPARE(shortcut.activeShortcut(), QString());
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Ctrl+F10"));

        // The user picks another key while the service, which stored F10,
        // is away. Registering again must not bring F10 back.
        QSignalSpy shortcutSpy(&shortcut, &GlobalShortcut::shortcutChanged);
        shortcut.setShortcut(QStringLiteral("Meta+Ctrl+F11"));
        QCOMPARE(shortcutSpy.count(), 1);
        QVERIFY(startDaemon());
        QTRY_COMPARE_WITH_TIMEOUT(shortcut.activeShortcut(), QStringLiteral("Meta+Ctrl+F11"), 10000);
        QCOMPARE(shortcut.status(), QStringLiteral("active"));
        QCOMPARE(shortcut.shortcut(), QStringLiteral("Meta+Ctrl+F11"));
        QCOMPARE(shortcutSpy.count(), 1);
        KGlobalAccel::self()->removeAllShortcuts(actionOf(shortcut));
    }

    // The daemon stores the key and presses it, as KWin does for real keys.
    void pressedThroughTheDaemon()
    {
        if (!useDaemon())
            QSKIP("Set KOPYPAST_TEST_KGLOBALACCEL=1 and KOPYPAST_KGLOBALACCELD in a private D-Bus session");
        QDBusConnection bus = QDBusConnection::sessionBus();
        QVERIFY(bus.isConnected());
        QVERIFY(startDaemon());

        GlobalShortcut shortcut;
        QSignalSpy activated(&shortcut, &GlobalShortcut::activated);
        shortcut.setComponentName(component);
        shortcut.setComponentDisplayName(QStringLiteral("Kopypast test"));
        shortcut.setActionName(QStringLiteral("daemon"));
        shortcut.setText(QStringLiteral("Copy the last used snippet again"));
        shortcut.setShortcut(QStringLiteral("Meta+Ctrl+F9"));
        QVERIFY(waitForRegistration(shortcut));
        QAction *action = actionOf(shortcut);
        QVERIFY(QTest::qWaitFor([&] {
            return KGlobalAccel::self()->shortcut(action)
                == QList<QKeySequence>{QKeySequence(QStringLiteral("Meta+Ctrl+F9"))};
        }, 5000));

        QDBusMessage press = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kglobalaccel"),
            QStringLiteral("/component/kopypast_test"), QStringLiteral("org.kde.kglobalaccel.Component"),
            QStringLiteral("invokeShortcut"));
        press << QStringLiteral("daemon");
        const QDBusMessage reply = bus.call(press);
        QVERIFY2(reply.type() != QDBusMessage::ErrorMessage, qPrintable(reply.errorMessage()));
        QVERIFY(activated.wait(5000));
        QCOMPARE(activated.count(), 1);

        QCOMPARE(shortcut.status(), QStringLiteral("active"));
        QCOMPARE(shortcut.activeShortcut(), QStringLiteral("Meta+Ctrl+F9"));
        QCOMPARE(shortcut.conflictFor(QStringLiteral("Meta+Ctrl+F9"), component, QStringLiteral("daemon")),
                 QString());

        // A second action asking for the same key does not get it, and
        // says so instead of reporting the key as working.
        GlobalShortcut loser;
        loser.setComponentName(component);
        loser.setComponentDisplayName(QStringLiteral("Kopypast test"));
        loser.setActionName(QStringLiteral("loser"));
        loser.setText(QStringLiteral("Second widget"));
        loser.setShortcut(QStringLiteral("Meta+Ctrl+F9"));
        QVERIFY(waitForRegistration(loser));
        QTRY_COMPARE(loser.status(), QStringLiteral("conflict"));
        // The service's own registry holds the key for the first action only.
        const auto owners = KGlobalAccel::globalShortcutsByKey(QKeySequence(QStringLiteral("Meta+Ctrl+F9")));
        QCOMPARE(owners.size(), 1);
        QCOMPARE(owners.first().uniqueName(), QStringLiteral("daemon"));
        QVERIFY(KGlobalAccel::self()->shortcut(actionOf(loser)).isEmpty());
        QCOMPARE(loser.shortcut(), QStringLiteral("Meta+Ctrl+F9"));
        QCOMPARE(loser.activeShortcut(), QString());
        // The service keeps the component's first display name, which an
        // earlier test in this run set.
        QVERIFY(loser.conflictFor(QStringLiteral("Meta+Ctrl+F9"), component, QStringLiteral("loser"))
                    .endsWith(QStringLiteral(": Copy the last used snippet again")));
        QCOMPARE(shortcut.status(), QStringLiteral("active"));
        QCOMPARE(shortcut.activeShortcut(), QStringLiteral("Meta+Ctrl+F9"));

        // Clearing the refused key ends the conflict, and says so.
        QSignalSpy loserState(&loser, &GlobalShortcut::stateChanged);
        loser.setShortcut(QString());
        QCOMPARE(loser.status(), QStringLiteral("active"));
        QVERIFY(loserState.count() > 0);
        KGlobalAccel::self()->removeAllShortcuts(actionOf(loser));

        // Clearing the key in the widget clears it in the daemon too.
        shortcut.setShortcut(QString());
        QVERIFY(QTest::qWaitFor([&] { return KGlobalAccel::self()->shortcut(action).isEmpty(); }, 5000));
        KGlobalAccel::self()->removeAllShortcuts(action);
    }

    // Removing a widget frees its key for a new one; closing Plasma does not.
    void removedReleasesTheKey()
    {
        if (!useDaemon())
            QSKIP("Set KOPYPAST_TEST_KGLOBALACCEL=1 and KOPYPAST_KGLOBALACCELD in a private D-Bus session");
        QVERIFY(startDaemon());
        const QString key = QStringLiteral("Meta+Ctrl+F7");
        const QKeySequence sequence(key);
        const auto setUp = [&key](GlobalShortcut &shortcut, const QString &name) {
            shortcut.setComponentName(component);
            shortcut.setActionName(name);
            shortcut.setText(QStringLiteral("Copy the last used snippet again"));
            shortcut.setShortcut(key);
        };
        const auto newConflict = [&key] {
            const GlobalShortcut probe;
            return probe.conflictFor(key, component, QStringLiteral("new-widget"));
        };

        {
            GlobalShortcut oldWidget;
            setUp(oldWidget, QStringLiteral("old-widget"));
            QTRY_COMPARE(oldWidget.status(), QStringLiteral("active"));
        }
        // Destroyed without a removal, as when Plasma restarts.
        QCOMPARE(KGlobalAccel::globalShortcutsByKey(sequence).size(), 1);
        QVERIFY(!newConflict().isEmpty());

        GlobalShortcut oldWidget;
        setUp(oldWidget, QStringLiteral("old-widget"));
        QTRY_COMPARE(oldWidget.status(), QStringLiteral("active"));
        oldWidget.setRemoved(true);
        QTRY_VERIFY(KGlobalAccel::globalShortcutsByKey(sequence).isEmpty());
        QCOMPARE(newConflict(), QString());

        // Undoing the removal takes the key back, and the next removal
        // leaves it to a new widget.
        oldWidget.setRemoved(false);
        QTRY_COMPARE(oldWidget.status(), QStringLiteral("active"));
        QCOMPARE(oldWidget.activeShortcut(), key);
        oldWidget.setRemoved(true);
        QTRY_VERIFY(KGlobalAccel::globalShortcutsByKey(sequence).isEmpty());

        GlobalShortcut newWidget;
        setUp(newWidget, QStringLiteral("new-widget"));
        QTRY_COMPARE(newWidget.status(), QStringLiteral("active"));
        QCOMPARE(newWidget.activeShortcut(), key);
        newWidget.setRemoved(true);
    }
};

int main(int argc, char **argv)
{
    // Keep the test away from the user's session bus unless asked to use one.
    if (!useDaemon())
        qputenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent/kopypast-test-bus");
    QGuiApplication app(argc, argv);
    GlobalShortcutTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "tst_globalshortcut.moc"
