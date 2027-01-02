#include "client_controller.h"
#include "window_display.h"
#include "player_files.h"
#include "resource_update.h"
#include <QCoreApplication>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFileInfo>
#include <QFile>
#include <QTextStream>
#include <QDirIterator>
#include <QRegularExpression>
#include <QSettings>
#include <QDateTime>
#include <QtConcurrentRun>
#include <QTimeZone>
#ifdef Q_OS_WIN
#include <QScopeGuard>
#include <qt_windows.h>
#endif
#include <algorithm>

namespace sidera {
QObject* ClientController::createWindowDisplay(QObject* window) {
    auto* host = qobject_cast<QWindow*>(window);
    return host ? new WindowDisplay(host) : nullptr;
}

// 只在启用资源时读取与两套已加载快照对应的版本。更新待切换时仍显示旧版本。
static QVariantMap loadedVersions(const QString& base, const QString& extra) {
    if (extra.isEmpty()) return {};
    QDir home(base);
    if (!home.cdUp() || home.dirName() != "versions" || !home.cdUp()) return {};
    QFile file(home.filePath("active.json"));
    if (!file.open(QIODevice::ReadOnly) || file.size() > 16384) return {};
    const auto state = QJsonDocument::fromJson(file.readAll()).object();
    if (state["snapshot"].toString() != QDir(base).dirName()
        || state["superPreSnapshot"].toString() != QDir(extra).dirName()) return {};
    return {{"base", state["version"].toString()}, {"superPre", state["superPreVersion"].toString()}};
}

ClientController::ClientController(QObject* parent):QObject(parent),session_(this) {
    connect(&display_,&CardDisplay::changed,this,[this] {
        applyDisplay();
        const auto code=detail_.value("code").toUInt();
        if(code && detail_.value("known",true).toBool()) {
            const auto info=catalog_.card(code);
            for(auto key : {"name","text","ruby","ruleText"}) {
                if(info.contains(key)) detail_.insert(key,info.value(key));
                else detail_.remove(key);
            }
        }
        emit detailChanged();
        emit catalogChanged();
        deckEditor_.notifyChanged();
        replayDeck_.notifyChanged();
        emit sceneChanged();
    });
    connect(&legacyImport_,&LegacyImport::completed,this,[this](const QUrl& firstDeck){
        if(!firstDeck.isEmpty() && homeMode() && !session_.active() && !deckEditor_.hasUnsavedDraft()
           && deckEditor_.file().isEmpty())deckEditor_.open(firstDeck);
    });
    const auto keepReplay=[this](const QUrl& file){
        if(userRoot_.isEmpty())return;
        QString error;
        if(keepPlayerFile(replayDirectory().toLocalFile(),file,file.fileName().endsWith(".syrp",Qt::CaseInsensitive)?"syrp":"yrp",error).isEmpty())emit libraryWarning(error);
    };
    connect(&engine_,&EngineService::replayAvailable,this,keepReplay);
    connect(&session_,&DuelSession::replaySaved,this,keepReplay);
    if(!QCoreApplication::organizationName().isEmpty()) {
        session_.setPauseOnEmptySummon(QSettings().value("duel/pauseOnEmptySummon",false).toBool());
        connect(&session_,&DuelSession::pauseOnEmptySummonChanged,this,[this]{
            QSettings().setValue("duel/pauseOnEmptySummon",session_.pauseOnEmptySummon());
        });
        session_.setHandMemory(QSettings().value("duel/handMemory",false).toBool());
        connect(&session_,&DuelSession::handMemoryChanged,this,[this]{
            QSettings().setValue("duel/handMemory",session_.handMemory());
        });
        autoRps_=QSettings().value("duel/autoRps",false).toBool();
        connect(this,&ClientController::autoRpsChanged,this,[this]{
            QSettings().setValue("duel/autoRps",autoRps_);
        });
        autoSaveReplays_=QSettings().value("replay/autoSave",false).toBool();
        connect(this,&ClientController::autoSaveReplaysChanged,this,[this]{
            QSettings().setValue("replay/autoSave",autoSaveReplays_);
        });
    }
    connect(&session_,&DuelSession::replayReceived,this,[this](quint64 id){
        if(!autoSaveReplays_)return;
        if(saveLocalReplay(id,{}).contains("error"))
            emit libraryWarning(QStringLiteral("本局录像未能自动保存，可在录像库中手动保存。"));
    });
    connect(&session_,&DuelSession::deckSubmitted,this,[this](const QUrl& file){
        // --join --deck 指定的卡组也显示在首页盒子中。手动准备直接使用盒内数据。
        if(session_.inLobby() && !deckEditor_.hasUnsavedDraft() && !deckEditor_.open(file))
            emit libraryWarning(deckEditor_.error());
    });
    // 聊天、提示和引擎忙碌状态不需要重建整张场地；场面本身由 stateChanged 通知。
    connect(&session_,&DuelSession::changed,this,[this,lastActive=false,lastPractice=false,lastLobby=false]() mutable {
        // 联机结束后，即便连接已断开，也要等玩家确认才把场景换成首页。
        const bool active=session_.active() || session_.resultPending(),practice=session_.practiceMode(),lobby=session_.inLobby();
        if(active!=lastActive || practice!=lastPractice || lobby!=lastLobby){
            lastActive=active;lastPractice=practice;lastLobby=lobby;emit sceneChanged();
        }
    });
    connect(&deckEditor_,&DeckDocument::changed,this,[this,lastFile=QUrl()]() mutable {
        const auto file=deckEditor_.draftFile();
        // 卡组有未保存的修改时也可以改名。只在文件切换时记录路径。
        if(homeEnabled_ && file!=lastFile && (!file.isEmpty() || !deckEditor_.hasUnsavedDraft())) {
            if(!file.isEmpty())QSettings().setValue("home/deck",file);
            else QSettings().remove("home/deck");
            lastFile=file;
        }
        if(homeMode() && !session_.practiceMode())emit sceneChanged();
    });
    deckEditor_.cardInfo=[this](quint32 code){return catalog_.card(code);};
    connect(&session_,&DuelSession::sideStarted,this,[this]{deckEditor_.beginSide(session_.deck(),session_.matchDeck());});
    connect(&session_,&DuelSession::changed,this,[this]{if(!session_.siding())deckEditor_.endSide();});
    session_.cardName=[this](quint32 id){return cardName(id);};
    // 脚本按实际遇到的卡懒加载。切换任一卡库时整批失效，异画共用一个解析结果。
    session_.restrictionLookup=[this](quint32 id) {
        const auto code=catalog_.scriptCode(id);
        if(!catalog_.contains(code))return QList<Restriction>{};
        auto it=restrictionIndex_.constFind(code);
        if(it!=restrictionIndex_.cend())return it.value();
        const auto script=effectContext(code,0).value("source").toString();
        const auto card=catalog_.card(code);
        auto rules=parseRestrictions(code,script,card.value("ruleText",card.value("text")).toString(),
            [this](quint16 set){return catalog_.seriesName(set);},
            [this](quint32 id){return catalog_.contains(id)?catalog_.cardName(id):QString{};});
        restrictionIndex_.insert(code,rules);
        return rules;
    };
    session_.description=[this](quint32 id){return catalog_.description(id);};
    session_.materialInfo=[this](quint32 code) {
        auto card=catalog_.card(code);
        card.insert("name",catalog_.originalName(code));
        if(card.contains("ruleText")) card.insert("text",card.value("ruleText"));
        card.insert("script",effectContext(code,0).value("source"));
        return card;
    };
    session_.originalAttribute=[this](quint32 id){return catalog_.originalAttribute(id);};
    session_.originalRace=[this](quint32 id){return catalog_.originalRace(id);};
    session_.cardType=[this](quint32 id){return catalog_.cardType(id);};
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
            showDetail(card.isEmpty() || card.value("viewLocked").toBool()?QVariantMap{}:enrich(card));
        } else if(detail_.contains("effectPlayer")) showDetail(detail_);
        emit sceneChanged(); emit selectionChanged();
        emit hoveredChanged();
    });
}

void ClientController::setAutoRps(bool enabled) {
    if(autoRps_==enabled)return;
    autoRps_=enabled;
    emit autoRpsChanged();
}
void ClientController::setAutoSaveReplays(bool enabled) {
    if(autoSaveReplays_==enabled)return;
    autoSaveReplays_=enabled;
    emit autoSaveReplaysChanged();
}

QVariantMap ClientController::saveLocalReplay(quint64 replayId,const QString& name) {
    const auto fail=[](const QString& error){return QVariantMap{{"error",error}};};
    if(!replayId && !engine_.canSavePractice())return fail(QStringLiteral("当前练习暂时无法保存。"));
    const auto suggested=session_.replayDefaultName(replayId);
    const QString base=!name.trimmed().isEmpty()?replayBaseName(name)
        :suggested.isEmpty()?QDateTime::currentDateTime().toString("yyyy-MM-dd HH-mm-ss"):suggested;
    if(base.isEmpty())return fail(QStringLiteral("请换一个文件名，不能包含路径或保留字符。"));
    const QString extension=!replayId && engine_.specialPracticeReplay()?".syrp":".yrp";
    if(base.size()+extension.size()>255)return fail(QStringLiteral("文件名过长，请缩短后再保存。"));
    const QDir folder(replayDirectory().toLocalFile());
    if(playerDirectory().toLocalFile().isEmpty())return fail(QStringLiteral("未找到录像目录。"));
    try {validateResourceLocation(folder.absolutePath());}
    catch(const std::exception&){return fail(QStringLiteral("录像目录不能使用链接，请检查目录。"));}
    if(!folder.mkpath("."))return fail(QStringLiteral("无法创建录像目录，请检查写入权限。"));
    QString title=base;
    for(int n=2;;++n) {
        const QFileInfo target(folder.filePath(title+extension));
        if(!target.exists() && !target.isSymLink() && !target.isJunction()) {
            const auto url=QUrl::fromLocalFile(target.filePath());
            if(replayId) {
                if(!session_.saveReplayById(replayId,url))return fail(session_.error());
            } else if(!engine_.savePracticeReplay(url))return fail(engine_.error());
            return {{"name",title}};
        }
        title=base+QString(" (%1)").arg(n);
        if(title.size()+extension.size()>255)return fail(QStringLiteral("文件名过长，请缩短后再保存。"));
    }
}

void ClientController::setManagedUserRoot(const QString& root,const MyCardLibrary& library) {
    pendingLibrary_={};
    deckLibrary_={};
    userRoot_=root;
    legacyImport_.configure(root,library);
    engine_.setPlayerRoot(root);
    const QDir packs(root+"/sound-packs");
    hasVoice_=!root.isEmpty() && QFileInfo(packs.filePath("voice")).isDir();
    hasStar_=hasVoice_ && QFileInfo(packs.filePath("star")).isDir();
    soundMode_="original";
    if(hasVoice_) {
        QSettings settings(packs.filePath("selection.ini"),QSettings::IniFormat);
        const auto mode=settings.value("mode","voice").toString();
        if(mode!="original")soundMode_=mode=="star" && hasStar_ ? "star" : "voice";
    }
    emit soundModeChanged();
    deckEditor_.setLibraryDirectory(deckDirectory().toLocalFile(),!root.isEmpty());
}

void ClientController::setSoundMode(const QString& mode) {
    if(mode==soundMode_ || !hasVoice_)return;
    if(mode!="original" && mode!="voice" && !(mode=="star" && hasStar_))return;
    QSettings settings(userRoot_+"/sound-packs/selection.ini",QSettings::IniFormat);
    settings.setValue("mode",mode);
    settings.sync();
    if(settings.status()!=QSettings::NoError) {
        emit libraryWarning(QStringLiteral("无法保存音效方案。"));
        return;
    }
    soundMode_=mode;
    emit soundModeChanged();
}

QStringList ClientController::soundPaths(const QString& name) const {
    static const QRegularExpression safe(QStringLiteral("\\A[a-z]+\\z"));
    if(!safe.match(name).hasMatch())return {};
    // 八个扩展位没有独立的原版文件。原版保持之前的事件与回退关系。
    static const QSet<QString> summons={"fusion","synchro","xyz","link","ritual","pendulum"};
    const QString base=summons.contains(name) ? QStringLiteral("specialsummon")
                      : name=="pay" ? QStringLiteral("damage") : name;
    QStringList paths;
    if(soundMode_!="original") {
        const auto packs=userRoot_+"/sound-packs/";
        if(soundMode_=="star")paths<<packs+"star/"+name+".wav";
        paths<<packs+"voice/"+name+".wav";
        if(base!=name)paths<<packs+"voice/"+base+".wav";
    } else if(name=="chain" || name=="target" || name=="menu") {
        return {};
    }
    if(!root_.isEmpty() && name!="resolve")paths<<QDir(root_).filePath("sound/"+base+".wav");
    return paths;
}

// 与列表排序一致。首次启动只找出要打开的那一副，不在首帧前读完所有牌表。
static bool deckPrecedes(qint64 time,const QString& name,qint64 otherTime,const QString& otherName) {
    return time!=otherTime ? time>otherTime : name.localeAwareCompare(otherName)<0;
}

static QUrl newestDeck(const QDir& folder) {
    QDirIterator files(folder.path(),{"*.ydk"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
    QString path,bestName;
    qint64 bestTime=0;
    while(files.hasNext()) {
        const auto info=files.nextFileInfo();
        const auto time=info.lastModified(QTimeZone::UTC).toMSecsSinceEpoch();
        if(!path.isEmpty() && time<bestTime)continue;
        const auto name=folder.relativeFilePath(info.filePath()).chopped(4);
        if(path.isEmpty() || deckPrecedes(time,name,bestTime,bestName)) {
            path=info.filePath();
            bestName=name;
            bestTime=time;
        }
    }
    return QUrl::fromLocalFile(path);
}

void ClientController::prepareDeckLibrary() {
    // 工作线程只持有快照。切换目录、资源或同步保存后，旧任务不能覆盖当前列表。
    auto* scan=new QFutureWatcher<DeckLibrary>(this);
    pendingLibrary_=scan;
    recheckLibrary_=false;
    connect(scan,&QFutureWatcher<DeckLibrary>::finished,this,[this,scan] {
        scan->deleteLater();
        if(scan!=pendingLibrary_)return;
        pendingLibrary_=nullptr;
        deckLibrary_=scan->future().takeResult();
        if(recheckLibrary_ && !deckLibraryCurrent()) {
            prepareDeckLibrary();
            return;
        }
        emit deckFilesReady(deckLibrary_.rows);
    });
    scan->setFuture(QtConcurrent::run([folder=QDir(deckDirectory().toLocalFile()),catalog=catalog_,previous=deckLibrary_] {
        return readDeckLibrary(folder,catalog,previous);
    }));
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
    if(selected.isEmpty() || !QFileInfo::exists(selected.toLocalFile()))
        selected=newestDeck(QDir(deckDirectory().toLocalFile()));
    prepareDeckLibrary();
    if(!selected.isEmpty())deckEditor_.open(selected);
    emit detailChanged();emit sceneChanged();
}
bool ClientController::restartPractice(){return engine_.startPractice(deckEditor_.data());}

QObject* ClientController::openReplayDeck(int row,int seat) {
    const auto deck=replayIndex_.deck(row,seat);
    if(deck.zones[0].isEmpty() && deck.zones[1].isEmpty())return nullptr;
    return openDeckCopy(deck);
}

QObject* ClientController::openRankDeck(const QString& link) {
    if(!homeMode() || session_.active() || mycard_.busy())return nullptr;
    const auto deck=DeckDocument::sharedList(link);
    return deck ? openDeckCopy(*deck) : nullptr;
}

QObject* ClientController::openDeckCopy(const DeckList& deck) {
    // 录像和天梯共用临时文档，另存不会切换首页卡组或清空原稿的撤销记录。
    replayDeck_.cardInfo=deckEditor_.cardInfo;
    replayDeck_.setLibraryDirectory(deckDirectory().toLocalFile(),!userRoot_.isEmpty());
    replayDeck_.setBanlists(deckEditor_.banlists());
    replayDeck_.setBanlistIndex(deckEditor_.banlistIndex());
    replayDeck_.openSnapshot(deck);
    return &replayDeck_;
}

#ifdef Q_OS_WIN
// 仅用于验证已有列表。一次读取目录项自带的时间和大小，避免 Qt 逐个查询文件。
// 遇到重解析点、枚举异常或任何差异，交回下方的 Qt 路径重新判定文件及目录。
template<class Cache>
static bool deckFilesUnchanged(const QString& root,const Cache& cached) {
    const auto millis=[](FILETIME time) {
        const auto ticks=(quint64(time.dwHighDateTime)<<32)|time.dwLowDateTime;
        return qint64(ticks/10000)-11644473600000LL; // 1601 至 1970 的毫秒差
    };
    QStringList pending{root};
    qsizetype count=0;
    while(!pending.isEmpty()) {
        const auto prefix=pending.takeLast()+"/";
        const auto pattern=QDir::toNativeSeparators(prefix+"*").toStdWString();
        WIN32_FIND_DATAW entry;
        const auto handle=FindFirstFileExW(pattern.c_str(),FindExInfoBasic,&entry,FindExSearchNameMatch,nullptr,0);
        if(handle==INVALID_HANDLE_VALUE)return false;
        const auto close=qScopeGuard([handle]{FindClose(handle);});
        do {
            if(entry.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)return false;
            if(entry.dwFileAttributes & (FILE_ATTRIBUTE_HIDDEN|FILE_ATTRIBUTE_SYSTEM))continue;
            const auto name=QString::fromWCharArray(entry.cFileName);
            if(entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                if(name!="." && name!="..")pending.append(prefix+name);
            } else if(name.endsWith(".ydk",Qt::CaseInsensitive)) {
                const auto it=cached.constFind(prefix+name);
                const auto size=(qint64(entry.nFileSizeHigh)<<32)|entry.nFileSizeLow;
                if(it==cached.cend() || it->size!=size || it->modified!=millis(entry.ftLastWriteTime)
                   || it->created!=millis(entry.ftCreationTime))return false;
                ++count;
            }
        } while(FindNextFileW(handle,&entry));
        if(GetLastError()!=ERROR_NO_MORE_FILES)return false;
    }
    return count==cached.size();
}
#endif

bool ClientController::deckLibraryCurrent() const {
#ifdef Q_OS_WIN
    return deckLibrary_.scanned && deckLibrary_.boxes.size()==deckLibrary_.rows.size()
        && deckFilesUnchanged(deckDirectory().toLocalFile(),deckLibrary_.boxes);
#else
    return false;
#endif
}

QVariantList ClientController::requestDeckFiles() {
    // 打开界面时复用启动扫描。若期间又有请求，完成时核对是否有外部增删。
    if(pendingLibrary_) {
        recheckLibrary_=true;
        return {};
    }
    if(deckLibraryCurrent())return deckLibrary_.rows;
    prepareDeckLibrary();
    return {};
}

QVariantList ClientController::deckFiles() {
    // 保存、改名和删除后需要立即拿到最新顺序，以便选中下一副。
    const bool notify=pendingLibrary_!=nullptr;
    if(pendingLibrary_ && pendingLibrary_->isFinished())deckLibrary_=pendingLibrary_->future().takeResult();
    pendingLibrary_=nullptr;
    if(!deckLibraryCurrent())
        deckLibrary_=readDeckLibrary(QDir(deckDirectory().toLocalFile()),catalog_,deckLibrary_);
    if(notify)emit deckFilesReady(deckLibrary_.rows);
    return deckLibrary_.rows;
}

ClientController::DeckLibrary ClientController::readDeckLibrary(const QDir& folder,const CardCatalog& catalog,
                                                                const DeckLibrary& previous) {
    DeckLibrary current;
    current.scanned=true;
    QList<BoxCacheEntry> sorted;
    sorted.reserve(previous.rows.size());
    QDirIterator files(folder.path(),{"*.ydk"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
    while(files.hasNext()) {
        const auto info=files.nextFileInfo();
        const auto path=info.filePath();
        BoxCacheEntry box{info.lastModified(QTimeZone::UTC).toMSecsSinceEpoch(),
            info.birthTime(QTimeZone::UTC).toMSecsSinceEpoch(),info.size(),{},{}};
        const auto old=previous.boxes.constFind(path);
        // 单副牌表变化时，其他行连同日期、相对路径和显示内容一起复用。
        if(old!=previous.boxes.cend() && old->modified==box.modified && old->created==box.created && old->size==box.size) {
            current.boxes.insert(path,*old);
            sorted.append(*old);
            continue;
        }
        box.name=folder.relativeFilePath(path).chopped(4);
        const auto modified=info.lastModified().toLocalTime().toString("yyyy-MM-dd HH:mm");
        const auto file=QUrl::fromLocalFile(path);
        DeckList deck;
        QString error,kind,counts;
        if(DeckList::read(file,deck,error)) {
            kind=deck.boxKind([&catalog](quint32 code){return catalog.cardType(code);});
            counts=QStringLiteral("%1 / %2 / %3").arg(deck.zones[0].size())
                .arg(deck.zones[1].size()).arg(deck.zones[2].size());
        }
        box.row=QVariantMap{{"name",box.name},{"boxKind",kind.isEmpty()?QStringLiteral("normal"):kind},
            {"counts",counts},{"displayName",box.name+"  ·  "+modified},{"file",file},
            {"modified",modified},{"modifiedAt",box.modified},{"created",info.birthTime().toLocalTime().toString("yyyy-MM-dd HH:mm")}};
        // 无法读取的文件仍显示，但下次请求需要重试。
        if(!kind.isEmpty())current.boxes.insert(path,box);
        sorted.append(std::move(box));
    }
    std::sort(sorted.begin(),sorted.end(),[](const BoxCacheEntry& a,const BoxCacheEntry& b){
        return deckPrecedes(a.modified,a.name,b.modified,b.name);
    });
    current.rows.reserve(sorted.size());
    for(auto& box:sorted)current.rows.append(std::move(box.row));
    return current;
}
QVariantList ClientController::previewDeck(const QUrl& file) const {
    // 悬停只读取临时文档，不更换当前构筑，也不触碰未保存的编辑。
    DeckDocument preview;preview.cardInfo=[this](quint32 code){return catalog_.card(code);};
    // 切换预览时和当前牌表使用同一张禁限表，避免同一张卡的限制数发生变化。
    preview.setBanlists(deckEditor_.banlists());
    preview.setBanlistIndex(deckEditor_.banlistIndex());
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
QString ClientController::instanceHints(int instance,quint32 code) const {
    const auto raw=session_.state().card(instance);
    if(!instance || !code || raw.value("code").toUInt()!=code)return {};
    return enrich(raw).value("hintText").toString();
}

QVariantMap ClientController::enrich(QVariantMap raw) const {
    const auto code=raw.value("code").toUInt();
    QVariantMap result=present({raw.value("instance").toInt(),code,raw.value("known").toBool(),raw.value("faceDown").toBool()});
    for(auto i=raw.cbegin();i!=raw.cend();++i) result.insert(i.key(),i.value());
    if(code && result.value("known").toBool()) {
        const auto zone=raw.value("location").toInt();
        if(zone && zone!=1 && !raw.value("inferred").toBool() && !raw.value("viewLocked").toBool()) {
            QStringList hints;
            // STATUS_PROC_COMPLETE 只说明正规手续已完成，不代表当前一定可以苏生。
            constexpr auto specialTypes=0x80|0x40|0x2000|0x800000|0x4000000|0x2000000;
            if((raw.value("status").toUInt()&0x8) && (result.value("type").toUInt()&specialTypes))
                hints.append(QStringLiteral("已用正规方法特殊召唤"));
            const auto value=raw.value("hintValue").toUInt();
            if((zone==4 || zone==8) && !raw.value("faceDown").toBool()) {
                switch(raw.value("hintType").toInt()) {
                case 1: if(value)hints.append(QStringLiteral("回合计数：%1").arg(value));break;
                case 2: if(value)hints.append(QStringLiteral("宣言卡名：%1").arg(catalog_.cardName(value)));break;
                case 3: if(value)hints.append(QStringLiteral("宣言种族：%1").arg(catalog_.raceName(value)));break;
                case 4: if(value)hints.append(QStringLiteral("宣言属性：%1").arg(catalog_.attributeName(value)));break;
                case 5: hints.append(QStringLiteral("宣言数字：%1").arg(qint32(value)));break;
                }
            }
            const auto descriptions=raw.value("descriptionHints").toMap();
            for(auto it=descriptions.cbegin();it!=descriptions.cend();++it) {
                auto label=catalog_.description(it.key().toUInt());
                if(label.isEmpty())label=QStringLiteral("描述未收录");
                if(it.value().toInt()>1)label+=QStringLiteral(" ×%1").arg(it.value().toInt());
                hints.append(label);
            }
            if(!hints.isEmpty())result.insert("hintText",hints.join("\n"));
        }
        const auto currentNameCode=raw.value("currentNameCode").toUInt();
        if(currentNameCode && currentNameCode!=code && currentNameCode!=result.value("alias").toUInt()
           && !raw.value("faceDown").toBool()) {
            const auto name=catalog_.cardName(currentNameCode);
            if(name!=result.value("name").toString())
                result.insert("changedName",name.isEmpty()?QStringLiteral("卡名已变更"):name);
        }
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
        int total=0;
        for(auto it=values.cbegin();it!=values.cend();++it) {
            const int count=it.value().toInt();
            if(count<=0) continue;
            total+=count;
            counters.append(QStringLiteral("%1：%2").arg(catalog_.counterName(it.key().toUInt())).arg(count));
        }
        result.insert("counterTotal",total);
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

void ClientController::applyDisplay() {
    catalog_.setDisplay(display_.language(),display_.names(),display_.effects());
}

bool ClientController::applyResourceUpdate() {
    if(!pendingResources_ || !homeMode() || session_.active() || engine_.busy() || engine_.hosting()
       || mycard_.matching() || mycard_.busy() || deckEditor_.siding())return false;

    // 不重新打开首页卡组，保留编辑中的草稿、撤销记录和玩家选择的禁限表。
    auto next=std::move(pendingResources_);
    root_=next->root;
    if(userRoot_.isEmpty())deckEditor_.setLibraryDirectory(deckDirectory().toLocalFile(),false);
    superPreRoot_=next->superPre;
    restrictionIndex_.clear();
    catalog_=std::move(next->catalog);
    pendingLibrary_=nullptr;
    deckLibrary_={};
    applyDisplay();
    prepareDeckLibrary();
    resourceVersions_ = loadedVersions(root_,superPreRoot_);
    engine_.setDataRoot(root_,superPreRoot_,next->replayScripts);
    session_.setProbeDataRoot(root_,superPreRoot_);
    preferExpansionScript_=true;
    session_.quickAnimation=true;
    session_.drawSingleChain=false;
    error_.clear();
    replayIndex_.clear();
    detail_.clear();
    const auto previous=deckEditor_.banlists().value(deckEditor_.banlistIndex()).toMap().value("name");
    const auto lists=banlists();
    deckEditor_.setBanlists(lists);
    for(int i=0;i<lists.size();++i) {
        if(lists.at(i).toMap().value("name")==previous){deckEditor_.setBanlistIndex(i);break;}
    }
    emit catalogChanged();
    emit detailChanged();
    emit hoveredChanged();
    return true;
}

bool ClientController::loadData(const QUrl& directory) {
    return loadResources(directory,{},{});
}
bool ClientController::loadResources(const QUrl& directory,const QString& superPre,const QString& replayScripts) {
    superPreRoot_=superPre;
    root_ = QDir(directory.isLocalFile() ? directory.toLocalFile() : directory.toString()).absolutePath();
    if(userRoot_.isEmpty())deckEditor_.setLibraryDirectory(deckDirectory().toLocalFile(),false);
    resourceVersions_ = loadedVersions(root_,superPreRoot_);
    engine_.setDataRoot(root_,superPre,replayScripts);
    session_.setProbeDataRoot(root_,superPre);
    session_.quickAnimation=true;session_.drawSingleChain=false;preferExpansionScript_=false;
    QFile config(QDir(root_).filePath("system.conf"));
    if(config.open(QIODevice::ReadOnly|QIODevice::Text)) {
        QTextStream stream(&config);
        while(!stream.atEnd()) {
            const auto parts=stream.readLine().split('=');if(parts.size()!=2)continue;
            const auto key=parts[0].trimmed();bool ok=false;const int value=parts[1].trimmed().toInt(&ok);if(!ok)continue;
            // 新客户端固定使用快速节奏，不沿用旧客户端的慢速动画设置。
            if(key=="draw_single_chain")session_.drawSingleChain=value!=0;
            else if(key=="prefer_expansion_script")preferExpansionScript_=value==1;
        }
    }
    pendingLibrary_=nullptr;
    deckLibrary_={};
    restrictionIndex_.clear();
    const bool loaded = catalog_.load(root_, &error_, superPre);
    if(loaded) applyDisplay();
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

bool ClientController::canInspectDeck() const {
    if(!session_.inDuel() || !session_.state().started || session_.observer() || session_.tagDuel()
       || session_.takeoverMode() || session_.replayMode()) return false;
    return session_.practiceMode() ? !engine_.currentPracticeDeck().isEmpty() : !session_.deck().zones[0].isEmpty();
}

QVariantMap ClientController::remainingDeck() const {
    if(!canInspectDeck()) return {};
    // 联机使用服务器已确认的本局牌表。练习允许在起手窗口临时换备。
    QList<quint32> main;
    if(session_.practiceMode()) {
        const auto codes=engine_.currentPracticeDeck().value("main").toList();
        for(const auto& code:codes) main.append(code.toUInt());
    } else main=session_.deck().zones[0];
    const auto counts=session_.state().remainingMain(main);
    const auto sorted=deckEditor_.sortedCodes(counts.keys());
    const int size=session_.state().ownDeckSize();
    int total=0;
    QVariantList cards;
    for(auto code:sorted) {
        const int count=counts.value(code);
        cards.append(QVariantMap{{"code",code},{"count",count}});
        total+=count;
    }
    return {{"size",size},{"cards",cards},{"uncertain",total!=size}};
}

QVariantMap ClientController::scene() const {
    QVariantMap result;
    if(homeMode() && !session_.practiceMode()) {
        const auto deck=deckEditor_.data();QVariantList main,extra;
        for(const auto& code:deck["main"].toList()){Q_UNUSED(code);main.append(present({0,0,false,true}));}
        for(const auto& code:deck["extra"].toList())extra.append(present({0,code.toUInt(),true,true}));
        // 进房到开局之间也保留联机场景的空区域，只有我方两个牌堆取自首页卡盒。
        if(session_.inLobby()) result=session_.state().scene();
        result.insert("ownDeck",main);
        result.insert("ownExtra",extra);
        return result;
    }
    if(liveMode_) {
        const auto raw=session_.state().scene();
        for(auto i=raw.begin();i!=raw.end();++i) {
            QVariantList cards;
            for(const auto& card:i.value().toList()) {
                auto item=enrich(card.toMap());
                if(item.value("overlayCount").toInt()) {
                    QVariantList materials;
                    for(const auto& material:item.value("overlayCards").toList())materials.append(enrich(material.toMap()));
                    item["overlayCards"]=materials;
                }
                cards.append(item);
            }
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
    if(!code || root_.isEmpty() || !catalog_.contains(code)) return {};
    code=catalog_.scriptCode(code);
    if(description && (description >> 4) != code) return {};

    QStringList folders{"script", "expansions/script"};
    if(!superPreRoot_.isEmpty() || preferExpansionScript_) folders.swapItemsAt(0, 1);
    for(const auto& folder : folders) {
        const auto root=QDir(folder=="script" || superPreRoot_.isEmpty()?root_:superPreRoot_).canonicalPath();
        if(root.isEmpty())continue;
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

QVariantMap ClientController::detail() const {
    auto data=detail_;
    // 只给详情解析系列和卡名链接，避免给场上每个实例重复处理卡文。
    catalog_.addDetailLinks(data);
    return data;
}

QVariantMap ClientController::refreshEffectUses(QVariantMap data, const QVariantMap& preview) const {
    data.remove("effectUses");
    if(!session_.active()) return data;
    const auto& state=session_.state();
    if(!preview.isEmpty()) {
        const int side=preview.value("player",-1).toInt();
        if(side<0 || side>1) return data;
        data["effectPlayer"]=side ^ state.perspectivePlayer;
        data["effectInstance"]=preview.value("instance").toInt();
    }
    const int instance=data.value("instance",data.value("effectInstance")).toInt();
    int player=data.value("effectPlayer",-1).toInt();
    if(player<0 && instance) {
        const auto position=state.locationOf(instance);
        if(!position.isEmpty()) player=position.value("player").toInt() ^ state.perspectivePlayer;
    }
    // 推测位置只用来确定是哪一方。卡名次数仍然有效，单卡次数不能按猜测的位置匹配。
    const int effectInstance=data.value("inferred").toBool()?0:instance;
    if(player>=0) data.insert("effectUses",state.effectUses(data.value("code").toUInt(),effectInstance,player,
        [this](quint32 id){return catalog_.scriptCode(id);}));
    return data;
}

void ClientController::showDetail(QVariantMap card) {
    // 比较完整状态，包括实例、公开范围、实时数值和本回合效果记录。
    card=refreshEffectUses(std::move(card));
    if(detail_==card)return;
    detail_=std::move(card);
    emit detailChanged();
}

void ClientController::inspectEffect(const QVariantMap& link) {
    // 发动卡可能已经离场，保留公开的发动信息，避免随原格的下一张卡改变。
    auto card=catalog_.card(link.value("code").toUInt());
    card["effectInstance"]=link.value("instance");
    card["effectPlayer"]=link.value("player").toInt() ^ session_.state().perspectivePlayer;
    showDetail(std::move(card));
}

void ClientController::inspectCode(quint32 code) {
    showDetail(catalog_.card(code));
}

void ClientController::activateCard(int instance) {
    if(liveMode_) {
        const auto card=session_.state().card(instance);
        if(!card.isEmpty() && !card.value("viewLocked").toBool()) showDetail(enrich(card));
        return;
    }
    for(const auto& zone : zones_) {
        for(const auto& card : zone) {
            if(card.id != instance) continue;
            if(card.known && !card.code) return;
            showDetail(present(card));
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
        if(!card.isEmpty() && !card.value("viewLocked").toBool()) showDetail(enrich(card));
        return;
    }
    for(const auto& zone:zones_) for(const auto& card:zone) if(card.id==instance) {
        if(card.known&&!card.code) return;
        showDetail(present(card));return;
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
