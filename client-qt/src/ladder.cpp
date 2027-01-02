#include "ladder.h"
#include "room_stream.h"
#include "deck_document.h"
#include "player_files.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <algorithm>

namespace sidera {
namespace {
constexpr int refreshInterval=15*60*1000;
constexpr int rankingSize=100;

QString playerName(const QJsonValue& value) {
    const auto name=value.toString();
    return name.size()>80 || name.contains(QChar(0)) ? QString() : name.trimmed();
}
QVariantList rankingArt(const QJsonObject& deck,const QString& title,const DeckList& cards) {
    // 官网按投入数量排列分类，最后一个未隐藏的分类是主系列。缺图不能借用副系列。
    const auto categories=deck["categories"].toArray();
    QString label=categories.isEmpty()?title:QString();
    quint32 code=0;
    for(auto i=categories.size();i>0;--i) {
        const auto category=categories.at(i-1).toObject();
        if(category["hide_home_art"].toBool())continue;
        label=category["label"].toString().trimmed();
        if(label.isEmpty() || !title.contains(label))return {};
        const auto image=category["image"].toString();
        const auto prefix=QStringLiteral("/mc/api/art/");
        if(image.startsWith(prefix)) {
            const auto id=image.sliced(prefix.size());
            code=id.toUInt();
            if(QString::number(code)!=id)code=0;
        }
        break;
    }
    // 官网可能仍指向先行卡号。已知的同系列正式卡号优先选这副牌中实际使用的。
    QVariantList candidates;
    if(code)candidates.append(code);
    if(label==QStringLiteral("鹰身") || label==QStringLiteral("鹰身女郎"))
        candidates<<17101624u<<76812113u;
    if(label==QStringLiteral("亚马逊"))candidates<<84539520u;
    QVariantList art;
    for(const auto& candidate:candidates) {
        const auto id=candidate.toUInt();
        if(!art.contains(candidate) && (cards.zones[0].contains(id) || cards.zones[1].contains(id)))
            art.append(candidate);
    }
    return art;
}

QVariantMap rankingRow(const QString& name,const QVariantMap& rating,const QJsonObject& deck={}) {
    DeckList cards;
    QString link;
    for(const auto& url:deck["links"].toArray()) {
        const auto parsed=DeckDocument::sharedList(url.toString());
        if(!parsed || !parsed->validate().isEmpty())continue;
        cards=*parsed;
        link=url.toString();
        break;
    }
    const auto title=deck["name"].toString().trimmed().left(160);
    const auto label=title.isEmpty()?(link.isEmpty()?QStringLiteral("暂无卡组"):QStringLiteral("未识别")):title;
    auto filename=playerFileBaseName((label+" - "+name).left(150),".ydk");
    const auto rank=rating.value("rank").toInt();
    if(filename.isEmpty())filename=QStringLiteral("天梯卡组 %1").arg(rank);
    auto row=cards.data();
    row.insert({{"rank",rank},{"player",name},{"score",rating.value("score")},{"deck",label},
                {"art",rankingArt(deck,title,cards)},{"link",link},{"filename",filename}});
    return row;
}

QString roomId(const QJsonValue& value) {
    const auto id=value.toString();
    return id.size()>11 || id.contains(QChar(0)) ? QString() : id;
}
QVariantMap arenaRating(const QJsonObject& record,int rank) {
    const auto pt=record["pt"];
    const bool unscored=rank==0 && (pt.isNull() || pt.isUndefined() || pt.toDouble(-1)==0);
    const auto points=unscored?1000.:pt.toDouble(-1);
    if(points<0 || points>100000)return {};
    QVariantMap fields{{"score",qRound(points)}};
    if(rank>0)fields.insert("rank",rank);
    const int wins=record["athletic_win"].toInt(-1);
    const int losses=record["athletic_lose"].toInt(-1);
    const int draws=record["athletic_draw"].toInt(-1);
    const auto total=qint64(wins)+losses+draws;
    if(wins>=0 && losses>=0 && draws>=0 && total>0)fields.insert("wr",100.0*wins/total);
    return fields;
}
bool watchable(const QJsonObject& room) {
    const auto users=room["users"].toArray();
    const auto options=room["options"].toObject();
    if(room["arena"]!="athletic" || room["private"].toBool() || options["no_watch"].toBool(true)
        || users.size()!=2 || roomId(room["id"]).isEmpty())return false;
    for(int i=0;i<2;++i) {
        const auto user=users[i].toObject();
        if(playerName(user["username"]).isEmpty() || user["position"].toInt(-1)!=i)return false;
    }
    return true;
}
}

Ladder::Ladder(QObject* parent):QObject(parent) {
    for(auto timer:{&reconnect_,&arenaTimer_,&rankingTimer_,&publishTimer_,&watchdog_,&ratingTimer_,&roomRefresh_,&openingTimeout_})timer->setSingleShot(true);
    connect(&ratingTimer_,&QTimer::timeout,this,&Ladder::fetchRating);
    connect(&arenaTimer_,&QTimer::timeout,this,&Ladder::refreshArena);
    connect(&rankingTimer_,&QTimer::timeout,this,&Ladder::refreshRanking);
    connect(&reconnect_,&QTimer::timeout,this,&Ladder::connectRooms);
    connect(&publishTimer_,&QTimer::timeout,this,&Ladder::publish);
    connect(&roomRefresh_,&QTimer::timeout,this,&Ladder::connectRooms);
    connect(&openingTimeout_,&QTimer::timeout,this,[this]{dropRooms(opening_);});
    connect(&watchdog_,&QTimer::timeout,this,[this]{dropRooms(stream_);});
}
Ladder::~Ladder() {
    if(opening_)opening_->stop();
    if(stream_)stream_->stop();
}
void Ladder::setActive(bool active) {
    if(!allowed_) {
        if(active && players_.isEmpty()){
            rankStatus_=roomStatus_=QStringLiteral("离线模式");
            emit playersChanged();emit gamesChanged();
        }
        return;
    }
    if(active==active_)return;
    active_=active;
    if(active) {
        refreshArena();
        refreshRanking();
        connectRooms();
    } else {
        arenaTimer_.stop();
        rankingTimer_.stop();
        reconnect_.stop();
        watchdog_.stop();
        roomRefresh_.stop();
        openingTimeout_.stop();
        if(opening_) {
            opening_->stop();
            opening_=nullptr;
        }
        ratingTimer_.stop();
        pendingRatings_.clear();
        for(auto* reply:network_.findChildren<QNetworkReply*>()) {
            reply->disconnect(this);
            reply->abort();
            reply->deleteLater();
        }
        rankingLoading_=false;
        if(stream_) {
            stream_->stop();
            stream_=nullptr;
        }
        initialized_=false;
        rooms_.clear();
        roomStatus_=QStringLiteral("正在获取对局…");
        publish();
    }
}
void Ladder::setRankingVisible(bool visible) {
    if(rankingVisible_==visible)return;
    rankingVisible_=visible;
    if(visible)refreshRanking();
    else rankingTimer_.stop();
}
void Ladder::retry() {
    if(!active_)return;
    if(rankingFailed_)refreshRanking();
    if(!stream_)connectRooms();
}
void Ladder::refreshArena() {
    if(!active_)return;
    if(arenaAge_.isValid() && arenaAge_.elapsed()<refreshInterval) {
        arenaTimer_.start(refreshInterval-int(arenaAge_.elapsed()));
        return;
    }
    QNetworkRequest ranks(QUrl("https://sapi.moecube.com:444/ygopro/arena/users?o=pt"));
    ranks.setTransferTimeout(12000);
    ranks.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::SameOriginRedirectPolicy);
    auto* points=network_.get(ranks);
    connect(points,&QNetworkReply::readyRead,points,[points]{if(points->bytesAvailable()>512*1024)points->abort();});
    connect(points,&QNetworkReply::finished,this,[this,points]{
        points->deleteLater();
        const bool ok=points->error()==QNetworkReply::NoError
            && setArenaRanking(QJsonDocument::fromJson(points->readAll()).array());
        if(ok)arenaAge_.start();
        if(active_)arenaTimer_.start(ok?refreshInterval:60000);
    });
}
void Ladder::refreshRanking() {
    if(!active_ || !rankingVisible_ || rankingLoading_)return;
    if(rankingAge_.isValid() && rankingAge_.elapsed()<refreshInterval) {
        rankingTimer_.start(refreshInterval-int(rankingAge_.elapsed()));
        return;
    }
    // 与官网十页榜单同一快照。只在查看排行时请求一次，避免分页恰好跨过更新时刻。
    rankingLoading_=true;
    QNetworkRequest request(QUrl("https://ygo.xyk.one/mc/api/deck-stats"));
    request.setTransferTimeout(12000);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::SameOriginRedirectPolicy);
    auto* reply=network_.get(request);
    connect(reply,&QNetworkReply::readyRead,reply,[reply]{if(reply->bytesAvailable()>2*1024*1024)reply->abort();});
    connect(reply,&QNetworkReply::finished,this,[this,reply]{
        reply->deleteLater();
        const bool ok=setRanking(reply->error()==QNetworkReply::NoError
            ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject{});
        rankingLoading_=false;
        if(ok)rankingAge_.start();
        if(active_ && rankingVisible_)rankingTimer_.start(ok?refreshInterval:60000);
    });
}
bool Ladder::setArenaRanking(const QJsonArray& list) {
    if(list.isEmpty())return false;
    QHash<QString,QVariantMap> current;
    for(const auto& item:list) {
        const auto record=item.toObject();
        const auto name=record["username"].toString();
        const auto fields=arenaRating(record,int(current.size())+1);
        if(playerName(record["username"]).isEmpty() || fields.isEmpty() || current.contains(name))return false;
        current.insert(name,fields);
        if(current.size()>=rankingSize)break;
    }
    top100_=std::move(current);
    indexRoomNames();
    if(rankingFailed_ && scores_.isEmpty())showArenaFallback();
    publish();
    return true;
}

void Ladder::indexRoomNames() {
    // 榜单用原名，房间去掉首尾空格。两个原名对应同一个房间名时，空值表示无法确认是谁。
    roomNames_.clear();
    for(const auto* source:{&scores_,&top100_}) {
        for(auto it=source->cbegin();it!=source->cend();++it) {
            const auto key=it.key().trimmed();
            auto name=roomNames_.find(key);
            if(name==roomNames_.end())roomNames_.insert(key,it.key());
            else if(name.value()!=it.key())name.value().clear();
        }
    }
}

void Ladder::setArenaRating(const QString& name,const QJsonObject& data) {
    const auto fields=arenaRating(data,data["arena_rank"].toInt(-1));
    ratings_.insert(name,new Rating{fields,QDeadlineTimer(fields.isEmpty()?60000:300000)});
    // 只按玩家名合并，回包时原来所在的房间可能已换人。
    if(!publishTimer_.isActive())publishTimer_.start(100);
}

void Ladder::setVisibleRooms(const QStringList& ids) {
    if(visibleRooms_==ids)return;
    visibleRooms_=ids;
    queueRatings();
}

QStringList Ladder::missingRatings() const {
    // 优先补查筛选、滚动后看到的对局，同时保留首页五场。房间换人后按当前座位取名。
    auto ids=visibleRooms_;
    for(int i=0;i<games_.size() && i<5;++i)ids.append(games_.at(i).toMap().value("id").toString());
    QStringList names;
    for(const auto& id:ids) {
        const auto users=rooms_.value(id)["users"].toArray();
        for(const auto& user:users) {
            const auto roomName=playerName(user.toObject()["username"]);
            const auto name=roomNames_.value(roomName,roomName);
            if(name.isEmpty() || top100_.contains(name) || names.contains(name))continue;
            const auto* cached=ratings_.object(name);
            if(!cached || cached->expires.hasExpired())names.append(name);
        }
    }
    return names;
}

void Ladder::queueRatings() {
    if(!active_)return;
    const auto names=missingRatings();
    for(const auto& name:pendingRatings_.keys()) {
        if(!names.contains(name))pendingRatings_.take(name)->abort();
    }
    if(games_.isEmpty())ratingTimer_.stop();
    else if(!ratingTimer_.isActive() || (!names.isEmpty() && ratingTimer_.remainingTime()>200))
        ratingTimer_.start(names.isEmpty()?60000:200);
}

void Ladder::fetchRating() {
    if(!active_ || pendingRatings_.size()>=2)return;
    const auto names=missingRatings();
    for(const auto& name:names) {
        if(pendingRatings_.contains(name))continue;
        const auto url=QUrl::fromEncoded("https://sapi.moecube.com:444/ygopro/arena/user?username="+QUrl::toPercentEncoding(name));
        QNetworkRequest request(url);
        request.setTransferTimeout(8000);
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::SameOriginRedirectPolicy);
        auto* reply=network_.get(request);
        pendingRatings_.insert(name,reply);
        connect(reply,&QNetworkReply::readyRead,reply,[reply]{if(reply->bytesAvailable()>64*1024)reply->abort();});
        connect(reply,&QNetworkReply::finished,this,[this,name,reply]{
            reply->deleteLater();
            if(pendingRatings_.value(name)!=reply)return;
            pendingRatings_.remove(name);
            setArenaRating(name,reply->error()==QNetworkReply::NoError
                ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject{});
        });
        ratingTimer_.start(200);
        return;
    }
    if(names.isEmpty())ratingTimer_.start(60000);
}

void Ladder::showArenaFallback() {
    // 仅在官网首次加载失败且没有可展示的快照时用竞技榜。绝不按名次套用别人的牌表。
    if(scores_.isEmpty() && !top100_.isEmpty()) {
        players_.resize(top100_.size());
        for(auto it=top100_.cbegin();it!=top100_.cend();++it)
            players_[it.value().value("rank").toInt()-1]=rankingRow(it.key(),it.value());
    }
    rankStatus_=players_.isEmpty()?QStringLiteral("加载失败，点击重试"):QStringLiteral("更新失败，点击重试");
    emit playersChanged();
}

bool Ladder::setRanking(const QJsonObject& snapshot) {
    const auto updated=snapshot["updated_at"].toDouble();
    const auto records=snapshot["players"].toArray();
    const auto order=snapshot["ranking_order"].toArray();
    const auto fail=[this] {
        rankingFailed_=true;
        showArenaFallback();
        return false;
    };
    if(updated<=0 || updated<rankingTimestamp_ || snapshot["total"].toInt()!=rankingSize
        || order.size()!=rankingSize || records.size()>rankingSize)return fail();

    // players 按个人资料的名次排序。官网十页的顺序由 ranking_order 给出，名字可能带尾空格。
    QHash<QString,QJsonObject> byName;
    for(const auto& item:records) {
        const auto entry=item.toObject();
        const auto name=entry["player"].toString();
        if(playerName(entry["player"]).isEmpty() || byName.contains(name))return fail();
        byName.insert(name,entry);
    }
    QVariantList rows;
    QHash<QString,QVariantMap> scores;
    for(const auto& player:order) {
        const auto name=player.toString();
        if(playerName(player).isEmpty() || scores.contains(name))return fail();
        auto& rating=scores[name];
        const auto entry=byName.value(name);
        const auto rank=entry["rank"].toInt();
        const auto score=entry["score"].toDouble(-1);
        if(rank<1 || rank>1000 || score<0 || score>100000)continue;
        rating={{"rank",rank},{"score",qRound(score)}};
        rows.append(rankingRow(name,rating,entry["deck"].toObject()));
    }
    // 首次加载可先看有效的玩家。刷新不拿缺行的快照替换已有榜单。
    if(rows.size()!=rankingSize && (rows.isEmpty() || !scores_.isEmpty()))return fail();
    scores_=std::move(scores);
    indexRoomNames();
    players_=std::move(rows);
    rankingTimestamp_=updated;
    rankingFailed_=players_.size()!=rankingSize;
    rankStatus_=rankingFailed_?QStringLiteral("部分排行加载失败，点击重试"):QString();
    emit playersChanged();
    publish();
    return !rankingFailed_;
}

void Ladder::refreshRooms() {
    if(active_ && (!stream_ || roomAge_.hasExpired(15000)))connectRooms();
}

void Ladder::connectRooms() {
    if(!active_ || opening_)return;
    reconnect_.stop();
    roomRefresh_.stop();
    auto* source=opening_=new RoomStream;
    connect(source,&RoomStream::eventReceived,this,[this,source](const QJsonObject& message){
        if(!active_ || (source!=stream_ && source!=opening_))return;
        const bool snapshot=message["event"]=="init" && message["data"].isArray();
        // 原连接继续收增量，拿到完整列表后再切换。忽略旧连接迟到的删除和断开消息。
        if(source==opening_) {
            if(!snapshot){dropRooms(source);return;}
            opening_=nullptr;
            openingTimeout_.stop();
            if(stream_)stream_->stop();
            stream_=source;
        }
        if(snapshot) {
            roomAge_.start();
            roomRefresh_.start(60000);
        }
        watchdog_.start(120000);
        retryDelay_=3000;
        if(!updateRooms(message))dropRooms(source);
    });
    connect(source,&QThread::finished,this,[this,source]{dropRooms(source);});
    connect(source,&QThread::finished,source,&QObject::deleteLater);
    openingTimeout_.start(20000);
    source->start();
    if(!stream_) {
        roomStatus_=QStringLiteral("正在获取对局…");
        emit gamesChanged();
    }
}

void Ladder::dropRooms(RoomStream* source) {
    if(!source)return;
    if(source==opening_) {
        opening_=nullptr;
        openingTimeout_.stop();
        if(stream_)roomRefresh_.start(60000);
    } else if(source==stream_) {
        stream_=nullptr;
        watchdog_.stop();
        roomRefresh_.stop();
    } else return;
    if(source->isRunning())source->stop();
    if(stream_ || opening_ || !active_)return;
    initialized_=false;
    rooms_.clear();
    roomStatus_=QStringLiteral("连接中断，点击重试");
    reconnect_.start(retryDelay_);
    retryDelay_=qMin(60000,retryDelay_*2);
    publish();
}

bool Ladder::updateRooms(const QJsonObject& message) {
    const auto event=message["event"].toString();
    const auto data=message["data"];
    if(event=="init" && data.isArray()) {
        rooms_.clear();
        for(const auto& entry:data.toArray()) {
            const auto room=entry.toObject();
            if(watchable(room))rooms_.insert(roomId(room["id"]),room);
        }
        initialized_=true;
        publish();
        return rooms_.size()<=3000;
    }
    if(!initialized_)return false;
    if(event=="delete")rooms_.remove(roomId(data));
    else if(event=="create" || event=="update") {
        const auto changes=data.toObject();
        const auto id=roomId(changes["id"]);
        auto room=event=="update"?rooms_.value(id):QJsonObject{};
        for(auto it=changes.begin();it!=changes.end();++it)room.insert(it.key(),it.value());
        if(watchable(room))rooms_[id]=room;
        else rooms_.remove(id);
    } else return true;
    if(!publishTimer_.isActive())publishTimer_.start(250);
    return rooms_.size()<=3000;
}

bool Ladder::matches(const QString& id,const QString& first,const QString& second) const {
    const auto users=rooms_.value(id)["users"].toArray();
    return users.size()==2 && playerName(users.at(0).toObject()["username"])==first
        && playerName(users.at(1).toObject()["username"])==second;
}

void Ladder::publish() {
    publishTimer_.stop();
    QVariantList games;
    for(auto it=rooms_.cbegin();it!=rooms_.cend();++it) {
        QVariantList sides;
        int priority=0;
        for(const auto& entry:it.value()["users"].toArray()) {
            const auto name=playerName(entry.toObject()["username"]);
            const auto owner=roomNames_.value(name,name);
            auto side=top100_.isEmpty()?scores_.value(owner):top100_.value(owner);
            if(!side.isEmpty())priority+=2000-side.value("rank").toInt();
            // 单人资料只能补全显示，不参与排序，避免观战入口在鼠标下跳动。
            if(!owner.isEmpty() && !top100_.contains(owner)) {
                const auto* cached=ratings_.object(owner);
                if(cached && !cached->expires.hasExpired() && !cached->fields.isEmpty())side=cached->fields;
            }
            side.insert("name",name);
            sides.append(side);
        }
        games.append(QVariantMap{{"id",it.key()},{"sides",sides},{"priority",priority}});
    }
    std::stable_sort(games.begin(),games.end(),[](const QVariant& a,const QVariant& b){
        return a.toMap().value("priority").toInt()>b.toMap().value("priority").toInt();
    });
    games_=std::move(games);
    if(initialized_)roomStatus_=games_.isEmpty()?QStringLiteral("暂无可观战的对局"):QString();
    queueRatings();
    emit gamesChanged();
}
}
