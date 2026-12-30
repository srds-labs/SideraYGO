#include "legacy_import.h"
#include "player_files.h"
#include "resource_update.h"
#include <QCryptographicHash>
#include <QDirIterator>
#include <QFile>
#include <QThreadPool>
#include <QSet>

namespace sidera {
namespace {
bool safe(const QString& path) {
    try {validateResourceLocation(path);return true;}
    catch(const std::exception&) {return false;}
}

bool within(const QString& root,const QString& path) {
    const auto relative=QDir(root).relativeFilePath(path);
    return !QDir::isAbsolutePath(relative) && relative!=".." && !relative.startsWith("../");
}

QDirIterator playerFiles(const QString& folder,const QString& area) {
    return QDirIterator(folder,{area=="deck"?"*.ydk":"*.yrp"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
}

QByteArray fingerprint(const QFileInfo& info,int limit) {
    if(info.size()<=0 || info.size()>limit || !safe(info.absoluteFilePath()))return {};
    QFile input(info.absoluteFilePath());
    if(!input.open(QIODevice::ReadOnly))return {};
    const auto bytes=input.read(limit+1);
    if(bytes.size()!=info.size() || input.error()!=QFileDevice::NoError)return {};
    return QCryptographicHash::hash(bytes,QCryptographicHash::Sha256);
}
}

LegacyImport::LegacyImport(QObject* parent):QObject(parent) {
    connect(&watcher_,&QFutureWatcher<Plan>::progressValueChanged,this,&LegacyImport::progressChanged);
    connect(&watcher_,&QFutureWatcher<Plan>::finished,this,[this] {
        if(!busy_ || watcher_.isCanceled())return;
        const bool copied=copying_;
        plan_=watcher_.result();
        copying_=busy_=false;
        pending_=automatic_ && plan_.count()>0;
        emit changed();
        if(copied)emit completed(plan_.firstDeck);
    });
}
LegacyImport::~LegacyImport() {
    watcher_.cancel();
    watcher_.waitForFinished();
}
void LegacyImport::configure(const QString& userRoot,const MyCardLibrary& library) {
    if(busy_) {
        watcher_.cancel();
        watcher_.waitForFinished();
    }
    busy_=copying_=pending_=automatic_=false;
    user_=userRoot;
    library_=library;
    plan_={};
    emit changed();
}
void LegacyImport::dismiss() {
    if(copying_)return;
    if(busy_)watcher_.cancel();
    pending_=automatic_=busy_=false;
    plan_={};
    emit changed();
}
void LegacyImport::discover() {
    if(!available() || busy_ || library_.directory.isEmpty())return;
    start({},true);
}
void LegacyImport::preview(const QUrl& directory) {
    if(!available() || busy_)return;
    if(directory.isEmpty()) {
        start({},false);
    } else if(directory.isLocalFile()) {
        QDir folder(directory.toLocalFile());
        if(QStringList{"deck","replay"}.contains(folder.dirName(),Qt::CaseInsensitive))folder.cdUp();
        start(folder.absolutePath(),false);
    }
}
void LegacyImport::start(const QString& folder,bool automatic) {
    automatic_=automatic;
    pending_=false;
    busy_=true;
    plan_={};
    emit changed();
    QPromise<Plan> task;
    task.start();
    watcher_.setFuture(task.future());
    QThreadPool::globalInstance()->start([user=user_,library=library_,folder,automatic,task=std::move(task)]() mutable {
        QStringList areas{"deck","replay"};
        if(automatic) {
            // 本地找到一份就跳过整类，两个库都有内容时不访问外部目录。
            areas.removeIf([&](const QString& area) {
                const auto target=user+"/"+area;
                return !safe(target) || playerFiles(target,area).hasNext();
            });
        }
        Plan result;
        if(!areas.isEmpty() && !task.isCanceled()) {
            const auto roots=folder.isEmpty()?library.installations():QList<MyCardInstallation>{{{},folder}};
            result=scan(roots,user,areas,task);
        }
        if(!automatic && result.folder.isEmpty())result.message=QStringLiteral("请选择客户端目录。");
        task.addResult(std::move(result));
        task.finish();
    });
}

QStringList LegacyImport::Plan::names(const QList<File>& files) const {
    QStringList result;
    for(const auto& file:files)result.append(multiple?file.label+"  ·  "+file.relative:file.relative);
    return result;
}

LegacyImport::Plan LegacyImport::scan(const QList<MyCardInstallation>& roots,const QString& user,
                                      const QStringList& areas,QPromise<Plan>& task) {
    Plan result;
    if(!safe(user) || roots.isEmpty())return result;
    int skipped=0;
    QMap<QString,QSet<QByteArray>> known;
    QStringList labels;
    for(const auto& installation:roots) {
        const auto& root=installation.root;
        if(task.isCanceled())return {};
        if(!safe(root) || within(user,root) || within(root,user))continue;
        auto label=installation.label();
        for(int suffix=2;labels.contains(label);++suffix)
            label=installation.label()+QStringLiteral(" (%1)").arg(suffix);
        const auto before=result.count();
        for(const auto& area:areas) {
            const bool deck=area=="deck";
            const int limit=deck?65536:2*1024*1024;
            const auto target=user+"/"+area;
            auto source=root+"/"+area;
            if(!QFileInfo(source).isDir())source=root+(deck?"/Deck":"/Replay");
            if(!safe(source) || !QFileInfo(source).isDir() || !safe(target))continue;
            if(result.folder.isEmpty())result.folder=root;
            // 一类只扫描一次本地库。多个客户端的同内容文件共用一条候选。
            if(!known.contains(area)) {
                auto& hashes=known[area];
                auto local=playerFiles(target,area);
                while(local.hasNext()) {
                    if(task.isCanceled())return {};
                    hashes.insert(fingerprint(local.nextFileInfo(),limit));
                }
            }
            auto& hashes=known[area];
            auto files=playerFiles(source,area);
            while(files.hasNext()) {
                if(task.isCanceled())return {};
                const auto info=files.nextFileInfo();
                const auto digest=fingerprint(info,limit);
                if(digest.isEmpty()) {++skipped;continue;}
                if(hashes.contains(digest))continue;
                hashes.insert(digest);
                const auto path=info.absoluteFilePath();
                const auto relative=QDir(source).relativeFilePath(path);
                (deck?result.decks:result.replays).append({path,relative,label,digest});
            }
        }
        if(result.count()>before) {
            if(labels.isEmpty())result.folder=root;
            labels.append(label);
        }
    }
    result.multiple=labels.size()>1;
    if(result.multiple)result.folder=labels.join("  ·  ");
    if(skipped)result.message=QStringLiteral("%1 个文件无法读取或超出大小限制。").arg(skipped);
    return result;
}

void LegacyImport::confirm(const QVariantList& decks,const QVariantList& replays) {
    if(!available() || busy_ || plan_.folder.isEmpty())return;
    Plan chosen;
    chosen.folder=plan_.folder;
    chosen.multiple=plan_.multiple;
    for(const bool deck:{true,false}) {
        const auto& files=deck?plan_.decks:plan_.replays;
        QSet<int> selected;
        for(const auto& value:(deck?decks:replays)) {
            bool ok=false;
            const int index=value.toInt(&ok);
            if(!ok || index<0 || index>=files.size() || selected.contains(index))continue;
            selected.insert(index);
            (deck?chosen.decks:chosen.replays).append(files.at(index));
        }
    }
    if(!chosen.count())return;
    automatic_=pending_=false;
    busy_=copying_=true;
    QPromise<Plan> task;
    task.start();
    task.setProgressRange(0,chosen.count());
    watcher_.setFuture(task.future());
    emit changed();
    QThreadPool::globalInstance()->start([chosen=std::move(chosen),user=user_,task=std::move(task)]() mutable {
        Plan failed;
        failed.folder=chosen.folder;
        failed.multiple=chosen.multiple;
        int done=0;
        for(const bool deck:{true,false}) {
            for(const auto& file:(deck?chosen.decks:chosen.replays)) {
                if(task.isCanceled())break;
                const auto area=user+(deck?"/deck":"/replay");
                const auto target=QFileInfo(area+"/"+file.relative).absolutePath();
                QString error;
                QUrl local;
                if(safe(file.source) && within(area,target))
                    local=keepPlayerFile(target,QUrl::fromLocalFile(file.source),deck?"ydk":"yrp",error,file.digest);
                if(local.isEmpty())(deck?failed.decks:failed.replays).append(file);
                else if(deck && failed.firstDeck.isEmpty())failed.firstDeck=local;
                task.setProgressValue(++done);
            }
        }
        if(failed.count())
            failed.message=QStringLiteral("%1 个文件未能导入，请检查文件或重新选择目录。").arg(failed.count());
        task.addResult(std::move(failed));
        task.finish();
    });
}
}
