// SPDX-License-Identifier: GPL-3.0-or-later
#include "backuphistory.h"
#include "backupfile.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLockFile>
#include <QRegularExpression>
#include <QStandardPaths>

#include <algorithm>

namespace {
constexpr auto Permissions = QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner;

QVariantMap result(const QString &status)
{
    return {{QStringLiteral("status"), status}};
}

QString historyRoot()
{
    const auto root = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return root.isEmpty() ? QString() : QDir(root).filePath(QStringLiteral("io.github.fooftilly.kopypast/history"));
}

QString historyPath(const QString &key)
{
    // One directory per library identity; no aliases or traversal.
    static const QRegularExpression valid(QStringLiteral("\\A[a-z0-9][a-z0-9_-]{0,79}\\z"));
    const auto root = historyRoot();
    if (root.isEmpty() || !valid.match(key).hasMatch())
        return {};
    return QDir(root).filePath(key);
}

bool validId(const QString &id)
{
    static const QRegularExpression pattern(QStringLiteral("\\A[0-9]{13}-[0-9a-f]{16}\\z"));
    return pattern.match(id).hasMatch();
}

// How far ahead of the clock a snapshot of our own can be named.
constexpr qint64 MaximumClockLead = 1000;

QString digest(const QString &text)
{
    return QString::fromLatin1(QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Sha256).toHex().left(16));
}

// The snippet count of valid versioned backup content, or -1.
int snippetCount(const QString &text)
{
    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(text.toUtf8(), &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject())
        return -1;
    const auto object = doc.object();
    if (object.value(QStringLiteral("format")).toString() != QStringLiteral("io.github.fooftilly.kopypast")
            || object.value(QStringLiteral("version")).toDouble() != 1
            || !object.value(QStringLiteral("snippets")).isArray())
        return -1;
    // Full record validation belongs to the QML model.
    return object.value(QStringLiteral("snippets")).toArray().size();
}

struct Entry {
    QString id;
    qint64 createdAt = 0;
    qint64 bytes = 0;
};

// Snapshot files, newest first. Other files in the directory are ignored.
QList<Entry> entries(const QString &directory)
{
    QList<Entry> list;
    const auto files = QDir(directory).entryInfoList({QStringLiteral("*.json")}, QDir::Files | QDir::NoSymLinks);
    for (const auto &info : files) {
        const auto id = info.completeBaseName();
        if (!validId(id))
            continue;
        list.append({id, id.left(13).toLongLong(), info.size()});
    }
    std::sort(list.begin(), list.end(), [](const Entry &a, const Entry &b) {
        return a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.id > b.id;
    });
    return list;
}

bool privateDirectory(const QString &path)
{
    if (!QDir().mkpath(path))
        return false;
    // Owner-only access for the history root and each library directory.
    return QFile::setPermissions(QFileInfo(path).absolutePath(), Permissions)
        && QFile::setPermissions(path, Permissions);
}

void pruneDirectory(const QString &directory, const QVariantMap &policy, qint64 now)
{
    const auto maxCount = policy.value(QStringLiteral("maxCount"), 20).toLongLong();
    const auto maxAgeDays = policy.value(QStringLiteral("maxAgeDays"), 30).toLongLong();
    const auto maxBytes = policy.value(QStringLiteral("maxBytes"), 5 * 1024 * 1024).toLongLong();
    // A snapshot that a restore in progress still needs.
    const auto keep = policy.value(QStringLiteral("keep")).toString();
    const auto list = entries(directory);
    qint64 total = 0;
    for (qsizetype i = 0; i < list.size(); ++i) {
        const auto &entry = list.at(i);
        total += entry.bytes;
        // Always keep the newest snapshot, even past the limits.
        if (i == 0)
            continue;
        const bool tooMany = maxCount > 0 && i >= maxCount;
        const bool tooOld = maxAgeDays > 0 && now - entry.createdAt > maxAgeDays * 24 * 60 * 60 * 1000;
        const bool tooLarge = maxBytes > 0 && total > maxBytes;
        if ((tooMany || tooOld || tooLarge) && entry.id != keep)
            QFile::remove(QDir(directory).filePath(entry.id + QStringLiteral(".json")));
    }
}

QVariantMap lockFailure(const QLockFile &lock)
{
    return result(lock.error() == QLockFile::LockFailedError
                  ? QStringLiteral("busy") : QStringLiteral("lock-failed"));
}
}

QVariantMap BackupHistory::save(const QString &key, const QString &content, const QVariantMap &policy) const
{
    const auto directory = historyPath(key);
    if (directory.isEmpty())
        return result(QStringLiteral("invalid-name"));
    if (content.size() > BackupFile::MaximumBytes)
        return result(QStringLiteral("too-large"));
    if (snippetCount(content) < 0)
        return result(QStringLiteral("invalid-format"));
    if (!privateDirectory(directory))
        return result(QStringLiteral("write-failed"));

    // Widgets sharing a library may snapshot it at the same time.
    QLockFile lock(QDir(directory).filePath(QStringLiteral(".lock")));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(500))
        return lockFailure(lock);

    const auto hash = digest(content);
    const auto existing = entries(directory);
    // The newest snapshot counts as a backup only if it is readable, valid
    // and still holds the content its name claims. A damaged or edited file
    // neither makes a save unchanged nor throttles the next one.
    bool newestUsable = false;
    QString newestText;
    if (!existing.isEmpty()) {
        BackupFile reader;
        const auto newest = reader.read(QUrl::fromLocalFile(
            QDir(directory).filePath(existing.first().id + QStringLiteral(".json"))));
        newestText = newest.value(QStringLiteral("text")).toString();
        newestUsable = newest.value(QStringLiteral("status")).toString() == QStringLiteral("ok")
            && snippetCount(newestText) >= 0 && existing.first().id.endsWith(digest(newestText));
    }
    if (newestUsable && newestText == content)
        return result(QStringLiteral("unchanged"));

    auto now = QDateTime::currentMSecsSinceEpoch();
    // Automatic saves are throttled per library, across every widget and
    // settings page that observes it, from the newest usable snapshot's time.
    // Rapid saves name a snapshot a few milliseconds ahead of the clock (see
    // below), so a newest snapshot up to a second ahead still counts as
    // recent. One further ahead comes from a clock that went backwards and
    // must not block saves until the clock catches up.
    const auto minInterval = policy.value(QStringLiteral("minInterval"), 0).toLongLong();
    const auto age = existing.isEmpty() ? 0 : now - existing.first().createdAt;
    if (minInterval > 0 && newestUsable && age >= -MaximumClockLead && age < minInterval)
        return result(QStringLiteral("throttled"));
    // Keep names ordered even if the clock went backwards.
    if (!existing.isEmpty() && now <= existing.first().createdAt)
        now = existing.first().createdAt + 1;
    if (now < 0 || now > 9999999999999)
        return result(QStringLiteral("write-failed"));
    const auto id = QStringLiteral("%1-%2").arg(now, 13, 10, QLatin1Char('0')).arg(hash);
    const auto path = QDir(directory).filePath(id + QStringLiteral(".json"));
    BackupFile io;
    auto written = io.write(QUrl::fromLocalFile(path), content, false);
    if (written.value(QStringLiteral("status")).toString() != QStringLiteral("ok"))
        return written;
    if (policy.value(QStringLiteral("prune"), true).toBool())
        pruneDirectory(directory, policy, now);
    return {{QStringLiteral("status"), QStringLiteral("ok")}, {QStringLiteral("id"), id}};
}

QVariantMap BackupHistory::prune(const QString &key, const QVariantMap &policy) const
{
    const auto directory = historyPath(key);
    if (directory.isEmpty())
        return result(QStringLiteral("invalid-name"));
    if (!QFileInfo(directory).isDir())
        return result(QStringLiteral("ok"));
    QLockFile lock(QDir(directory).filePath(QStringLiteral(".lock")));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(500))
        return lockFailure(lock);
    pruneDirectory(directory, policy, QDateTime::currentMSecsSinceEpoch());
    return result(QStringLiteral("ok"));
}

QVariantList BackupHistory::list(const QString &key) const
{
    QVariantList result;
    const auto directory = historyPath(key);
    if (directory.isEmpty())
        return result;
    BackupFile io;
    const auto snapshots = entries(directory);
    for (const auto &entry : snapshots) {
        const auto value = io.read(QUrl::fromLocalFile(QDir(directory).filePath(entry.id + QStringLiteral(".json"))));
        const bool readable = value.value(QStringLiteral("status")).toString() == QStringLiteral("ok");
        const auto count = readable ? snippetCount(value.value(QStringLiteral("text")).toString()) : -1;
        result.append(QVariantMap{
            {QStringLiteral("id"), entry.id},
            {QStringLiteral("createdAt"), entry.createdAt},
            {QStringLiteral("bytes"), entry.bytes},
            {QStringLiteral("snippets"), count},
            {QStringLiteral("valid"), count >= 0},
        });
    }
    return result;
}

QVariantMap BackupHistory::read(const QString &key, const QString &id) const
{
    const auto directory = historyPath(key);
    if (directory.isEmpty() || !validId(id))
        return result(QStringLiteral("invalid-name"));
    BackupFile io;
    auto value = io.read(QUrl::fromLocalFile(QDir(directory).filePath(id + QStringLiteral(".json"))));
    if (value.value(QStringLiteral("status")).toString() != QStringLiteral("ok"))
        return value;
    if (snippetCount(value.value(QStringLiteral("text")).toString()) < 0)
        return result(QStringLiteral("invalid-format"));
    return value;
}

QVariantMap BackupHistory::clear(const QString &key) const
{
    const auto directory = historyPath(key);
    if (directory.isEmpty())
        return result(QStringLiteral("invalid-name"));
    if (!QFileInfo(directory).isDir())
        return result(QStringLiteral("ok"));
    QLockFile lock(QDir(directory).filePath(QStringLiteral(".lock")));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(500))
        return lockFailure(lock);
    bool removed = true;
    const auto snapshots = entries(directory);
    for (const auto &entry : snapshots)
        removed = QFile::remove(QDir(directory).filePath(entry.id + QStringLiteral(".json"))) && removed;
    return result(removed ? QStringLiteral("ok") : QStringLiteral("write-failed"));
}
