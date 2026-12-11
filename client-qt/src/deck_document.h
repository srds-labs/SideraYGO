#pragma once
#include <QObject>
#include <QUrl>
#include <QVariantMap>
#include <functional>

namespace sidera {
struct DeckList {
    QVector<quint32> zones[3];
    QVariantMap data() const;
    static bool fromData(const QVariantMap& data, DeckList& result, QString& error);
    static bool read(const QUrl& file, DeckList& result, QString& error);
    bool write(const QUrl& file, QString& error) const;
    QString validate(const DeckList* original=nullptr) const;
    QString boxKind(const std::function<quint32(quint32)>& typeOf) const;
};

class DeckDocument : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList sections READ sections NOTIFY changed)
    Q_PROPERTY(QVariantMap data READ data NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(bool dirty READ dirty NOTIFY changed)
    Q_PROPERTY(bool hasUnsavedDraft READ hasUnsavedDraft NOTIFY changed)
    Q_PROPERTY(QUrl draftFile READ draftFile NOTIFY changed)
    Q_PROPERTY(bool siding READ siding NOTIFY changed)
    Q_PROPERTY(bool sideValid READ sideValid NOTIFY changed)
    Q_PROPERTY(QString sideHint READ sideHint NOTIFY changed)
    Q_PROPERTY(QUrl file READ file NOTIFY changed)
    Q_PROPERTY(QVariantMap fileTimes READ fileTimes NOTIFY changed)
    Q_PROPERTY(QVariantList banlists READ banlists NOTIFY changed)
    Q_PROPERTY(int banlistIndex READ banlistIndex WRITE setBanlistIndex NOTIFY changed)
    Q_PROPERTY(QStringList problems READ problems NOTIFY changed)
public:
    explicit DeckDocument(QObject* parent=nullptr):QObject(parent){}
    std::function<QVariantMap(quint32)> cardInfo;
    void setLibraryDirectory(const QString& directory) { libraryDirectory_ = directory; }
    Q_INVOKABLE bool open(const QUrl& file);
    Q_INVOKABLE bool save(const QUrl& file);
    Q_INVOKABLE bool saveDraft(const QUrl& file);
    Q_INVOKABLE void clear();
    Q_INVOKABLE bool add(quint32 code, int zone=-1);
    Q_INVOKABLE bool remove(int zone, int index);
    Q_INVOKABLE bool move(int from, int index, int to, int before=-1);
    Q_INVOKABLE void sort();
    Q_INVOKABLE void resetSide();
    Q_INVOKABLE int cardLimit(quint32 code) const;
    void setBanlists(const QVariantList& lists);
    QVariantList banlists() const {return banlists_;}
    int banlistIndex() const {return banlistIndex_;}
    void setBanlistIndex(int index);
    QStringList problems() const;
    void beginSide(const DeckList& deck);
    void endSide();
    QVariantList sections() const;
    QVariantMap data() const {return deck_.data();}
    QString title() const;
    QString error() const {return error_;}
    bool dirty() const {return dirty_;}
    bool hasUnsavedDraft() const {return siding_?draftDirty_:dirty_;}
    QUrl draftFile() const {return siding_?draftFile_:file_;}
    bool siding() const {return siding_;}
    bool sideValid() const {return siding_ && deck_.validate(&baseline_).isEmpty();}
    QString sideHint() const {return siding_?deck_.validate(&baseline_):QString();}
    QUrl file() const {return file_;}
    QVariantMap fileTimes() const;
signals:
    void changed();
private:
    bool accepts(quint32 code,int zone) const;
    bool writeLocal(const DeckList& deck, const QUrl& target, QUrl& current);
    QString libraryDirectory_;
    void edited();
    DeckList deck_,baseline_,draft_;
    QUrl draftFile_;
    bool draftDirty_=false;
    QString error_;
    QUrl file_;
    bool dirty_=false,siding_=false;
    QVariantList banlists_;
    QVariantMap limits_;
    int banlistIndex_=0;
};
}
