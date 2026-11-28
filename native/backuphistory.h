// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Opt-in automatic snapshots of a snippet library, stored privately under
// $XDG_DATA_HOME/io.github.fooftilly.kopypast/history/<key>/. Each snapshot
// is a new versioned backup file; existing snapshots are never rewritten.
class BackupHistory : public QObject
{
    Q_OBJECT
    QML_ELEMENT
public:
    explicit BackupHistory(QObject *parent = nullptr) : QObject(parent) {}

    // Saves content (versioned backup JSON) unless it equals the newest
    // snapshot, then prunes by policy: maxCount, maxAgeDays, maxBytes. The
    // newest snapshot, and the snapshot named by policy "keep", are always
    // kept. With policy "prune" false, nothing is removed; a restore uses
    // this and calls prune() only once it has succeeded. With policy
    // "minInterval" (ms), nothing is saved while the newest snapshot is
    // younger than that. Returns status "ok" with id, "unchanged",
    // "throttled", or an error status.
    Q_INVOKABLE QVariantMap save(const QString &key, const QString &content, const QVariantMap &policy) const;
    // Removes snapshots past the policy limits, as save() does.
    Q_INVOKABLE QVariantMap prune(const QString &key, const QVariantMap &policy) const;
    // Newest first: { id, createdAt (ms since epoch), bytes, snippets, valid }.
    Q_INVOKABLE QVariantList list(const QString &key) const;
    // { status, text } for one snapshot, validated like a shared library.
    Q_INVOKABLE QVariantMap read(const QString &key, const QString &id) const;
    // Removes every snapshot of key.
    Q_INVOKABLE QVariantMap clear(const QString &key) const;
};
