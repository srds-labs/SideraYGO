#pragma once
#include "deck_document.h"
#include <QCryptographicHash>
#include <QDirIterator>
#include <QFutureWatcher>
#include <QJsonArray>
#include <QJsonObject>
#include <QtConcurrent/QtConcurrentRun>

namespace sidera {
// Each connection owns an index. Workers only see value copies and never access the GUI.
class McpDeckIndex final : public QObject {
    struct Result {
        QHash<QString,QString> paths;
        QJsonObject data;
    };
    QHash<QString,QString> paths;
    bool busy=false;
    static Result read(QString directory,QString prefix,QString wanted,QString cached) {
        Result out;
        QJsonArray list;
        const QDir root(directory);
        const auto base=root.canonicalPath();
        auto visit=[&](const QFileInfo& f){
            const auto name=root.relativeFilePath(f.absoluteFilePath());
            if(base.isEmpty() || !name.startsWith(prefix) || f.isSymLink() || f.isJunction()
               || !f.canonicalFilePath().startsWith(base+"/",Qt::CaseInsensitive))return;
            DeckList deck;QString error;
            if(!DeckList::read(QUrl::fromLocalFile(f.absoluteFilePath()),deck,error))return;
            const auto digest=QCryptographicHash::hash(name.toUtf8()+'\0'+deck.toYdk(),QCryptographicHash::Sha256);
            const QString id=QString::fromLatin1(digest.toHex().left(24));
            if(!wanted.isEmpty()){
                if(id==wanted)out.data=QJsonObject::fromVariantMap(deck.data());
                return;
            }
            out.paths.insert(id,f.absoluteFilePath());
            QJsonObject counts{{"main",int(deck.zones[0].size())},{"extra",int(deck.zones[1].size())},
                               {"side",int(deck.zones[2].size())}};
            list.append(QJsonObject{{"name",name},{"deckId",id},{"counts",counts}});
        };
        if(!cached.isEmpty())visit(QFileInfo(cached));
        else if(!base.isEmpty()){
            QDirIterator it(directory,{"*.ydk"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
            while(it.hasNext() && out.data.isEmpty())visit(it.nextFileInfo());
        }
        if(wanted.isEmpty())out.data.insert("decks",list);
        return out;
    }
public:
    using Reply=std::function<void(QJsonObject)>;
    bool load(const QString& directory,const QString& prefix,const QString& id,Reply reply) {
        if(busy)return false;
        busy=true;
        auto* watcher=new QFutureWatcher<Result>(this);
        connect(watcher,&QFutureWatcher<Result>::finished,this,[this,watcher,id,reply]{
            auto result=watcher->result();
            watcher->deleteLater();
            if(id.isEmpty())paths=std::move(result.paths);
            busy=false;
            reply(result.data);
        });
        watcher->setFuture(QtConcurrent::run(&McpDeckIndex::read,directory,prefix,id,paths.value(id)));
        return true;
    }
};
}
