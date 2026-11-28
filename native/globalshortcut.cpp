// SPDX-License-Identifier: GPL-3.0-or-later
#include "globalshortcut.h"

#include <KGlobalAccel>
#include <QAction>
#include <QKeySequence>
#include <QMetaObject>

GlobalShortcut::GlobalShortcut(QObject *parent)
    : QObject(parent)
{
    connect(KGlobalAccel::self(), &KGlobalAccel::globalShortcutChanged, this,
            &GlobalShortcut::onGlobalShortcutChanged);
}

GlobalShortcut::~GlobalShortcut()
{
    // Destroying the action marks it inactive in the service. Its keys stay
    // assigned, so the shortcut works again after Plasma restarts.
    delete m_action.data();
}

QString GlobalShortcut::normalized(const QString &shortcut)
{
    const QString trimmed = shortcut.trimmed();
    if (trimmed.isEmpty())
        return {};
    for (const auto format : {QKeySequence::PortableText, QKeySequence::NativeText}) {
        const QKeySequence sequence = QKeySequence::fromString(trimmed, format);
        if (sequence.isEmpty())
            continue;
        bool known = true;
        for (int i = 0; i < sequence.count(); ++i) {
            if (sequence[i].key() == Qt::Key_unknown)
                known = false;
        }
        if (known)
            return sequence.toString(QKeySequence::PortableText);
    }
    return {};
}

void GlobalShortcut::setComponentName(const QString &name)
{
    if (name == m_componentName)
        return;
    m_componentName = name;
    Q_EMIT componentNameChanged();
    scheduleRegistration();
}

void GlobalShortcut::setComponentDisplayName(const QString &name)
{
    if (name == m_componentDisplayName)
        return;
    m_componentDisplayName = name;
    Q_EMIT componentDisplayNameChanged();
    if (m_action)
        m_action->setProperty("componentDisplayName", name);
}

void GlobalShortcut::setActionName(const QString &name)
{
    if (name == m_actionName)
        return;
    m_actionName = name;
    Q_EMIT actionNameChanged();
    scheduleRegistration();
}

void GlobalShortcut::setText(const QString &text)
{
    if (text == m_text)
        return;
    m_text = text;
    Q_EMIT textChanged();
    if (m_action)
        m_action->setText(text);
}

void GlobalShortcut::setShortcut(const QString &shortcut)
{
    const QString value = normalized(shortcut);
    if (value == m_shortcut)
        return;
    m_shortcut = value;
    Q_EMIT shortcutChanged();
    applyShortcut();
}

void GlobalShortcut::trigger()
{
    if (m_action)
        m_action->trigger();
}

// Names are often set one after another, so register once they settle.
void GlobalShortcut::scheduleRegistration()
{
    if (m_registrationScheduled)
        return;
    m_registrationScheduled = true;
    QMetaObject::invokeMethod(this, &GlobalShortcut::registerAction, Qt::QueuedConnection);
}

void GlobalShortcut::registerAction()
{
    m_registrationScheduled = false;
    if (m_action && m_action->property("componentName").toString() == m_componentName
        && m_action->objectName() == m_actionName)
        return;
    unregisterAction();
    if (m_componentName.isEmpty() || m_actionName.isEmpty())
        return;

    auto *action = new QAction(this);
    action->setObjectName(m_actionName);
    action->setText(m_text);
    action->setProperty("componentName", m_componentName);
    action->setProperty("componentDisplayName",
                        m_componentDisplayName.isEmpty() ? m_componentName : m_componentDisplayName);
    connect(action, &QAction::triggered, this, &GlobalShortcut::activated);
    m_action = action;
    // No default key: any default could take a key another program uses.
    m_applying = true;
    KGlobalAccel::self()->setDefaultShortcut(action, {}, KGlobalAccel::NoAutoloading);
    m_applying = false;
    applyShortcut();
    Q_EMIT registeredChanged();
}

void GlobalShortcut::unregisterAction()
{
    if (!m_action)
        return;
    delete m_action.data();
    Q_EMIT registeredChanged();
}

void GlobalShortcut::applyShortcut()
{
    if (!m_action)
        return;
    QList<QKeySequence> keys;
    if (!m_shortcut.isEmpty())
        keys.append(QKeySequence::fromString(m_shortcut, QKeySequence::PortableText));
    // The widget's configuration is the source of the key, so the stored
    // keys are replaced rather than loaded.
    // KGlobalAccel reports what the service stored, which is empty when it
    // cannot be reached. That must not clear the key the user configured.
    m_applying = true;
    KGlobalAccel::self()->setShortcut(m_action, keys, KGlobalAccel::NoAutoloading);
    m_applying = false;
}

// The user changed the key in System Settings.
void GlobalShortcut::onGlobalShortcutChanged(QAction *action, const QKeySequence &sequence)
{
    if (m_applying || !m_action || action != m_action)
        return;
    const QString value = sequence.toString(QKeySequence::PortableText);
    if (value == m_shortcut)
        return;
    m_shortcut = value;
    Q_EMIT shortcutChanged();
}
