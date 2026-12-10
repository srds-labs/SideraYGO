#pragma once
#include <QString>
class QSettings;
namespace sidera {
// 只复制旧设置和不透明的 DPAPI 密文；成功后记录迁移标记，退出登录后不重复导入。
bool migrateLegacyProfile(QSettings& previous, QSettings& current,
                          const QString& previousDirectory, const QString& currentDirectory);
// 优先继承中间品牌，保留退出登录状态；没有中间配置时才读取最早版本。
bool migratePreviousProfiles(QSettings& original, QSettings& intermediate, QSettings& current,
                             const QString& originalDirectory, const QString& intermediateDirectory,
                             const QString& currentDirectory);
void initializeIdentity();
}
