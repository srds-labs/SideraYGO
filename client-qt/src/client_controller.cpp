#include "client_controller.h"
#include "player_files.h"
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QTextStream>
#include <QDirIterator>
#include <QRegularExpression>
#include <QSettings>
#include <QDateTime>
#include <QTimeZone>
#include <algorithm>

namespace sidera {
QString ClientController::fieldTexture(quint32 code) const {
    if(!code)return {};
    for(const auto& folder:{"expansions/pics/field/","pics/field/"})for(const auto& suffix:{".png",".jpg"}) {
        const auto path=QDir(root_).filePath(QString(folder)+QString::number(code)+suffix);
        if(QFileInfo(path).isFile())return QUrl::fromLocalFile(path).toString();
    }
    return {};
}

ClientController::ClientController(QObject* parent):QObject(parent),session_(this) {
    const auto keepReplay=[this](const QUrl& file){
        if(userRoot_.isEmpty())return;
        QString error;
        if(keepPlayerFile(replayDirectory().toLocalFile(),file,"yrp",error).isEmpty())emit libraryWarning(error);
    };
    connect(&engine_,&EngineService::replayAvailable,this,keepReplay);
    connect(&session_,&DuelSession::replaySaved,this,keepReplay);
    connect(&session_,&DuelSession::deckSubmitted,this,[this](const QUrl& file){
        if(userRoot_.isEmpty())return;
        QString error;
        const auto folder=deckDirectory().toLocalFile();
        if(inPlayerDirectory(folder,file))return;
        const auto local=keepPlayerFile(folder,file,"ydk",error);
        if(local.isEmpty())emit libraryWarning(error);
        else emit roomDeckStored(local);
    });
    // 聊天、提示和引擎忙碌状态不需要重建整张场地；场面本身由 stateChanged 通知。
    connect(&session_,&DuelSession::changed,this,[this,lastActive=false,lastPractice=false]() mutable {
        const bool active=session_.active(),practice=session_.practiceMode();
        if(active!=lastActive || practice!=lastPractice){lastActive=active;lastPractice=practice;emit sceneChanged();}
    });
    connect(&deckEditor_,&DeckDocument::changed,this,[this]{
        if(homeEnabled_ && !deckEditor_.hasUnsavedDraft() && !deckEditor_.draftFile().isEmpty())
            QSettings().setValue("home/deck",deckEditor_.draftFile());
        if(homeMode() && !session_.practiceMode())emit sceneChanged();
    });
    deckEditor_.cardInfo=[this](quint32 code){return catalog_.card(code);};
    connect(&session_,&DuelSession::sideStarted,this,[this]{deckEditor_.beginSide(session_.deck());});
    connect(&session_,&DuelSession::changed,this,[this]{if(!session_.siding())deckEditor_.endSide();});
    session_.cardName=[this](quint32 id){return catalog_.card(id).value("name").toString();};
    session_.description=[this](quint32 id){return catalog_.description(id);};
    session_.cardType=[this](quint32 id){return catalog_.card(id).value("type").toUInt();};
    session_.hintDescription=[this](int type,quint32 value){return type==6?catalog_.raceName(value):catalog_.attributeName(value);};
    session_.victoryReason=[this](quint32 value){return catalog_.victoryReason(value);};
    session_.counterName=[this](quint32 value){return catalog_.counterName(value);};
    session_.declarable=[this](quint32 code,const QVariantList& opcodes){return catalog_.declarable(code,opcodes);};
    connect(&session_,&DuelSession::stateChanged,this,[this]{
        if(session_.active() && !liveMode_) {
            liveMode_=true;
            detail_.clear();
            emit detailChanged();
        }
        selection_.clear();
        const int instance=detail_.value("instance").toInt();
        if(instance) {
            const auto card=session_.state().card(instance);
            detail_=card.isEmpty() || card.value("viewLocked").toBool()?QVariantMap{}:enrich(card);
            emit detailChanged();
        }
        emit sceneChanged(); emit selectionChanged();
        emit hoveredChanged();
    });
}

void ClientController::setManagedUserRoot(const QString& root) {
    userRoot_=root;
    deckEditor_.setLibraryDirectory(root.isEmpty()?QString():deckDirectory().toLocalFile());
}

void ClientController::enableHome() {
    if(session_.active() || homeEnabled_)return;
    homeEnabled_=true;zones_.clear();detail_.clear();
    auto selected=QSettings().value("home/deck").toUrl();
    // 旧设置可能记录外部文件。只在本地库中匹配文件名，不读取原目录。
    if(!userRoot_.isEmpty()) {
        const auto folder=deckDirectory().toLocalFile();
        if(!inPlayerDirectory(folder,selected)) {
            const auto name=selected.fileName();
            selected=name.endsWith(".ydk",Qt::CaseInsensitive)?QUrl::fromLocalFile(QDir(folder).filePath(name)):QUrl();
            if(!inPlayerDirectory(folder,selected))selected={};
        }
    } else if(!QFileInfo::exists(selected.toLocalFile())) {
        QString deck,category;QFile config(QDir(root_).filePath("system.conf"));
        if(config.open(QIODevice::ReadOnly|QIODevice::Text)) {
            QTextStream stream(&config);while(!stream.atEnd()) {
                const auto line=stream.readLine();const int equals=line.indexOf('=');if(equals<0)continue;
                const auto key=line.left(equals).trimmed(),value=line.mid(equals+1).trimmed();
                if(key=="lastdeck")deck=value;else if(key=="lastcategory")category=value;
            }
        }
        selected=QUrl::fromLocalFile(QDir(deckDirectory().toLocalFile()).filePath((category.isEmpty()?QString():category+"/")+deck+".ydk"));
    }
    if(selected.isEmpty() || !QFileInfo::exists(selected.toLocalFile())) {
        const auto files=deckFiles();
        selected=files.isEmpty()?QUrl():files.first().toMap()["file"].toUrl();
    }
    if(!selected.isEmpty())deckEditor_.open(selected);
    emit detailChanged();emit sceneChanged();
}
bool ClientController::restartPractice(){return engine_.startPractice(deckEditor_.data());}

QVariantList ClientController::deckFiles() const {
    QVariantList result;const QDir folder(deckDirectory().toLocalFile());QHash<quint32,quint32> types;
    QDirIterator files(folder.path(),{"*.ydk"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
    while(files.hasNext()) {
        const auto path=files.next();const QFileInfo info(path);const auto name=folder.relativeFilePath(path).chopped(4);
        const auto modified=info.lastModified().toLocalTime().toString("yyyy-MM-dd HH:mm");
        DeckList deck;QString error;DeckList::read(QUrl::fromLocalFile(path),deck,error);
        const auto kind=deck.boxKind([&](quint32 code){if(!types.contains(code))types[code]=catalog_.card(code).value("type").toUInt();return types[code];});
        result.append(QVariantMap{{"name",name},{"boxKind",kind},{"displayName",name+"  ·  "+modified},{"file",QUrl::fromLocalFile(path)},
            {"modified",modified},{"modifiedAt",info.lastModified().toMSecsSinceEpoch()},{"created",info.birthTime().toLocalTime().toString("yyyy-MM-dd HH:mm")}});
    }
    std::sort(result.begin(),result.end(),[](const QVariant& a,const QVariant& b){
        const auto x=a.toMap(),y=b.toMap();const auto xt=x["modifiedAt"].toLongLong(),yt=y["modifiedAt"].toLongLong();
        return xt!=yt?xt>yt:x["name"].toString().localeAwareCompare(y["name"].toString())<0;
    });
    return result;
}
QVariantList ClientController::replayFiles() const {
    // 仅在打开录像列表时读目录和时间，播放时再交给引擎解析文件。
    const QDir folder(replayDirectory().toLocalFile());
    QDirIterator files(folder.path(),{"*.yrp"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
    QList<QFileInfo> entries;
    while(files.hasNext())entries.append(files.nextFileInfo());
    std::sort(entries.begin(),entries.end(),[](const QFileInfo& a,const QFileInfo& b){
        const auto left=a.lastModified(QTimeZone::UTC),right=b.lastModified(QTimeZone::UTC);
        return left!=right?left>right:a.filePath()<b.filePath();
    });
    QVariantList result;
    result.reserve(entries.size());
    for(const auto& info:entries) {
        result.append(QVariantMap{{"name",folder.relativeFilePath(info.filePath()).chopped(4)},
            {"file",QUrl::fromLocalFile(info.filePath())},{"modified",info.lastModified().toString("yyyy-MM-dd HH:mm")}});
    }
    return result;
}
QVariantList ClientController::previewDeck(const QUrl& file) const {
    // 悬停只读取临时文档，不更换当前构筑，也不触碰未保存的编辑。
    DeckDocument preview;preview.cardInfo=[this](quint32 code){return catalog_.card(code);};
    return preview.open(file)?preview.sections():QVariantList{};
}
QVariantList ClientController::banlists() const {
    QVariantList result;
    for(const auto& path:{"expansions/lflist.conf","lflist.conf"}) {
        QFile file(QDir(root_).filePath(path));if(!file.open(QIODevice::ReadOnly|QIODevice::Text))continue;
        QTextStream stream(&file);QString label;quint32 hash=0;QVariantMap limits;
        const auto flush=[&]{if(!label.isEmpty()) {
            const auto match=QRegularExpression("^(\\d{4})[.年/-](\\d{1,2})(?:[.月/-](\\d{1,2}))?").match(label);
            const QDate date(match.captured(1).toInt(),match.captured(2).toInt(),match.captured(3).isEmpty()?1:match.captured(3).toInt());
            result.append(QVariantMap{{"name",label},{"hash",hash},{"limits",limits},{"effectiveDate",date.toString(Qt::ISODate)},
                {"ocg",!label.contains("TCG",Qt::CaseInsensitive)}});
        }};
        while(!stream.atEnd()) {
            const auto line=stream.readLine().trimmed();
            if(line.startsWith('!')) {flush();label=line.mid(1).trimmed();hash=0x7dfcee6a;limits.clear();continue;}
            const auto parts=line.split(QRegularExpression("\\s+"),Qt::SkipEmptyParts);if(label.isEmpty() || parts.size()<2)continue;
            bool ok=false,valid=false;const auto code=parts[0].toUInt(&ok);const int count=parts[1].toInt(&valid);
            if(ok && valid && count>=0 && count<=2) {limits[QString::number(code)]=count;hash^=((code<<18)|(code>>14))^((code<<(27+count))|(code>>(5-count)));}
        }
        flush();
    }
    result.append(QVariantMap{{"name",QStringLiteral("无限制")},{"hash",0u}});return result;
}
QVariantList ClientController::declarationFlags(bool race) const {
    QVariantList result;result.append(QVariantMap{{"name",race?QStringLiteral("所有种族"):QStringLiteral("所有属性")},{"value",0u}});
    for(int i=0;i<(race?26:7);++i){const quint32 flag=1u<<i;const auto name=race?catalog_.raceName(flag):catalog_.attributeName(flag);if(!name.isEmpty())result.append(QVariantMap{{"name",name},{"value",flag}});}
    return result;
}
QVariantMap ClientController::enrich(QVariantMap raw) const {
    const auto code=raw.value("code").toUInt();
    QVariantMap result=present({raw.value("instance").toInt(),code,raw.value("known").toBool(),raw.value("faceDown").toBool()});
    for(auto i=raw.begin();i!=raw.end();++i) result.insert(i.key(),i.value());
    if(code && result.value("known").toBool()) {
        QStringList changes;
        if(raw.contains("currentRace")) {
            const auto race=catalog_.raceName(raw.value("currentRace").toULongLong());
            if(raw.value("currentRace").toULongLong()!=result.value("baseRace").toULongLong())
                changes.append(race);
            result.insert("race",race);
        }
        if(raw.contains("currentAttribute")) {
            const auto attribute=catalog_.attributeName(raw.value("currentAttribute").toULongLong());
            if(raw.value("currentAttribute").toULongLong()!=result.value("baseAttribute").toULongLong())
                changes.append(attribute);
            result.insert("attribute",attribute);
        }
        changes.removeAll(QString());
        result.insert("changesText",changes.join(QStringLiteral(" · ")));
        QStringList counters;
        const auto values=raw.value("counters").toMap();
        for(auto it=values.cbegin();it!=values.cend();++it)
            if(it.value().toInt()>0) counters.append(QStringLiteral("%1：%2").arg(catalog_.counterName(it.key().toUInt())).arg(it.value().toInt()));
        result.insert("counterText",counters.join("\n"));
    }
    if(code && (result.value("type").toUInt() & 1)) {
        const auto number=[](const QVariant& v){return v.toInt()<0?QStringLiteral("?"):QString::number(v.toInt());};
        result.insert("stats",(result.value("type").toUInt() & 0x4000000)
            ? QString("ATK %1 · LINK %2").arg(number(result.value("attack")),number(result.value("link")))
            : QString("ATK %1 / DEF %2").arg(number(result.value("attack")),number(result.value("defense"))));
    }
    return result;
}

bool ClientController::loadData(const QUrl& directory) {
    root_ = QDir(directory.isLocalFile() ? directory.toLocalFile() : directory.toString()).absolutePath();
    engine_.setDataRoot(root_);
    session_.quickAnimation=true;session_.drawSingleChain=false;drawFieldSpell_=true;preferExpansionScript_=false;
    QFile config(QDir(root_).filePath("system.conf"));
    if(config.open(QIODevice::ReadOnly|QIODevice::Text)) {
        QTextStream stream(&config);
        while(!stream.atEnd()) {
            const auto parts=stream.readLine().split('=');if(parts.size()!=2)continue;
            const auto key=parts[0].trimmed();bool ok=false;const int value=parts[1].trimmed().toInt(&ok);if(!ok)continue;
            // 新客户端固定使用快速节奏，不沿用旧客户端的慢速动画设置。
            if(key=="draw_single_chain")session_.drawSingleChain=value!=0;
            else if(key=="draw_field_spell")drawFieldSpell_=value!=0;
            else if(key=="prefer_expansion_script")preferExpansionScript_=value==1;
        }
    }
    const bool loaded = catalog_.load(root_, &error_);
    deckEditor_.setBanlists(banlists());
    selection_.clear();
    zones_.clear();
    detail_.clear();
    if(loaded) {
        createPreview();
        detail_ = catalog_.card(10045474);
    }
    setFeedback(loaded ? QString() : error_);
    emit catalogChanged();
    emit detailChanged();
    emit sceneChanged();
    emit selectionChanged();
    if(loaded && homeEnabled_){homeEnabled_=false;enableHome();}
    return loaded;
}

void ClientController::createPreview() {
    // 固定的本地交互场景；不伪装为真实决斗，不提供联网响应。
    zones_["opponentGrave"] = {{101, 14558127, true, false}, {102, 83764718, true, false}, {103, 53129443, true, false}};
    zones_["opponentBanished"] = {{104, 23434538, true, false}, {105, 0, false, true}};
    zones_["ownBanished"] = {{106, 14558127, true, false}};
    zones_["ownGrave"] = {{107, 10045474, true, false}, {108, 83764718, true, false}, {109, 23434538, true, false}};
    zones_["opponentHand"] = {{1, 0, false, true}, {2, 0, false, true}, {3, 0, false, true}, {4, 0, false, true}, {5, 0, false, true}};
    zones_["ownHand"] = {{11, 89631139, true, false}, {12, 89631139, true, false}, {13, 14558127, true, false},
                         {14, 10045474, true, false}, {15, 83764718, true, false}};
    zones_["opponentSpells"] = {{21, 0, true, false}, {22, 0, false, true}, {23, 0, true, false}, {24, 0, true, false}, {25, 0, true, false}};
    zones_["opponentMonsters"] = {{31, 0, true, false}, {32, 0, true, false}, {33, 46986414, true, false}, {34, 0, true, false}, {35, 0, true, false}};
    zones_["extraMonsters"] = {{36, 0, true, false}, {37, 0, true, false}};
    zones_["ownMonsters"] = {{41, 0, true, false}, {42, 89631139, true, false}, {43, 0, true, false}, {44, 0, true, false}, {45, 0, true, false}};
    zones_["ownSpells"] = {{51, 0, true, false}, {52, 0, true, false}, {53, 10045474, true, true}, {54, 0, true, false}, {55, 0, true, false}};
    // 预览抽走五张手牌后的主卡组厚度，额外各十五张；对方包含一张表侧灵摆卡。
    zones_["ownDeck"].clear();zones_["opponentDeck"].clear();
    zones_["ownExtra"].clear();zones_["opponentExtra"].clear();
    for(int i=0;i<35;++i)zones_["ownDeck"].push_back({200+i,0,false,true});
    for(int i=0;i<55;++i)zones_["opponentDeck"].push_back({300+i,0,false,true});
    const quint32 extraCards[]={23995346,44508094,84013237,38342335,5821478};
    for(int i=0;i<15;++i)zones_["ownExtra"].push_back({400+i,extraCards[i%5],true,true});
    for(int i=0;i<14;++i)zones_["opponentExtra"].push_back({500+i,0,false,true});
    zones_["opponentExtra"].push_back({514,16178681,true,false});
}

QVariantMap ClientController::present(const Instance& c) const {
    QVariantMap result;
    if(!c.known) {
        // 未公开身份在界面接口处就被移除，详情、卡图和辅助文本都不会收到卡号。
        result = {{"code", 0}, {"name", QStringLiteral("未公开卡片")}, {"kind", "hidden"},
                  {"text", QStringLiteral("这张卡的身份尚未公开。")}, {"image", ""}};
    } else if(c.code) {
        result = catalog_.card(c.code);
    } else {
        result = {{"code", 0}, {"name", ""}, {"kind", "empty"}, {"image", ""}};
    }
    result.insert("instance", c.id);
    result.insert("known", c.known);
    result.insert("faceDown", c.faceDown);
    result.insert("empty", c.known && !c.code);
    return result;
}

QVariantList ClientController::selectedInstances() const {
    QVariantList result;
    for(const auto& card : zones_.value("ownHand"))
        if(selection_.selected(card.id)) result.append(card.id);
    return result;
}

QVariantMap ClientController::scene() const {
    QVariantMap result;
    if(homeMode() && !session_.practiceMode()) {
        const auto deck=deckEditor_.data();QVariantList main,extra;
        for(const auto& code:deck["main"].toList()){Q_UNUSED(code);main.append(present({0,0,false,true}));}
        for(const auto& code:deck["extra"].toList())extra.append(present({0,code.toUInt(),true,true}));
        return {{"ownDeck",main},{"ownExtra",extra}};
    }
    if(liveMode_) {
        const auto raw=session_.state().scene();
        for(auto i=raw.begin();i!=raw.end();++i) {
            QVariantList cards;
            for(const auto& card:i.value().toList()) cards.append(enrich(card.toMap()));
            result.insert(i.key(),cards);
        }
        return result;
    }
    for(auto zone = zones_.cbegin(); zone != zones_.cend(); ++zone) {
        QVariantList cards;
        for(const auto& c : zone.value()) cards.append(present(c));
        result.insert(zone.key(), cards);
    }
    return result;
}

QVariantMap ClientController::effectContext(quint32 code, quint32 description) const {
    if(!code || root_.isEmpty()) return {};
    const auto info = catalog_.card(code);
    if(info.value("kind") == "unknown") return {};
    // 与核心的 is_alternative 一致，规则同名不共用脚本。
    const auto alias = info.value("alias").toUInt();
    if(code != 5405695 && alias && qAbs(qint64(code) - alias) < 20) code = alias;
    if(description && (description >> 4) != code) return {};
    const auto root = QDir(root_).canonicalPath();
    if(root.isEmpty()) return {};
    QStringList folders{"script", "expansions/script"};
    if(preferExpansionScript_) folders.swapItemsAt(0, 1);
    for(const auto& folder : folders) {
        const QFileInfo file(QDir(root), folder + "/c" + QString::number(code) + ".lua");
        if(!file.exists()) continue;
        const auto path = file.canonicalFilePath();
        QFile input(path);
        if(!file.isFile() || !path.startsWith(root + "/", Qt::CaseInsensitive)
           || file.size() > 256 * 1024 || !input.open(QIODevice::ReadOnly)) return {};
        return {{"code", code}, {"source", QString::fromUtf8(input.readAll())},
                {"hint", description ? catalog_.description(description) : QString()}};
    }
    return {};
}

void ClientController::inspectCode(quint32 code) {
    detail_ = catalog_.card(code);
    emit detailChanged();
}

void ClientController::activateCard(int instance) {
    if(liveMode_) {
        const auto card=session_.state().card(instance);
        if(!card.isEmpty() && !card.value("viewLocked").toBool()) {detail_=enrich(card);emit detailChanged();}
        return;
    }
    for(const auto& zone : zones_) {
        for(const auto& card : zone) {
            if(card.id != instance) continue;
            if(card.known && !card.code) return;
            detail_ = present(card);
            emit detailChanged();
            if(selecting()) {
                if(selection_.toggle(instance)) {
                    emit selectionChanged();
                    setFeedback(QString());
                } else if(instance >= 11 && instance <= 15) {
                    setFeedback(QStringLiteral("最多选择 2 张"));
                }
            }
            return;
        }
    }
}

void ClientController::hoverCard(int instance) {
    if(liveMode_) {
        const auto card=session_.state().card(instance);
        if(!card.isEmpty() && !card.value("viewLocked").toBool()) {detail_=enrich(card);emit detailChanged();}
        return;
    }
    for(const auto& zone:zones_) for(const auto& card:zone) if(card.id==instance) {
        if(card.known&&!card.code) return;
        detail_=present(card);emit detailChanged();return;
    }
}
void ClientController::setHoveredInstance(int instance) {
    if(instance==hoveredInstance_) return;
    hoveredInstance_=instance;emit hoveredChanged();
}

void ClientController::beginSelection() {
    if(liveMode_||zones_.isEmpty()) return;
    std::vector<int> candidates;
    for(const auto& card : zones_.value("ownHand")) candidates.push_back(card.id);
    selection_.begin(std::move(candidates), 2, 2);
    emit selectionChanged();
    setFeedback(QStringLiteral("选择 2 张手牌"));
}

bool ClientController::confirmSelection() {
    const auto result = selection_.confirm();
    if(!result) return false;
    QStringList names;
    for(int id : *result)
        for(const auto& c : zones_.value("ownHand"))
            if(c.id == id) names.append(catalog_.card(c.code).value("name").toString());
    setFeedback(QStringLiteral("已选：%1").arg(names.join(QStringLiteral("、"))));
    emit selectionChanged();
    return true;
}

void ClientController::cancelSelection() {
    selection_.clear();
    emit selectionChanged();
    setFeedback(QStringLiteral("已取消本次选择。"));
}

void ClientController::setFeedback(const QString& value) {
    feedback_ = value;
    emit feedbackChanged();
}

}
