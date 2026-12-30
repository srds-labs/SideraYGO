#pragma once
#include "mycard_library.h"
#include <QFutureWatcher>
#include <QPromise>
#include <QObject>
#include <QUrl>
#include <QVariantMap>

namespace sidera {
// 扫描和写入分成两次后台任务。界面只能选择预览中的文件，不能指定写入路径。
class LegacyImport : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool copying READ copying NOTIFY changed)
    Q_PROPERTY(bool pending READ pending NOTIFY changed)
    Q_PROPERTY(QString folder READ folder NOTIFY changed)
    Q_PROPERTY(QStringList decks READ decks NOTIFY changed)
    Q_PROPERTY(QStringList replays READ replays NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY progressChanged)
public:
    explicit LegacyImport(QObject* parent=nullptr);
    ~LegacyImport() override;
    void configure(const QString& userRoot,const MyCardLibrary& library);
    void discover();
    bool available() const {return !user_.isEmpty();}
    bool busy() const {return busy_;}
    bool copying() const {return copying_;}
    bool pending() const {return pending_;}
    QString folder() const {return plan_.folder;}
    QStringList decks() const {return plan_.names(plan_.decks);}
    QStringList replays() const {return plan_.names(plan_.replays);}
    QString message() const {return plan_.message;}
    int progress() const {return watcher_.progressValue();}
    Q_INVOKABLE void preview(const QUrl& directory={});
    Q_INVOKABLE void dismiss();
    Q_INVOKABLE void confirm(const QVariantList& decks,const QVariantList& replays);
signals:
    void changed();
    void progressChanged();
    void completed(const QUrl& firstDeck);
private:
    struct File {
        QString source,relative,label;
        QByteArray digest;
    };
    struct Plan {
        QString folder,message;
        QList<File> decks,replays;
        QUrl firstDeck;
        bool multiple=false;
        int count() const {return int(decks.size()+replays.size());}
        QStringList names(const QList<File>& files) const;
    };
    static Plan scan(const QList<MyCardInstallation>& roots,const QString& user,const QStringList& areas,QPromise<Plan>& task);
    void start(const QString& folder,bool automatic);
    QString user_;
    MyCardLibrary library_;
    QFutureWatcher<Plan> watcher_;
    Plan plan_;
    bool busy_=false,copying_=false,pending_=false,automatic_=false;
};
}
