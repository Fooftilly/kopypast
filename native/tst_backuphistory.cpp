// SPDX-License-Identifier: GPL-3.0-or-later
#include "backuphistory.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QLockFile>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

// QTEST_GUILESS_MAIN creates the test object on the stack, so it never has a parent.
class BackupHistoryTest : public QObject // clazy:exclude=ctor-missing-parent-argument
{
    Q_OBJECT
private:
    QTemporaryDir data;
    BackupHistory history;
    const QVariantMap policy{{QStringLiteral("maxCount"), 20}, {QStringLiteral("maxAgeDays"), 30},
                             {QStringLiteral("maxBytes"), 5 * 1024 * 1024}};

    static QString status(const QVariantMap &v) { return v.value(QStringLiteral("status")).toString(); }
    static QString content(const QString &title, int padding = 0)
    {
        return QStringLiteral("{\"format\":\"io.github.fooftilly.kopypast\",\"version\":1,"
                              "\"snippets\":[{\"id\":\"a\",\"title\":\"%1\",\"text\":\"%2\"}]}")
            .arg(title, QString(padding + 1, QLatin1Char('x')));
    }
    QString directory(const QString &key) const
    {
        return data.filePath(QStringLiteral("io.github.fooftilly.kopypast/history/") + key);
    }
    QStringList ids(const QString &key) const
    {
        QStringList result;
        const auto snapshots = history.list(key);
        for (const auto &entry : snapshots)
            result.append(entry.toMap().value(QStringLiteral("id")).toString());
        return result;
    }
    void plant(const QString &key, qint64 createdAt, const QString &hash, const QByteArray &bytes)
    {
        QVERIFY(QDir().mkpath(directory(key)));
        QFile file(QDir(directory(key)).filePath(
            QStringLiteral("%1-%2.json").arg(createdAt, 13, 10, QLatin1Char('0')).arg(hash)));
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(bytes), bytes.size());
    }

private slots:
    void initTestCase()
    {
        QVERIFY(data.isValid());
        QVERIFY(qputenv("XDG_DATA_HOME", data.path().toUtf8()));
        QCOMPARE(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation), data.path());
    }

    void saveListRead()
    {
        const auto key = QStringLiteral("local-a");
        QCOMPARE(history.list(key), QVariantList());
        const auto saved = history.save(key, content(QStringLiteral("One")), policy);
        QCOMPARE(status(saved), QStringLiteral("ok"));
        const auto id = saved.value(QStringLiteral("id")).toString();
        QCOMPARE(ids(key), QStringList{id});
        const auto entry = history.list(key).constFirst().toMap();
        QCOMPARE(entry.value(QStringLiteral("snippets")).toInt(), 1);
        QVERIFY(entry.value(QStringLiteral("valid")).toBool());
        QVERIFY(qAbs(entry.value(QStringLiteral("createdAt")).toLongLong() - QDateTime::currentMSecsSinceEpoch()) < 60000);
        const auto read = history.read(key, id);
        QCOMPARE(status(read), QStringLiteral("ok"));
        QCOMPARE(read.value(QStringLiteral("text")).toString(), content(QStringLiteral("One")));

        // Identical content is not stored twice in a row.
        QCOMPARE(status(history.save(key, content(QStringLiteral("One")), policy)), QStringLiteral("unchanged"));
        QCOMPARE(status(history.save(key, content(QStringLiteral("Two")), policy)), QStringLiteral("ok"));
        QCOMPARE(ids(key).size(), 2);
        QVERIFY(ids(key).constFirst() > id);
    }

    void damagedNewestSnapshotIsNotABackup()
    {
        const auto key = QStringLiteral("local-damaged");
        const auto saved = history.save(key, content(QStringLiteral("A")), policy);
        QCOMPARE(status(saved), QStringLiteral("ok"));
        const auto id = saved.value(QStringLiteral("id")).toString();
        // Truncate the file but keep the name that carries the content hash.
        QFile file(QDir(directory(key)).filePath(id + QStringLiteral(".json")));
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        QCOMPARE(file.write("{\"format\""), 9);
        file.close();
        QVERIFY(status(history.read(key, id)) != QStringLiteral("ok"));

        const auto again = history.save(key, content(QStringLiteral("A")), policy);
        QCOMPARE(status(again), QStringLiteral("ok"));
        const auto newId = again.value(QStringLiteral("id")).toString();
        QVERIFY(newId > id);
        QCOMPARE(history.read(key, newId).value(QStringLiteral("text")).toString(), content(QStringLiteral("A")));
        // Now the newest file holds the content, so the next save is a no-op.
        QCOMPARE(status(history.save(key, content(QStringLiteral("A")), policy)), QStringLiteral("unchanged"));

        // A damaged recent snapshot does not throttle an automatic save
        // either: the history must end up with a readable copy.
        QFile truncated(QDir(directory(key)).filePath(newId + QStringLiteral(".json")));
        QVERIFY(truncated.open(QIODevice::WriteOnly | QIODevice::Truncate));
        QCOMPARE(truncated.write("{\"format\""), 9);
        truncated.close();
        auto throttled = policy;
        throttled.insert(QStringLiteral("minInterval"), 60 * 60 * 1000);
        for (const auto &next : {QStringLiteral("A"), QStringLiteral("B")}) {
            const auto saved = history.save(key, content(next), throttled);
            QCOMPARE(status(saved), QStringLiteral("ok"));
            const auto savedId = saved.value(QStringLiteral("id")).toString();
            QCOMPARE(history.read(key, savedId).value(QStringLiteral("text")).toString(), content(next));
            // With a readable newest snapshot, the next automatic save waits.
            QCOMPARE(status(history.save(key, content(QStringLiteral("C")), throttled)), QStringLiteral("throttled"));
            QFile damage(QDir(directory(key)).filePath(savedId + QStringLiteral(".json")));
            QVERIFY(damage.open(QIODevice::WriteOnly | QIODevice::Truncate));
            QCOMPARE(damage.write("[]"), 2);
            damage.close();
            QTest::qWait(2);
        }
    }

    void throttleIsPerLibrary()
    {
        const auto key = QStringLiteral("local-throttle");
        auto throttled = policy;
        throttled.insert(QStringLiteral("minInterval"), 60 * 60 * 1000);
        QCOMPARE(status(history.save(key, content(QStringLiteral("A")), throttled)), QStringLiteral("ok"));
        // Any caller, such as a second widget, is throttled by the newest file.
        BackupHistory other;
        QCOMPARE(status(other.save(key, content(QStringLiteral("B")), throttled)), QStringLiteral("throttled"));
        QCOMPARE(ids(key).size(), 1);
        // Explicit saves, such as before a restore, are not.
        QCOMPARE(status(other.save(key, content(QStringLiteral("B")), policy)), QStringLiteral("ok"));
        QCOMPARE(ids(key).size(), 2);
        // Once the newest snapshot is old enough, automatic saves resume.
        auto shortInterval = policy;
        shortInterval.insert(QStringLiteral("minInterval"), 1);
        QTest::qWait(5);
        QCOMPARE(status(other.save(key, content(QStringLiteral("C")), shortInterval)), QStringLiteral("ok"));
    }

    void keptSnapshotSurvivesPruning()
    {
        const auto key = QStringLiteral("local-keep");
        auto two = policy;
        two.insert(QStringLiteral("maxCount"), 2);
        const auto oldest = history.save(key, content(QStringLiteral("A")), two).value(QStringLiteral("id")).toString();
        QTest::qWait(2);
        QCOMPARE(status(history.save(key, content(QStringLiteral("B")), two)), QStringLiteral("ok"));
        QTest::qWait(2);
        auto keep = two;
        keep.insert(QStringLiteral("keep"), oldest);
        QCOMPARE(status(history.save(key, content(QStringLiteral("C")), keep)), QStringLiteral("ok"));
        QCOMPARE(ids(key).size(), 3);
        QVERIFY(ids(key).contains(oldest));
        // Without keep, the next save prunes back to the limit.
        QTest::qWait(2);
        QCOMPARE(status(history.save(key, content(QStringLiteral("D")), two)), QStringLiteral("ok"));
        QCOMPARE(ids(key).size(), 2);
        QVERIFY(!ids(key).contains(oldest));
    }

    void deferredPruningKeepsEverySnapshot()
    {
        const auto key = QStringLiteral("local-deferred");
        QStringList before;
        for (const auto &title : {QStringLiteral("A"), QStringLiteral("B"), QStringLiteral("C")}) {
            before.append(history.save(key, content(title), policy).value(QStringLiteral("id")).toString());
            QTest::qWait(2);
        }
        QCOMPARE(ids(key).size(), 3);
        // Every older snapshot is past this byte budget.
        auto tight = policy;
        tight.insert(QStringLiteral("maxBytes"), 1);
        auto deferred = tight;
        deferred.insert(QStringLiteral("prune"), false);
        const auto saved = history.save(key, content(QStringLiteral("D")), deferred);
        QCOMPARE(status(saved), QStringLiteral("ok"));
        const auto kept = ids(key);
        QCOMPARE(kept.size(), 4);
        for (const auto &id : before)
            QVERIFY2(kept.contains(id), qPrintable(id));
        // prune() applies the same limits later; the newest always stays.
        QCOMPARE(status(history.prune(key, tight)), QStringLiteral("ok"));
        QCOMPARE(ids(key), QStringList{saved.value(QStringLiteral("id")).toString()});
        QCOMPARE(status(history.prune(QStringLiteral("../escape"), tight)), QStringLiteral("invalid-name"));
        QCOMPARE(status(history.prune(QStringLiteral("local-missing"), tight)), QStringLiteral("ok"));
    }

    void privatePermissions()
    {
        const auto key = QStringLiteral("local-private");
        const auto saved = history.save(key, content(QStringLiteral("Secret")), policy);
        QCOMPARE(status(saved), QStringLiteral("ok"));
        const auto owner = QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner;
        const auto others = QFileDevice::ReadGroup | QFileDevice::WriteGroup | QFileDevice::ExeGroup
            | QFileDevice::ReadOther | QFileDevice::WriteOther | QFileDevice::ExeOther;
        QCOMPARE(QFile::permissions(directory(key)) & (owner | others), owner);
        QCOMPARE(QFile::permissions(QFileInfo(directory(key)).absolutePath()) & others, QFileDevice::Permissions());
        const auto file = QDir(directory(key)).filePath(saved.value(QStringLiteral("id")).toString() + QStringLiteral(".json"));
        QCOMPARE(QFile::permissions(file) & others, QFileDevice::Permissions());
    }

    void rejectsInvalidInput()
    {
        QCOMPARE(status(history.save(QStringLiteral("../escape"), content(QStringLiteral("x")), policy)), QStringLiteral("invalid-name"));
        QCOMPARE(status(history.save(QStringLiteral("Upper"), content(QStringLiteral("x")), policy)), QStringLiteral("invalid-name"));
        QCOMPARE(status(history.save(QStringLiteral("local-b"), QStringLiteral("[]"), policy)), QStringLiteral("invalid-format"));
        QCOMPARE(status(history.save(QStringLiteral("local-b"), QStringLiteral("{broken"), policy)), QStringLiteral("invalid-format"));
        QCOMPARE(status(history.read(QStringLiteral("local-b"), QStringLiteral("../../x"))), QStringLiteral("invalid-name"));
        QCOMPARE(history.list(QStringLiteral("local-b")), QVariantList());
    }

    void corruptSnapshotsAreReportedNotRestored()
    {
        const auto key = QStringLiteral("local-corrupt");
        plant(key, 1000000000000, QStringLiteral("0123456789abcdef"), "{not json");
        plant(key, 1000000000001, QStringLiteral("fedcba9876543210"), "{\"format\":\"other\"}");
        // Files that are not snapshots are ignored and never removed.
        plant(key, 1, QStringLiteral("zz"), "ignored");
        QFile foreign(QDir(directory(key)).filePath(QStringLiteral("notes.json")));
        QVERIFY(foreign.open(QIODevice::WriteOnly));
        foreign.close();
        const auto list = history.list(key);
        QCOMPARE(list.size(), 2);
        for (const auto &entry : list)
            QVERIFY(!entry.toMap().value(QStringLiteral("valid")).toBool());
        QCOMPARE(status(history.read(key, QStringLiteral("1000000000000-0123456789abcdef"))), QStringLiteral("invalid-format"));
        // A new snapshot is still written next to them.
        QCOMPARE(status(history.save(key, content(QStringLiteral("Good")), policy)), QStringLiteral("ok"));
        QCOMPARE(history.list(key).constFirst().toMap().value(QStringLiteral("valid")).toBool(), true);
        QVERIFY(foreign.exists());
    }

    void pruneByCount()
    {
        const auto key = QStringLiteral("shared-count");
        QVariantMap small = policy;
        small.insert(QStringLiteral("maxCount"), 3);
        for (int i = 0; i < 6; ++i)
            QCOMPARE(status(history.save(key, content(QString::number(i)), small)), QStringLiteral("ok"));
        const auto list = history.list(key);
        QCOMPARE(list.size(), 3);
        QCOMPARE(status(history.read(key, list.first().toMap().value(QStringLiteral("id")).toString())), QStringLiteral("ok"));
        QVERIFY(history.read(key, list.first().toMap().value(QStringLiteral("id")).toString())
                    .value(QStringLiteral("text")).toString().contains(QStringLiteral("\"5\"")));
    }

    void pruneByAge()
    {
        const auto key = QStringLiteral("shared-age");
        const auto now = QDateTime::currentMSecsSinceEpoch();
        const auto day = qint64(24) * 60 * 60 * 1000;
        plant(key, now - 40 * day, QStringLiteral("1111111111111111"), content(QStringLiteral("Old")).toUtf8());
        plant(key, now - 10 * day, QStringLiteral("2222222222222222"), content(QStringLiteral("Recent")).toUtf8());
        QCOMPARE(status(history.save(key, content(QStringLiteral("New")), policy)), QStringLiteral("ok"));
        QCOMPARE(history.list(key).size(), 2);

        // An expired snapshot goes once a newer one exists.
        const auto lone = QStringLiteral("shared-lone");
        plant(lone, now - 90 * day, QStringLiteral("3333333333333333"), content(QStringLiteral("Ancient")).toUtf8());
        QCOMPARE(status(history.save(lone, content(QStringLiteral("Ancient")), policy)), QStringLiteral("ok"));
        QCOMPARE(history.list(lone).size(), 1);
    }

    void pruneBySizeKeepsNewest()
    {
        const auto key = QStringLiteral("shared-size");
        QVariantMap tight = policy;
        tight.insert(QStringLiteral("maxBytes"), 3000);
        for (int i = 0; i < 4; ++i)
            QCOMPARE(status(history.save(key, content(QString::number(i), 1000), tight)), QStringLiteral("ok"));
        qint64 total = 0;
        const auto snapshots = history.list(key);
        for (const auto &entry : snapshots)
            total += entry.toMap().value(QStringLiteral("bytes")).toLongLong();
        QVERIFY(total <= 3000);
        QCOMPARE(history.list(key).size(), 2);

        // A snapshot larger than the whole budget is still kept as the newest.
        QCOMPARE(status(history.save(key, content(QStringLiteral("big"), 5000), tight)), QStringLiteral("ok"));
        QCOMPARE(history.list(key).size(), 1);
    }

    void throttleCountsSnapshotsJustAhead()
    {
        const auto key = QStringLiteral("local-ahead");
        auto throttled = policy;
        throttled.insert(QStringLiteral("minInterval"), 60 * 60 * 1000);
        const auto text = content(QStringLiteral("Ahead"));
        const auto hash = QString::fromLatin1(QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Sha256).toHex().left(16));
        // Rapid saves name snapshots a millisecond or so ahead of the clock.
        plant(key, QDateTime::currentMSecsSinceEpoch() + 500, hash, text.toUtf8());
        QCOMPARE(status(history.save(key, content(QStringLiteral("Next")), throttled)), QStringLiteral("throttled"));
        // A snapshot far ahead comes from a clock that went backwards and
        // does not block automatic saves.
        QCOMPARE(status(history.clear(key)), QStringLiteral("ok"));
        plant(key, QDateTime::currentMSecsSinceEpoch() + qint64(1000) * 60 * 60 * 24, hash, text.toUtf8());
        QCOMPARE(status(history.save(key, content(QStringLiteral("Next")), throttled)), QStringLiteral("ok"));
    }

    void clockGoingBackwards()
    {
        const auto key = QStringLiteral("local-clock");
        const qint64 future = QDateTime::currentMSecsSinceEpoch() + qint64(1000) * 60 * 60 * 24 * 365;
        plant(key, future, QStringLiteral("4444444444444444"), content(QStringLiteral("Future")).toUtf8());
        const auto saved = history.save(key, content(QStringLiteral("Now")), policy);
        QCOMPARE(status(saved), QStringLiteral("ok"));
        QCOMPARE(ids(key).constFirst(), saved.value(QStringLiteral("id")).toString());
    }

    void keysStaySeparateAndClear()
    {
        QCOMPARE(status(history.save(QStringLiteral("shared-one"), content(QStringLiteral("A")), policy)), QStringLiteral("ok"));
        QCOMPARE(status(history.save(QStringLiteral("shared-two"), content(QStringLiteral("B")), policy)), QStringLiteral("ok"));
        QCOMPARE(status(history.clear(QStringLiteral("shared-one"))), QStringLiteral("ok"));
        QCOMPARE(history.list(QStringLiteral("shared-one")).size(), 0);
        QCOMPARE(history.list(QStringLiteral("shared-two")).size(), 1);
        QCOMPARE(status(history.clear(QStringLiteral("never-used"))), QStringLiteral("ok"));
    }

    void concurrentWriterIsReportedBusy()
    {
        const auto key = QStringLiteral("shared-busy");
        QCOMPARE(status(history.save(key, content(QStringLiteral("A")), policy)), QStringLiteral("ok"));
        QLockFile other(QDir(directory(key)).filePath(QStringLiteral(".lock")));
        QVERIFY(other.tryLock(0));
        QCOMPARE(status(history.save(key, content(QStringLiteral("B")), policy)), QStringLiteral("busy"));
        other.unlock();
        QCOMPARE(status(history.save(key, content(QStringLiteral("B")), policy)), QStringLiteral("ok"));
        // A second writer with the same pre-change state adds nothing.
        BackupHistory second;
        QCOMPARE(status(second.save(key, content(QStringLiteral("B")), policy)), QStringLiteral("unchanged"));
        QCOMPARE(history.list(key).size(), 2);
    }

    void qmlImport()
    {
        QQmlEngine engine;
        engine.addImportPath(qEnvironmentVariable("KOPYPAST_TEST_QML_PATH"));
        QQmlComponent component(&engine);
        component.setData("import io.github.fooftilly.kopypast.fileio 1.0\nBackupHistory {}", QUrl());
        QScopedPointer<QObject> object(component.create());
        QVERIFY2(object, qPrintable(component.errorString()));
    }
};

QTEST_GUILESS_MAIN(BackupHistoryTest)
#include "tst_backuphistory.moc"
