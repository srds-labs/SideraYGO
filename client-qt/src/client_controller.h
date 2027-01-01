#pragma once

#include "card_catalog.h"
#include "card_display.h"
#include "legacy_import.h"
#include "replay_index.h"
#include "selection_session.h"
#include "duel_audio.h"
#include "duel_session.h"
#include "engine_service.h"
#include "mycard_service.h"
#include <QObject>
#include <memory>
#include <QUrl>
#include <QDir>
#include <QFutureWatcher>

namespace sidera {

class ClientController : public QObject {
    Q_OBJECT
    Q_PROPERTY(QObject* cardDisplay READ cardDisplay CONSTANT)
    Q_PROPERTY(int cardCount READ cardCount NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap resourceVersions READ resourceVersions NOTIFY catalogChanged)
    Q_PROPERTY(QString dataRoot READ dataRoot NOTIFY catalogChanged)
    Q_PROPERTY(QString soundMode READ soundMode WRITE setSoundMode NOTIFY soundModeChanged)
    Q_PROPERTY(sidera::DuelAudio* audio READ audio CONSTANT)
    Q_PROPERTY(bool hasVoice READ hasVoice NOTIFY soundModeChanged)
    Q_PROPERTY(bool hasStar READ hasStar NOTIFY soundModeChanged)
    Q_PROPERTY(QUrl deckDirectory READ deckDirectory NOTIFY catalogChanged)
    Q_PROPERTY(QObject* legacyImport READ legacyImport CONSTANT)
    Q_PROPERTY(QAbstractItemModel* replayIndex READ replayIndex CONSTANT)
    Q_PROPERTY(QUrl replayDirectory READ replayDirectory NOTIFY catalogChanged)
    Q_PROPERTY(bool autoRps READ autoRps WRITE setAutoRps NOTIFY autoRpsChanged)
    Q_PROPERTY(bool autoSaveReplays READ autoSaveReplays WRITE setAutoSaveReplays NOTIFY autoSaveReplaysChanged)
    Q_PROPERTY(QUrl playerDirectory READ playerDirectory NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap assets READ assets NOTIFY catalogChanged)
    Q_PROPERTY(QString error READ error NOTIFY catalogChanged)
    Q_PROPERTY(QVariantMap detail READ detail NOTIFY detailChanged)
    Q_PROPERTY(QVariantMap scene READ scene NOTIFY sceneChanged)
    Q_PROPERTY(bool canInspectDeck READ canInspectDeck NOTIFY sceneChanged)
    Q_PROPERTY(QVariantMap remainingDeck READ remainingDeck NOTIFY sceneChanged)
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
    CardDisplay* cardDisplay() { return &display_; }
    explicit ClientController(QObject* parent = nullptr);
    void setManagedUserRoot(const QString& root,const MyCardLibrary& library = {});
    QString soundMode() const {return soundMode_;}
    DuelAudio* audio() {return &audio_;}
    bool hasVoice() const {return hasVoice_;}
    bool hasStar() const {return hasStar_;}
    void setSoundMode(const QString& mode);
    QStringList soundPaths(const QString& name) const;
    QUrl playerDirectory() const { return QUrl::fromLocalFile(userRoot_.isEmpty()?root_:userRoot_); }
    QUrl deckDirectory() const { return QUrl::fromLocalFile(QDir(userRoot_.isEmpty()?root_:userRoot_).filePath("deck")); }
    QUrl replayDirectory() const { return QUrl::fromLocalFile(QDir(userRoot_.isEmpty()?root_:userRoot_).filePath("replay")); }
    QObject* session() { return &session_; }
    QObject* deckEditor() {return &deckEditor_;}
    QObject* engine() {return &engine_;}
    QObject* mycard() {return &mycard_;}
    bool homeMode() const {return homeEnabled_ && !session_.resultPending() && (!session_.active() || session_.inLobby() || session_.practiceMode()) && !session_.replayMode();}
    Q_INVOKABLE QObject* createWindowDisplay(QObject* window);
    Q_INVOKABLE void enableHome();
    Q_INVOKABLE bool restartPractice();
    Q_INVOKABLE QVariantList deckFiles();
    Q_INVOKABLE QVariantList requestDeckFiles();
    bool autoRps() const {return autoRps_;}
    bool autoSaveReplays() const {return autoSaveReplays_;}
    void setAutoRps(bool enabled);
    void setAutoSaveReplays(bool enabled);
    // 对局录像使用收到时分配的 ID，0 表示当前练习。
    Q_INVOKABLE QVariantMap saveLocalReplay(quint64 replayId,const QString& name);
    Q_INVOKABLE QVariantList replayFiles() const {return listReplayFiles(replayDirectory().toLocalFile());}
    LegacyImport* legacyImport() {return &legacyImport_;}
    QAbstractItemModel* replayIndex() {return &replayIndex_;}
    Q_INVOKABLE void refreshReplays() {replayIndex_.scan(replayDirectory().toLocalFile(),catalog_);}
    Q_INVOKABLE QObject* openRankDeck(const QString& link);
    void enableLadder() { mycard_.ladder()->allowNetwork(); }
    Q_INVOKABLE QObject* openReplayDeck(int row,int seat);
    Q_INVOKABLE QVariantList previewDeck(const QUrl& file) const;
    Q_INVOKABLE QVariantList banlists() const;
    Q_INVOKABLE QVariantMap roomBookmarks() const;
    Q_INVOKABLE bool saveRoomBookmarks(const QVariantList& rooms);
    Q_INVOKABLE bool saveRoomPresets(const QVariantList& presets);
    Q_INVOKABLE QVariantList deckSearch(const QString& text,const QVariantMap& filters,DeckDocument* editor=nullptr) const {
        return catalog_.deckSearch(text,filters,editor?editor->limits():deckEditor_.limits());
    }
    Q_INVOKABLE QVariantList deckSearchRows(const QString& text,const QVariantMap& filters,DeckDocument* editor) const {
        return catalog_.deckSearch(text,filters,editor?editor->limits():deckEditor_.limits(),CardCatalog::SearchResult::Summary);
    }
    Q_INVOKABLE QVariantList declarationFlags(bool race) const;
    Q_INVOKABLE QString victoryReason(quint32 code) const { return catalog_.victoryReason(code); }
    DuelSession& duelSession() { return session_; }
    bool canInspectDeck() const;
    QVariantMap remainingDeck() const;
    bool liveMode() const { return liveMode_; }
    int hoveredInstance() const {return hoveredInstance_;}
    void setHoveredInstance(int instance);
    QVariantMap hoveredCard() const {return enrich(session_.state().card(hoveredInstance_));}
    QVariantMap hoveredPosition() const {return session_.state().locationOf(hoveredInstance_);}
    Q_INVOKABLE QString instanceHints(int instance,quint32 code) const;
    Q_INVOKABLE quint32 cardType(quint32 code) const { return catalog_.cardType(code); }
    Q_INVOKABLE QVariantMap cardInfo(quint32 code) const { return catalog_.card(code); }
    Q_INVOKABLE QVariantMap cardArt(quint32 code) const { return catalog_.cardArt(code); }
    Q_INVOKABLE QString cardName(quint32 code) const {
        const auto name=catalog_.cardName(code);
        return !code || !name.isEmpty() ? name : QStringLiteral("未收录卡片 %1").arg(code);
    }
    Q_INVOKABLE QVariantMap cardDetails(quint32 code) const { return catalog_.cardDetails(code); }
    Q_INVOKABLE QVariantMap effectContext(quint32 code, quint32 description) const;
    void queueResourceUpdate(std::unique_ptr<LoadedResources> resources) { pendingResources_=std::move(resources); }
    Q_INVOKABLE bool applyResourceUpdate();
    Q_INVOKABLE bool loadData(const QUrl& directory);
    bool loadResources(const QUrl& directory,const QString& superPre,const QString& replayScripts);
    Q_INVOKABLE QVariantList search(const QString& text) const { return catalog_.search(text); }
    Q_INVOKABLE QVariantList searchRows(const QString& text) const {
        return catalog_.search(text,100,CardCatalog::SearchResult::Summary);
    }
    Q_INVOKABLE QVariantList practiceHandSearch(const QString& text) const { return catalog_.practiceHandSearch(text); }
    Q_INVOKABLE QVariantList cardsMentioning(quint32 code) const { return catalog_.cardsMentioning(code); }
    Q_INVOKABLE QVariantList declarationSearch(const QString& text) const {
        const auto request=session_.request();
        return request.value("mode")=="declareCard" ? catalog_.declarationSearch(text,request.value("opcodes").toList()) : QVariantList{};
    }
    Q_INVOKABLE void inspectCode(quint32 code);
    Q_INVOKABLE void inspectEffect(const QVariantMap& link);
    Q_INVOKABLE QVariantMap refreshEffectUses(QVariantMap card, const QVariantMap& preview = {}) const;
    Q_INVOKABLE void activateCard(int instance);
    Q_INVOKABLE void hoverCard(int instance);
    Q_INVOKABLE void beginSelection();
    Q_INVOKABLE bool confirmSelection();
    Q_INVOKABLE void cancelSelection();
    Q_INVOKABLE void playUiSound(const QString& sound) {emit uiSoundRequested(sound);}
    int cardCount() const { return catalog_.size(); }
    QVariantMap resourceVersions() const { return resourceVersions_; }
    QString dataRoot() const { return root_; }
    QVariantMap assets() const { return {{"cover", catalog_.texture("cover.jpg")}, {"background", catalog_.texture("bg.jpg")},
        {"hand1",catalog_.texture("f1.jpg")},{"hand2",catalog_.texture("f2.jpg")},{"hand3",catalog_.texture("f3.jpg")}}; }
    QString error() const { return error_; }
    QVariantMap detail() const;
    QVariantMap scene() const;
    // QML 按引用比较数组，连续快照里的同一行需要按卡片内容比较。
    Q_INVOKABLE bool sameCardRow(const QVariantList& a,const QVariantList& b) const { return a==b; }
    bool selecting() const { return selection_.active(); }
    bool canConfirm() const { return selection_.canConfirm(); }
    int selectedCount() const { return selection_.count(); }
    QVariantList selectedInstances() const;
    QString feedback() const { return feedback_; }
signals:
    void catalogChanged();
    void deckFilesReady(const QVariantList& files);
    void detailChanged();
    void sceneChanged();
    void selectionChanged();
    void feedbackChanged();
    void hoveredChanged();
    void uiSoundRequested(const QString& sound);
    void soundModeChanged();
    void autoRpsChanged();
    void autoSaveReplaysChanged();
    void libraryWarning(const QString& message);
private:
    struct Instance { int id; quint32 code; bool known; bool faceDown; };
    void createPreview();
    QVariantMap present(const Instance& card) const;
    QVariantMap enrich(QVariantMap raw) const;
    void setFeedback(const QString& value);
    std::unique_ptr<LoadedResources> pendingResources_;
    void applyDisplay();
    CardDisplay display_;
    CardCatalog catalog_;
    QHash<quint32,QList<Restriction>> restrictionIndex_;
    struct BoxCacheEntry {
        qint64 modified, created, size;
        QString name;
        QVariant row;
    };
    struct DeckLibrary {
        bool scanned=false;
        QHash<QString,BoxCacheEntry> boxes;
        QVariantList rows;
    };
    static DeckLibrary readDeckLibrary(const QDir& folder,const CardCatalog& catalog,const DeckLibrary& previous);
    void prepareDeckLibrary();
    bool deckLibraryCurrent() const;
    DeckLibrary deckLibrary_;
    QFutureWatcher<DeckLibrary>* pendingLibrary_=nullptr;
    bool recheckLibrary_=false;
    void showDetail(QVariantMap card);
    ReplayIndex replayIndex_{this};
    LegacyImport legacyImport_{this};
    QVariantMap resourceVersions_;
    QString superPreRoot_;
    QString root_, userRoot_, error_, feedback_;
    QString soundMode_="original";
    DuelAudio audio_{this};
    bool hasVoice_=false,hasStar_=false;
    bool autoRps_=false;
    bool autoSaveReplays_=false;
    QVariantMap detail_;
    QHash<QString, QVector<Instance>> zones_;
    SelectionSession selection_;
    DuelSession session_;
    EngineService engine_{session_,this};
    MyCardService mycard_{session_,this};
    DeckDocument deckEditor_;
    QObject* openDeckCopy(const DeckList& deck);
    DeckDocument replayDeck_{this};
    bool liveMode_ = false;
    bool homeEnabled_ = false;
    int hoveredInstance_ = 0;
    bool preferExpansionScript_ = false;
};

}
