// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QAction;
class QKeySequence;

// A system-wide shortcut registered with KDE's global shortcut service, which
// also lists it in System Settings → Shortcuts. The widget owns the key: it
// sets `shortcut` from its configuration and follows changes made in System
// Settings through `shortcutChanged`.
//
// The action is registered once componentName and actionName are both set.
// Changing either name afterwards registers a new action.
class GlobalShortcut : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString componentName READ componentName WRITE setComponentName NOTIFY componentNameChanged)
    Q_PROPERTY(QString componentDisplayName READ componentDisplayName WRITE setComponentDisplayName NOTIFY componentDisplayNameChanged)
    Q_PROPERTY(QString actionName READ actionName WRITE setActionName NOTIFY actionNameChanged)
    Q_PROPERTY(QString text READ text WRITE setText NOTIFY textChanged)
    // In QKeySequence::PortableText, such as "Meta+Shift+V"; empty for none.
    Q_PROPERTY(QString shortcut READ shortcut WRITE setShortcut NOTIFY shortcutChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)
public:
    explicit GlobalShortcut(QObject *parent = nullptr);
    ~GlobalShortcut() override;

    QString componentName() const { return m_componentName; }
    void setComponentName(const QString &name);
    QString componentDisplayName() const { return m_componentDisplayName; }
    void setComponentDisplayName(const QString &name);
    QString actionName() const { return m_actionName; }
    void setActionName(const QString &name);
    QString text() const { return m_text; }
    void setText(const QString &text);
    QString shortcut() const { return m_shortcut; }
    void setShortcut(const QString &shortcut);
    bool registered() const { return !m_action.isNull(); }

    // Accepts portable text and, for values a key sequence editor stored in
    // the user's language, native text. Returns portable text, or an empty
    // string for an empty or unknown sequence.
    static QString normalized(const QString &shortcut);

    // Activates the shortcut as if its keys were pressed. For tests.
    Q_INVOKABLE void trigger();

Q_SIGNALS:
    void componentNameChanged();
    void componentDisplayNameChanged();
    void actionNameChanged();
    void textChanged();
    void shortcutChanged();
    void registeredChanged();
    void activated();

private:
    void scheduleRegistration();
    void registerAction();
    void unregisterAction();
    void applyShortcut();
    void onGlobalShortcutChanged(QAction *action, const QKeySequence &sequence);

    QString m_componentName;
    QString m_componentDisplayName;
    QString m_actionName;
    QString m_text;
    QString m_shortcut;
    QPointer<QAction> m_action;
    bool m_registrationScheduled = false;
    // Inside our own call to KGlobalAccel, whose echo is not a user change.
    bool m_applying = false;
};
