// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad Qt code for checking that Clazy runs and reports. It is never
// compiled into the module or its tests. Each block must trigger the check
// named in its comment; native/run-clazy.sh checks that before analysing.
#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>

int knownBad(QObject *owner, const QHash<QString, int> &counts)
{
    // lambda-in-connect: the lambda outlives the local it captures.
    int calls = 0;
    QObject::connect(owner, &QObject::destroyed, [&calls] { ++calls; });

    // connect-non-signal: deleteLater is a slot, not a signal.
    QObject::connect(owner, &QObject::deleteLater, owner, &QObject::deleteLater);

    // container-anti-pattern: builds a temporary list just to count it.
    const auto size = counts.values().size();

    // qstring-arg: chained arg() calls instead of one multi-arg call.
    const QString text = QString::fromLatin1("%1 %2").arg(QString::number(size)).arg(QString::number(calls));
    return text.size();
}
