#include "mycard_service.h"
#include <QJsonDocument>
#include <QJsonArray>
#include <QDateTime>
#include <QUrlQuery>
#include <QSet>
#include <algorithm>
#include <cmath>
#include <QDebug>
#include <QCoreApplication>
#include <QStandardPaths>
#include <QSaveFile>
#include <QFileInfo>
#include <QFile>
#include <QDir>
#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <dpapi.h>
#endif
namespace sidera {
namespace {
QString transportError(QNetworkReply::NetworkError error) {
    switch(error) {
    case QNetworkReply::HostNotFoundError:return QStringLiteral("找不到 MyCard 服务器，请检查网络或 DNS");
    case QNetworkReply::SslHandshakeFailedError:return QStringLiteral("无法验证 MyCard 的安全连接，请检查系统时间或网络代理");
    case QNetworkReply::TimeoutError:case QNetworkReply::OperationCanceledError:return QStringLiteral("连接 MyCard 超时，请重试");
    case QNetworkReply::ConnectionRefusedError:return QStringLiteral("MyCard 服务器拒绝连接，请稍后重试");
    case QNetworkReply::RemoteHostClosedError:return QStringLiteral("MyCard 连接中断，请重试");
    case QNetworkReply::ProxyConnectionRefusedError:case QNetworkReply::ProxyConnectionClosedError:
    case QNetworkReply::ProxyNotFoundError:case QNetworkReply::ProxyTimeoutError:case QNetworkReply::ProxyAuthenticationRequiredError:
        return QStringLiteral("无法通过代理连接 MyCard，请检查代理设置");
    default:return QStringLiteral("无法连接 MyCard，请检查网络后重试");
    }
}
}

MyCardService::MyCardService(DuelSession& session,QObject* parent,const QUrl& endpoint,const QString& sessionFile):QObject(parent),sessionFile_(sessionFile),session_(session),endpoint_(endpoint) {
    // 测试与诊断程序不访问正式账号文件；只有正式客户端使用默认路径。
    if(sessionFile_.isEmpty() && QCoreApplication::applicationName()=="SideraYGO" && endpoint_==QUrl("https://sapi.moecube.com:444/"))
        sessionFile_=QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)).filePath("mycard-session.bin");
    restoreSession();
    connect(&session_,&DuelSession::changed,this,[this]{
        if(!joining_)return;
        if(!session_.active()){joining_=false;fail(QStringLiteral("竞技房间连接已断开，请重新匹配以尝试重连"));}
        else if(session_.joined() && !session_.observer()) {
            joining_=false;
            if(session_.submitDeckData(deck_)){session_.setReady(true);status_=QStringLiteral("已进入竞技房间");error_.clear();}
            else error_=session_.error();
            deck_.clear();emit changed();
        }
    });
}
void MyCardService::restoreSession() {
#ifdef Q_OS_WIN
    if(sessionFile_.isEmpty())return;
    QFile file(sessionFile_);if(!file.open(QIODevice::ReadOnly) || file.size()>65536)return;
    auto bytes=file.readAll();DATA_BLOB input{DWORD(bytes.size()),reinterpret_cast<BYTE*>(bytes.data())},output{};
    if(!CryptUnprotectData(&input,nullptr,nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&output))return;
    const auto saved=QJsonDocument::fromJson(QByteArray(reinterpret_cast<const char*>(output.pbData),int(output.cbData))).object();
    SecureZeroMemory(output.pbData,output.cbData);LocalFree(output.pbData);
    if(saved["endpoint"].toString()!=endpoint_.toString() || saved["version"].toInt()!=1)return;
    if(saved["token"].toString().isEmpty() || saved["username"].toString().isEmpty())return;
    token_=saved["token"].toString();username_=saved["username"].toString();
    // 匹配前仍由 authenticate 向服务器验证，离线启动不会误删登录凭据。
#endif
}
bool MyCardService::saveSession() const {
    if(sessionFile_.isEmpty())return true;
#ifdef Q_OS_WIN
    auto bytes=QJsonDocument(QJsonObject{{"version",1},{"endpoint",endpoint_.toString()},{"username",username_},{"token",token_}}).toJson(QJsonDocument::Compact);
    DATA_BLOB input{DWORD(bytes.size()),reinterpret_cast<BYTE*>(bytes.data())},output{};
    const bool encrypted=CryptProtectData(&input,L"SideraYGO MyCard",nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&output);
    SecureZeroMemory(bytes.data(),size_t(bytes.size()));
    if(!encrypted)return false;
    bool saved=false;
    if(QDir().mkpath(QFileInfo(sessionFile_).absolutePath())) {
        QSaveFile file(sessionFile_);
        saved=file.open(QIODevice::WriteOnly) && file.write(reinterpret_cast<const char*>(output.pbData),output.cbData)==output.cbData && file.commit();
    }
    LocalFree(output.pbData);return saved;
#else
    return false;
#endif
}
void MyCardService::clearSavedSession(){if(!sessionFile_.isEmpty())QFile::remove(sessionFile_);}
void MyCardService::fail(const QString& error){busy_=matching_=false;error_=error;status_.clear();emit changed();}
void MyCardService::request(const QString& path,const QByteArray& body,const QByteArray& auth,bool post,std::function<void(const QJsonObject&)> done,bool longPoll) {
    QNetworkRequest req(endpoint_.resolved(QUrl(path)));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    req.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");
    if(!auth.isEmpty())req.setRawHeader("Authorization",auth);
    req.setTransferTimeout(longPoll?0:15000);
    auto* reply=post?network_.post(req,body):network_.get(req);reply_=reply;const int ticket=generation_;
    connect(reply,&QNetworkReply::readyRead,this,[reply]{if(reply->bytesAvailable()>1024*1024)reply->abort();});
    connect(reply,&QNetworkReply::finished,this,[this,reply,ticket,done,path]{
        reply->deleteLater();if(ticket!=generation_)return;reply_=nullptr;
        const int code=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if(code!=200 || reply->error()!=QNetworkReply::NoError) {
            // 仅记录端点路径和错误编号，不记录请求体、认证头或服务器返回的账号数据。
            qWarning()<<"MyCard request failed"<<reply->url().path()<<"http"<<code<<"network"<<int(reply->error());
            if(code==400 && path=="accounts/signin") {
                // 官方用 400 同时表示账号不存在和密码错误；只翻译已确认的错误代码，不输出响应原文。
                const auto reason=QJsonDocument::fromJson(reply->readAll()).object()["message"].toString();
                if(reason=="i_user_unexists")fail(QStringLiteral("未找到此账号，请检查用户名或邮箱"));
                else if(reason=="i_password_error")fail(QStringLiteral("密码不正确，请检查后重试"));
                else fail(QStringLiteral("登录请求被服务器拒绝（400），请重试"));
                return;
            }
            if(code==401 || code==403){token_.clear();username_.clear();secret_.clear();clearSavedSession();clearHistory();}
            fail(code==409?QStringLiteral("账号已在其他客户端匹配，请先退出那边的匹配"):
                 code==401 || code==403?QStringLiteral("登录失效或账号密码不正确，请重新登录"):
                 code?QStringLiteral("MyCard 请求失败（%1），请稍后重试").arg(code):transportError(reply->error()));return;
        }
        const auto document=QJsonDocument::fromJson(reply->readAll());
        if(!document.isObject()){fail(QStringLiteral("MyCard 返回的数据格式不正确"));return;}
        done(document.object());
    });
}
void MyCardService::authenticate(std::function<void()> done) {
    request("accounts/authUser",{},"Bearer "+token_.toUtf8(),false,[this,done](const QJsonObject& user){
        const auto name=user["username"].toString();const auto value=user["u16Secret"];
        const double secret=value.toDouble(-1);
        if(name.isEmpty() || !value.isDouble() || secret<0 || secret>9007199254740991.0 || std::floor(secret)!=secret) {
            token_.clear();username_.clear();clearSavedSession();fail(QStringLiteral("MyCard 未返回有效的对战身份"));return;
        }
        username_=name;secret_=QString::number(qulonglong(secret));done();
    });
}
void MyCardService::login(const QString& account,const QString& password) {
    if(busy_ || joining_ || account.trimmed().isEmpty() || password.isEmpty())return;
    clearHistory();
    ++generation_;busy_=true;error_.clear();status_=QStringLiteral("正在登录…");emit changed();
    request("accounts/signin",QJsonDocument(QJsonObject{{"account",account.trimmed()},{"password",password}}).toJson(QJsonDocument::Compact),{},true,[this](const QJsonObject& result){
        token_=result["token"].toString();
        if(token_.isEmpty()){fail(QStringLiteral("此账号需要额外验证，暂时无法完成客户端登录"));return;}
        authenticate([this]{busy_=false;status_=saveSession()?QStringLiteral("已登录"):QStringLiteral("已登录，但本机无法保存登录状态");emit changed();});
    });
}
bool MyCardService::match(const QVariantMap& data) {
    if(!loggedIn() || busy_ || joining_ || session_.active())return false;
    DeckList deck;QString error;
    if(!DeckList::fromData(data,deck,error) || !(error=deck.validate()).isEmpty() || deck.zones[0].size()<40){fail(QStringLiteral("竞技匹配需要有效的 40–60 张主卡组"));return false;}
    deck_=data;++generation_;busy_=matching_=true;error_.clear();status_=QStringLiteral("正在匹配对手…");emit changed();
    authenticate([this]{
        const auto auth="Basic "+(username_+":"+secret_).toUtf8().toBase64();
        request("ygopro/match?arena=athletic&locale=zh-CN","null",auth,true,[this](const QJsonObject& result){
            const auto address=result["address"].toString(),password=result["password"].toString();const int port=result["port"].toInt();
            if(address.isEmpty() || port<1 || port>65535 || password.isEmpty()){fail(QStringLiteral("匹配成功，但房间信息不完整"));return;}
            busy_=matching_=false;status_=QStringLiteral("正在进入竞技房间…");joining_=true;
            if(!session_.join(address,port,username_,password)){joining_=false;fail(QStringLiteral("无法进入竞技房间"));}
            emit changed();
        },true);
    });return true;
}
void MyCardService::cancel(){++generation_;if(reply_){reply_->abort();reply_=nullptr;}busy_=matching_=false;deck_.clear();status_=QStringLiteral("已取消");emit changed();}
void MyCardService::logout(){if(joining_)return;cancel();token_.clear();username_.clear();secret_.clear();clearSavedSession();status_.clear();error_.clear();clearHistory();emit changed();}

void MyCardService::clearHistory() {
    ++historyGeneration_;
    if(historyReply_){historyReply_->abort();historyReply_=nullptr;}
    history_.clear();historyError_.clear();historyLoading_=false;historyHasMore_=false;historyRequested_=0;emit historyChanged();
}
void MyCardService::refreshHistory() {
    clearHistory();
    if(loggedIn())loadHistory(10);
}
void MyCardService::loadMoreHistory() {
    if(loggedIn() && !historyLoading_ && historyHasMore_)loadHistory(historyRequested_+10);
}
void MyCardService::loadHistory(int limit) {
    const auto name=username_;const int ticket=historyGeneration_;
    auto url=endpoint_.resolved(QUrl("ygopro/arena/history"));
    // 官方 page_num 是从最新一场起的数量；扩大前缀后替换列表，避免将前一批重复追加。
    QUrlQuery query;query.addQueryItem("username",name);query.addQueryItem("type","1");query.addQueryItem("page_num",QString::number(limit));url.setQuery(query);
    QNetworkRequest req(url);req.setTransferTimeout(15000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    // 历史记录是公开接口；单独请求，不携带登录凭据，也不改变匹配状态。
    auto* reply=network_.get(req);historyReply_=reply;historyLoading_=true;historyError_.clear();emit historyChanged();
    connect(reply,&QNetworkReply::readyRead,this,[reply]{if(reply->bytesAvailable()>1024*1024)reply->abort();});
    connect(reply,&QNetworkReply::finished,this,[this,reply,ticket,name,limit]{
        reply->deleteLater();if(ticket!=historyGeneration_ || name!=username_)return;
        historyReply_=nullptr;historyLoading_=false;
        const auto document=QJsonDocument::fromJson(reply->readAll());
        if(reply->error()!=QNetworkReply::NoError || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=200)
            historyError_=QStringLiteral("对局记录暂时无法加载，请重试");
        else if(!document.isObject() || !document.object()["data"].isArray())
            historyError_=QStringLiteral("对局记录格式不正确，请稍后重试");
        else {
            QVariantList loaded;QSet<QString> seen;
            const auto records=document.object()["data"].toArray();
            for(const auto& value:records) {
                const auto row=value.toObject();const auto a=row["usernamea"].toString(),b=row["usernameb"].toString();
                if(row["type"].toString()!="athletic" || (name!=a && name!=b))continue;
                const QString side=name==a?"a":"b",opponent=name==a?b:a;
                const auto at=QDateTime::fromString(row["start_time"].toString(),Qt::ISODate);
                const auto winner=row["winner"].toString();
                const auto after=row["pt"+side],before=row["pt"+side+"_ex"];
                const bool hasDelta=after.isDouble() && before.isDouble() && std::isfinite(after.toDouble()) && std::isfinite(before.toDouble());
                const QString result=winner==name?QStringLiteral("胜利"):winner==opponent?QStringLiteral("败北"):
                    row["userscorea"].isDouble() && row["userscoreb"].isDouble() && row["userscorea"]==row["userscoreb"]?QStringLiteral("平局"):QStringLiteral("未知");
                if(opponent.isEmpty() || !at.isValid())continue;
                const auto identity=QStringList{a,b,row["start_time"].toString(),row["end_time"].toString()}.join(QChar(0));
                if(seen.contains(identity))continue;seen.insert(identity);
                loaded.append(QVariantMap{{"time",at.toLocalTime().toString("yyyy-MM-dd HH:mm")},{"timestamp",at.toMSecsSinceEpoch()},
                    {"opponent",opponent},{"result",result},{"hasDelta",hasDelta},{"delta",hasDelta?after.toDouble()-before.toDouble():0.0}});
            }
            std::stable_sort(loaded.begin(),loaded.end(),[](const QVariant& a,const QVariant& b){return a.toMap()["timestamp"].toLongLong()>b.toMap()["timestamp"].toLongLong();});
            if(loaded.isEmpty() && !records.isEmpty())historyError_=QStringLiteral("对局记录格式不正确，请稍后重试");
            else {
                history_=loaded.mid(0,limit);historyRequested_=limit;
                const auto total=document.object()["total"];
                historyHasMore_=total.isDouble()?total.toDouble()>limit:records.size()>=limit;
            }
        }
        emit historyChanged();
    });
}
}
