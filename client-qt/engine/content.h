#pragma once
#include <QString>
namespace sidera::engine {
void loadContent(const QString& root);
QString contentError();
void replay(const QString& file, const QString& output);
void practice(const QString& file, const QString& output);
void practiceStream(const QString& file, const QString& output);
}
