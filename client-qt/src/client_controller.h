#pragma once

#include "card_catalog.h"
#include "selection_session.h"
#include "duel_session.h"
#include "engine_service.h"
#include "mycard_service.h"
#include <QObject>
#include <QUrl>
#include <QDir>

namespace sidera {

class ClientController : public QObject {
    Q_OBJECT
    Q_PROPERTY(int cardCount READ cardCount NOTIFY catalogChanged)
    Q_PROPERTY(QString dataRoot READ dataRoot NOTIFY catalogChanged)
    Q_PROPERTY(QUrl deckDirectory READ deckDirectory NOTIFY catalogChanged)
    Q_PROPERTY(QUrl replayDirectory READ replayDirectory NOTIFY catalogChanged)
    Q_PROPERTY(QUrl playerDirectory READ playerDirectory NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap assets READ assets NOTIFY catalogChanged)
    Q_PROPERTY(QString error READ error NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap detail READ detail NOTIFY detailChanged)
    Q_PROPERTY(QVariantMap scene READ scene NOTIFY sceneChanged)
    Q_PROPERTY(bool selecting READ selecting NOTIFY selectionChanged)
    Q_PROPERTY(bool canConfirm READ canConfirm NOTIFY selectionChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(QVariantList selectedInstances READ selectedInstances NOTIFY selectionChanged)
    Q_PROPERTY(QString feedback READ feedback NOTIFY feedbackChanged)
    Q_PROPERTY(QObject* session READ session CONSTANT)
    Q_PROPERTY(QObject* deckEditor READ deckEditor CONSTANT)
    Q_PROPERTY(QObject* engine READ engine CONSTANT)
    Q_PROPERTY(QObject* mycard READ mycard CONSTANT)
    Q_PROPERTY(bool homeMode READ homeMode NOTIFY sceneChanged)
    Q_PROPERTY(bool liveMode READ liveMode NOTIFY sceneChanged)
    Q_PROPERTY(int hoveredInstance READ hoveredInstance WRITE setHoveredInstance NOTIFY hoveredChanged)
    Q_PROPERTY(QVariantMap hoveredCard READ hoveredCard NOTIFY hoveredChanged)
    Q_PROPERTY(QVariantMap hoveredPosition READ hoveredPosition NOTIFY hoveredChanged)
public:
    explicit ClientController(QObject* parent = nullptr);
    void setManagedUserRoot(const QString& root);
    QUrl playerDirectory() const { return QUrl::fromLocalFile(userRoot_.isEmpty()?root_:userRoot_); }
    QUrl deckDirectory() const { return QUrl::fromLocalFile(QDir(userRoot_.isEmpty()?root_:userRoot_).filePath("deck")); }
    QUrl replayDirectory() const { return QUrl::fromLocalFile(QDir(userRoot_.isEmpty()?root_:userRoot_).filePath("replay")); }
    QObject* session() { return &session_; }
    QObject* deckEditor() {return &deckEditor_;}
    QObject* engine() {return &engine_;}
    QObject* mycard() {return &mycard_;}
    bool homeMode() const {return homeEnabled_ && (!session_.active() || session_.practiceMode()) && !session_.replayMode();}
    Q_INVOKABLE void enableHome();
    Q_INVOKABLE bool restartPractice();
    Q_INVOKABLE QVariantList deckFiles() const;
    Q_INVOKABLE QVariantList replayFiles() const;
    Q_INVOKABLE QVariantList previewDeck(const QUrl& file) const;
    Q_INVOKABLE QVariantList banlists() const;
    Q_INVOKABLE QVariantList deckSearch(const QString& text,const QVariantMap& filters) const {return catalog_.deckSearch(text,filters);}
    Q_INVOKABLE QVariantList declarationFlags(bool race) const;
    DuelSession& duelSession() { return session_; }
    bool liveMode() const { return liveMode_; }
    int hoveredInstance() const {return hoveredInstance_;}
    void setHoveredInstance(int instance);
    QVariantMap hoveredCard() const {return enrich(session_.state().card(hoveredInstance_));}
    Q_INVOKABLE QString fieldTexture(quint32 code) const;
    QVariantMap hoveredPosition() const {return session_.state().locationOf(hoveredInstance_);}
    Q_INVOKABLE QVariantMap cardInfo(quint32 code) const { return catalog_.card(code); }
    Q_INVOKABLE QVariantMap effectContext(quint32 code, quint32 description) const;
    Q_INVOKABLE bool loadData(const QUrl& directory);
    Q_INVOKABLE QVariantList search(const QString& text) const { return catalog_.search(text); }
    Q_INVOKABLE QVariantList declarationSearch(const QString& text) const {
        const auto request=session_.request();
        return request.value("mode")=="declareCard" ? catalog_.declarationSearch(text,request.value("opcodes").toList()) : QVariantList{};
    }
    Q_INVOKABLE void inspectCode(quint32 code);
    Q_INVOKABLE void activateCard(int instance);
    Q_INVOKABLE void hoverCard(int instance);
    Q_INVOKABLE void beginSelection();
    Q_INVOKABLE bool confirmSelection();
    Q_INVOKABLE void cancelSelection();
    Q_INVOKABLE void playUiSound(const QString& sound) {emit uiSoundRequested(sound);}
    int cardCount() const { return catalog_.size(); }
    QString dataRoot() const { return root_; }
    QVariantMap assets() const { return {{"cover", catalog_.texture("cover.jpg")}, {"background", catalog_.texture("bg.jpg")},{"drawFieldSpell",drawFieldSpell_},
        {"hand1",catalog_.texture("f1.jpg")},{"hand2",catalog_.texture("f2.jpg")},{"hand3",catalog_.texture("f3.jpg")}}; }
    QString error() const { return error_; }
    QVariantMap detail() const { return detail_; }
    QVariantMap scene() const;
    bool selecting() const { return selection_.active(); }
    bool canConfirm() const { return selection_.canConfirm(); }
    int selectedCount() const { return selection_.count(); }
    QVariantList selectedInstances() const;
    QString feedback() const { return feedback_; }
signals:
    void catalogChanged();
    void detailChanged();
    void sceneChanged();
    void selectionChanged();
    void feedbackChanged();
    void hoveredChanged();
    void uiSoundRequested(const QString& sound);
    void libraryWarning(const QString& message);
    void roomDeckStored(const QUrl& file);
private:
    struct Instance { int id; quint32 code; bool known; bool faceDown; };
    void createPreview();
    QVariantMap present(const Instance& card) const;
    QVariantMap enrich(QVariantMap raw) const;
    void setFeedback(const QString& value);
    CardCatalog catalog_;
    QString root_, userRoot_, error_, feedback_;
    QVariantMap detail_;
    QHash<QString, QVector<Instance>> zones_;
    SelectionSession selection_;
    DuelSession session_;
    EngineService engine_{session_,this};
    MyCardService mycard_{session_,this};
    DeckDocument deckEditor_;
    bool liveMode_ = false;
    bool homeEnabled_ = false;
    int hoveredInstance_ = 0;
    bool drawFieldSpell_ = true;
    bool preferExpansionScript_ = false;
};

}
