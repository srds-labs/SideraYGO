#pragma once
#include "deck_document.h"
#include <QAbstractListModel>
#include <QFutureWatcher>
#include <QJsonObject>
#include <QQueue>
#include <QMap>
#include <QUuid>
#include <QSet>
#include <QVariantMap>
#include <QUrl>
#include <functional>

class QNetworkAccessManager;
class QNetworkReply;
namespace sidera {
class CardCatalog;
QVariantList listReplayFiles(const QString& path);

void rememberReplayWinner(const QString& directory,const QString& file,int winner);

class ReplayIndex : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY progressChanged)
    Q_PROPERTY(int scanned READ scanned NOTIFY progressChanged)
    Q_PROPERTY(int matched READ matched NOTIFY progressChanged)
public:
    explicit ReplayIndex(QObject* parent):QAbstractListModel(parent) {}
    ~ReplayIndex() override;
    void scan(const QString& directory,const CardCatalog& catalog);
    void setTitleSource(const QUrl& url) { websiteTitles_=true; titleUrl_=url; }
    Q_INVOKABLE QString renameReplay(const QUrl& file,const QString& name);
    Q_INVOKABLE QString deleteReplay(const QUrl& file);
    void setRecycler(std::function<bool(const QString&)> recycler) {recycler_=std::move(recycler);}
    Q_INVOKABLE void clear();
    Q_INVOKABLE void filter(const QString& text,const QString& origin={});
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE void selectGame(int row,int number);
    int matched() const {return int(matchedIds_.size());}
    DeckList deck(int row,int seat) const;
    bool busy() const {return watcher_!=nullptr;}
    int scanned() const {return int(entries_.size());}
    int rowCount(const QModelIndex& parent={}) const override {return parent.isValid()?0:int(visible_.size());}
    QVariant data(const QModelIndex& index,int role) const override;
    QHash<int,QByteArray> roleNames() const override {return {{Qt::UserRole,"record"}};}
signals:
    void progressChanged();
private:
    using MatchKey=QPair<QUuid,bool>; // 同场的参赛录像和观战录像分别成组。
    struct Entry {
        QVariantMap record;
        QString keywords;
        MatchKey match;
        int number=0;
        int playerCount=0;
        DeckList decks[4];
        QString keys[4];
        QVector<quint32> mains[4];
    };
    void requestTitles();
    void applyTitles(const QSet<QString>& keys);
    void saveTitles();
    bool websiteTitles_=false,titlesDirty_=false;
    QUrl titleUrl_;
    QNetworkAccessManager* network_=nullptr;
    QNetworkReply* reply_=nullptr;
    QJsonObject titles_;
    QString titleRevision_,cachePath_;
    QQueue<QPair<QString,QVector<quint32>>> pendingTitles_;
    using Batch=QList<Entry>;
    void append(const Batch& batch);
    bool matches(const Entry& entry) const;
    std::function<bool(const QString&)> recycler_;
    enum class Action { Rename, Delete };
    QString changeFile(const QUrl& file,Action action,QString name);
    QString directory_;
    Batch entries_;
    struct Row {
        QMap<int,int> games; // 原始局次 → entries_ 下标，不按筛选结果重新编号
        int selected=0;
        int current() const {return games.value(selected,-1);}
    };
    QList<Row> visible_;
    QHash<MatchKey,int> matchRows_,choices_;
    QList<int> matchedIds_; // 保留原扫描顺序，同场各小局分别参加检索。
    void rebuildRows();
    void addRows(int firstMatch,bool notify);
    QStringList terms_;
    QString origin_;
    QFutureWatcher<Batch>* watcher_=nullptr;
};
}
