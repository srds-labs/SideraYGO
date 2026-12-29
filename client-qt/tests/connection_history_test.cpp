#include "connection_history.h"
#include "client_controller.h"
#include "duel_session.h"
#include "duel_protocol.h"
#include <QCoreApplication>
#include <QSettings>
#include <QDir>
#include <QFileInfo>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

using namespace sidera;

class ConnectionHistoryTest : public QObject {
    Q_OBJECT
private slots:
    void initTestCase() {
        QVERIFY(dir_.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("ConnectionHistoryTests");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, dir_.path());
        QSettings().clear();
        QSettings().sync();
    }

    void recordsOnlySuccessfulJoinData() {
        ConnectionHistory history;
        QVERIFY(history.entries().isEmpty());
        QVERIFY(history.lastNickname().isEmpty());
        history.rememberJoined("mygo.superpre.pro", 888, "神人都市泞子", "time0,M#1231", false);
        const QVariantList entries = history.entries();
        QCOMPARE(entries.size(), 1);
        const QVariantMap entry = entries.first().toMap();
        QCOMPARE(entry.value("address").toString(), QStringLiteral("mygo.superpre.pro"));
        QCOMPARE(entry.value("port").toInt(), 888);
        QCOMPARE(entry.value("password").toString(), QStringLiteral("time0,M#1231"));
        QCOMPARE(entry.value("label").toString(), QStringLiteral("mygo.superpre.pro:888 time0,M#1231"));
        QCOMPARE(history.lastNickname(), QStringLiteral("神人都市泞子"));
        QCOMPARE(history.latest().value("port").toInt(), 888);
    }

    void createdOnlyRemembersNickname() {
        ConnectionHistory history;
        history.clearAll();
        history.rememberJoined("mygo.superpre.pro", 888, "房主昵称", "我的房间密码", true);
        QVERIFY(history.entries().isEmpty());
        QCOMPARE(history.lastNickname(), QStringLiteral("房主昵称"));
    }

    void dedupeMovesToFrontAndDistinguishesParams() {
        ConnectionHistory history;
        history.clearAll();
        history.rememberJoined("a.example", 888, "n", "time0,M#1231");
        history.rememberJoined("b.example", 888, "n", "NS");
        history.rememberJoined("a.example", 888, "n", "NS,time0,M#1231");
        history.rememberJoined("a.example", 888, "n", "time0,M#1231"); // 已有：去重并置顶
        const QVariantList entries = history.entries();
        QCOMPARE(entries.size(), 3);
        QCOMPARE(entries[0].toMap().value("password").toString(), QStringLiteral("time0,M#1231"));
        QCOMPARE(entries[1].toMap().value("password").toString(), QStringLiteral("NS,time0,M#1231"));
        QCOMPARE(entries[2].toMap().value("address").toString(), QStringLiteral("b.example"));
        // 同地址端口但入房参数不同视为不同条目。
        history.rememberJoined("a.example", 888, "n", "NS,AI");
        QCOMPARE(history.entries().size(), 4);
        QCOMPARE(history.entries().first().toMap().value("password").toString(), QStringLiteral("NS,AI"));
    }

    void capsAtTwentyEntries() {
        ConnectionHistory history;
        history.clearAll();
        for (int i = 0; i < 25; ++i)
            history.rememberJoined(QStringLiteral("host%1.example").arg(i), 8000 + i, "n", QStringLiteral("p%1").arg(i));
        const QVariantList entries = history.entries();
        QCOMPARE(entries.size(), 20);
        QCOMPARE(entries.first().toMap().value("address").toString(), QStringLiteral("host24.example"));
        QCOMPARE(entries.last().toMap().value("address").toString(), QStringLiteral("host5.example"));
    }

    void persistsAcrossInstances() {
        ConnectionHistory writer;
        writer.clearAll();
        writer.rememberJoined("mygo.superpre.pro", 888, "最近昵称", "time0,M#1231");
        writer.rememberJoined("other.example", 999, "最近昵称", "NS");
        {
            ConnectionHistory reader;
            QCOMPARE(reader.lastNickname(), QStringLiteral("最近昵称"));
            QCOMPARE(reader.entries().size(), 2);
            QCOMPARE(reader.latest().value("address").toString(), QStringLiteral("other.example"));
            QCOMPARE(reader.latest().value("password").toString(), QStringLiteral("NS"));
            // 修改选项不影响存储内容。
            reader.removeEntry(0);
            QCOMPARE(reader.entries().size(), 1);
        }
        {
            ConnectionHistory again;
            QCOMPARE(again.entries().size(), 1);
            QCOMPARE(again.entries().first().toMap().value("address").toString(), QStringLiteral("mygo.superpre.pro"));
            QCOMPARE(again.lastNickname(), QStringLiteral("最近昵称"));
        }
    }

    void clampsProtocolUnitsAndRejectsInvalid() {
        ConnectionHistory history;
        history.clearAll();
        // 超过 19 个 UTF-16 单元截断；内嵌 NUL 去除；末尾半个代理对去掉。
        const QString longNick = QStringLiteral("0123456789ABCDEFGHIJ");
        history.rememberJoined("host.example", 888, longNick, "0123456789abcdefghij");
        QCOMPARE(history.lastNickname().size(), 19);
        QCOMPARE(history.lastNickname(), QStringLiteral("0123456789ABCDEFGHI"));
        QCOMPARE(history.latest().value("password").toString(), QStringLiteral("0123456789abcdefghi"));
        history.clearAll();
        QString surrogate = QString(18, 'a') + QChar(0xD83D); // 末尾半个代理对
        history.rememberJoined("host.example", 888, surrogate, QStringLiteral("p\0q"));
        QCOMPARE(history.lastNickname().size(), 18);
        QCOMPARE(history.latest().value("password").toString(), QStringLiteral("pq"));
        // 非法端口与空地址不写入。
        history.clearAll();
        history.rememberJoined("host.example", 0, "n", "p");
        history.rememberJoined("host.example", 70000, "n", "p");
        history.rememberJoined("   ", 888, "n", "p");
        QVERIFY(history.entries().isEmpty());
        QCOMPARE(history.lastNickname(), QStringLiteral("n")); // 昵称仍随成功连接更新
        // 空昵称不写入。
        history.clearAll();
        history.rememberJoined("host.example", 888, "   ", "p");
        QVERIFY(history.lastNickname().isEmpty());
    }

    void removeAndClear() {
        ConnectionHistory history;
        history.clearAll();
        history.rememberJoined("a.example", 888, "n1", "p1");
        history.rememberJoined("b.example", 888, "n2", "p2");
        history.removeEntry(-1);
        history.removeEntry(5);
        QCOMPARE(history.entries().size(), 2);
        history.removeEntry(0);
        QCOMPARE(history.entries().size(), 1);
        QCOMPARE(history.entries().first().toMap().value("address").toString(), QStringLiteral("a.example"));
        history.clearEntries();
        QVERIFY(history.entries().isEmpty());
        QCOMPARE(history.lastNickname(), QStringLiteral("n2"));
        history.rememberJoined("c.example", 888, "n3", "p3");
        history.clearAll();
        QVERIFY(history.entries().isEmpty());
        QVERIFY(history.lastNickname().isEmpty());
        ConnectionHistory reloaded;
        QVERIFY(reloaded.entries().isEmpty());
        QVERIFY(reloaded.lastNickname().isEmpty());
    }

    void nicknameSurvivesWithoutEntries() {
        ConnectionHistory writer;
        writer.clearAll();
        writer.rememberNickname("只记昵称");
        ConnectionHistory reader;
        QCOMPARE(reader.lastNickname(), QStringLiteral("只记昵称"));
        reader.clearAll();
        ConnectionHistory empty;
        QVERIFY(empty.lastNickname().isEmpty());
    }

    void signalEmittedOnChanges() {
        ConnectionHistory history;
        history.clearAll();
        QSignalSpy spy(&history, &ConnectionHistory::changed);
        history.rememberJoined("a.example", 888, "n", "p");
        QVERIFY(spy.count() >= 1);
        const int before = spy.count();
        history.rememberJoined("a.example", 888, "n", "p"); // 完全重复：不重复发信号
        QCOMPARE(spy.count(), before);
        history.removeEntry(0);
        QCOMPARE(spy.count(), before + 1);
    }

    // 只有收到服务器 0x12（房间信息）确认才算进房成功，才发出 roomJoined。
    void duelSessionEmitsRoomJoinedOnlyAfterAck() {
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost, 0));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            QTcpSocket* peer = server.nextPendingConnection();
            QByteArray room(20, '\0');
            room[5] = 0;
            peer->write(wire::packet(0x12, room));
            peer->flush();
        });
        DuelSession session;
        QSignalSpy spy(&session, &DuelSession::roomJoined);
        QVERIFY(session.joinRemembering("127.0.0.1", server.serverPort(), QStringLiteral("测试昵称"), QStringLiteral("time0,M#1231")));
        QTRY_VERIFY_WITH_TIMEOUT(session.joined(), 5000);
        QCOMPARE(spy.count(), 1);
        const QList<QVariant> args = spy.takeFirst();
        QCOMPARE(args.at(0).toString(), QStringLiteral("127.0.0.1"));
        QCOMPARE(args.at(1).toInt(), server.serverPort());
        QCOMPARE(args.at(2).toString(), QStringLiteral("测试昵称"));
        QCOMPARE(args.at(3).toString(), QStringLiteral("time0,M#1231"));
        QCOMPARE(args.at(4).toBool(), false);
        session.leave();

        // 普通 join（MyCard/夹具/测试路径）即使成功也不发信号。
        // 客户端主动断开后 server 端会再次 newConnection，这里换一个只接受不回包的服务器来验证失败路径。
        QTcpServer silent;
        QVERIFY(silent.listen(QHostAddress::LocalHost, 0));
        QVERIFY(session.joinRemembering("127.0.0.1", silent.serverPort(), QStringLiteral("测试昵称"), QStringLiteral("param")));
        QVERIFY(session.active());
        QVERIFY(!session.joined());
        QCOMPARE(spy.count(), 0);
        // 连接被拒/关闭后不发信号，也不应留下待记录状态。
        silent.close();
        session.leave();
        QCOMPARE(spy.count(), 0);

        // 普通 join 成功后不发 roomJoined。
        QVERIFY(session.join("127.0.0.1", server.serverPort(), QStringLiteral("测试昵称"), QStringLiteral("param")));
        QTRY_VERIFY_WITH_TIMEOUT(session.joined(), 5000);
        QCOMPARE(spy.count(), 0);
        session.leave();
    }

    void integrationControllerRecordsOnAck() {
        ClientController controller;
        ConnectionHistory* history = controller.connectionHistory();
        QVERIFY(history != nullptr);
        history->clearAll();
        QVERIFY(history->entries().isEmpty());
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost, 0));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            QTcpSocket* peer = server.nextPendingConnection();
            QByteArray room(20, '\0');
            peer->write(wire::packet(0x12, room));
            peer->flush();
        });
        QVERIFY(controller.duelSession().joinRemembering("127.0.0.1", server.serverPort(), QStringLiteral("联调昵称"), QStringLiteral("NS,AI")));
        QTRY_VERIFY_WITH_TIMEOUT(controller.duelSession().joined(), 5000);
        QTRY_COMPARE(history->entries().size(), 1);
        QCOMPARE(history->entries().first().toMap().value("password").toString(), QStringLiteral("NS,AI"));
        QCOMPARE(history->lastNickname(), QStringLiteral("联调昵称"));
        controller.duelSession().leave();
    }

    void writesIntoIsolatedSettingsFile() {
        ConnectionHistory writer;
        writer.clearAll();
        writer.rememberJoined("file.example", 1234, "文件昵称", "fileparam");
        QSettings raw;
        QCOMPARE(raw.value("connection/nickname").toString(), QStringLiteral("文件昵称"));
        QVERIFY(raw.value("connection/history").toByteArray().contains("file.example"));
        const QFileInfo info(raw.fileName());
        QVERIFY2(info.exists(), qPrintable(raw.fileName()));
        // 文件必须位于本测试的临时目录内，不触碰真实用户配置。
        QVERIFY(info.absoluteFilePath().startsWith(QDir(dir_.path()).absolutePath()));
    }

private:
    QTemporaryDir dir_;
};

QTEST_GUILESS_MAIN(ConnectionHistoryTest)
#include "connection_history_test.moc"
