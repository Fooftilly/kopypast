// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Which Kopypast release built this module, and against which Qt.
// The widget only uses the types an import provides, so a missing or older
// module is treated as absent for features it lacks.
class ModuleInfo : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString builtWithQt READ builtWithQt CONSTANT)
    Q_PROPERTY(QString runningQt READ runningQt CONSTANT)
public:
    explicit ModuleInfo(QObject *parent = nullptr) : QObject(parent) {}
    static QString version() { return QStringLiteral(KOPYPAST_VERSION); }
    static QString builtWithQt() { return QStringLiteral(QT_VERSION_STR); }
    static QString runningQt() { return QString::fromLatin1(qVersion()); }
};
