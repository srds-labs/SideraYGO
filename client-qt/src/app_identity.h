#pragma once
#include <QString>
class QSettings;
namespace sidera {
// 只复制旧设置和不透明的 DPAPI 密文；成功后记录迁移标记，退出登录后不重复导入。
bool migrateLegacyProfile(QSettings& previous, QSettings& current,
                          const QString& previousDirectory, const QString& currentDirectory);
void initializeIdentity();
}
