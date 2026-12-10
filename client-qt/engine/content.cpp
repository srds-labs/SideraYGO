#include "config.h"
#include "data_manager.h"
#include "content.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QRegularExpression>
#include <stdexcept>
namespace {
QString contentRoot, failure;
bool preferExpansion=false;
QHash<QString,QByteArray> scripts;
}
namespace ygo {
DataManager dataManager;
DataManager::DataManager() = default;
bool DataManager::LoadDB(const wchar_t* path) {
    auto db=QSqlDatabase::addDatabase("QSQLITE","engine-content");
    db.setConnectOptions("QSQLITE_OPEN_READONLY");db.setDatabaseName(QString::fromWCharArray(path));
    if(!db.open())return false;
    QSqlQuery query(db);
    if(!query.exec("SELECT id,ot,alias,setcode,type,atk,def,level,race,attribute,category FROM datas"))return false;
    while(query.next()) {
        CardDataC c{};c.code=query.value(0).toUInt();c.ot=query.value(1).toUInt();c.alias=query.value(2).toUInt();
        auto packed=query.value(3).toULongLong();
        for(int i=0;i<4;++i)c.setcode[i]=uint16_t(packed>>(i*16));
        if(c.code==8512558 || c.code==55088578) {const uint16_t set[]={0x8f,0x54,0x59,0x82,0x13a};std::copy(std::begin(set),std::end(set),c.setcode);}
        c.type=query.value(4).toUInt();c.attack=query.value(5).toInt();c.defense=query.value(6).toInt();
        if(c.type & TYPE_LINK){c.link_marker=c.defense;c.defense=0;}
        auto level=query.value(7).toUInt();c.level=level&255;c.lscale=(level>>24)&255;c.rscale=(level>>16)&255;
        c.race=query.value(8).toUInt();c.attribute=query.value(9).toUInt();c.category=query.value(10).toUInt();
        _datas[c.code]=c;
    }
    query.finish();db.close();return true;
}
uint32_t DataManager::CardReader(uint32_t code,card_data* output) {
    const auto it=dataManager.GetDataTable().find(code);
    if(it==dataManager.GetDataTable().end()){*output={};failure=QStringLiteral("卡库缺少卡片 %1").arg(code);return 0;}
    *output=it->second;PrepareCardDataForCore(*output);return 0;
}
unsigned char* DataManager::ScriptReaderEx(const char* name,int* size) {
    *size=0;QString relative=QDir::cleanPath(QString::fromUtf8(name));
    if(QDir::isAbsolutePath(relative) || relative.startsWith("../")){failure=QStringLiteral("脚本路径无效");return nullptr;}
    if(!scripts.contains(relative)) {
        const QStringList candidates=preferExpansion ? QStringList{"expansions/"+relative,relative} : QStringList{relative,"expansions/"+relative};
        QByteArray bytes;bool found=false;
        for(const auto& candidate:candidates) {
            QFile f(QDir(contentRoot).filePath(candidate));if(!f.exists())continue;
            const auto canonical=QFileInfo(f).canonicalFilePath();
            if(!canonical.startsWith(contentRoot+"/",Qt::CaseInsensitive) || !f.open(QIODevice::ReadOnly) || f.size()>0x100000) {failure=QStringLiteral("无法读取脚本 %1").arg(relative);return nullptr;}
            bytes=f.readAll();found=true;break;
        }
        if(!found) {
            const auto match=QRegularExpression("^script/c([0-9]+)\\.lua$").match(relative);
            const auto it=dataManager.GetDataTable().find(match.captured(1).toUInt());
            if(!match.hasMatch() || it==dataManager.GetDataTable().end() || !(it->second.type & (TYPE_NORMAL|TYPE_TOKEN)) || (it->second.type & (TYPE_EFFECT|TYPE_PENDULUM)))
                failure=QStringLiteral("缺少脚本 %1").arg(relative);
            return nullptr;
        }
        scripts.insert(relative,bytes);
    }
    auto& bytes=scripts[relative];*size=int(bytes.size());return reinterpret_cast<unsigned char*>(bytes.data());
}
}
namespace sidera::engine {
QString contentError(){return failure;}
void loadContent(const QString& root) {
    contentRoot=QFileInfo(root).canonicalFilePath();
    if(contentRoot.isEmpty())throw std::runtime_error("资源目录不存在");
    QDir dir(contentRoot), expansions(dir.filePath("expansions"));
    if(!expansions.entryList({"*.zip","*.ypk"},QDir::Files).isEmpty())throw std::runtime_error("请先解压扩展资源包，再使用本机引擎");
    QStringList paths{dir.filePath("cards.cdb")};
    for(const auto& file:expansions.entryList({"*.cdb"},QDir::Files,QDir::Name))paths.append(expansions.filePath(file));
    for(const auto& file:paths)if(!ygo::dataManager.LoadDB(file.toStdWString().c_str()))throw std::runtime_error("卡库读取失败");
    QFile config(dir.filePath("system.conf"));if(config.open(QIODevice::ReadOnly))preferExpansion=QRegularExpression("(?m)^prefer_expansion_script\\s*=\\s*1\\s*$").match(QString::fromUtf8(config.readAll())).hasMatch();
}
}
