#pragma once

#include <QImageReader>
#include <QQuickImageProvider>
#include <QUrl>

namespace sidera {

// 只为中央大卡的断电动效生成灰阶终帧。
class CardToneProvider final : public QQuickImageProvider {
public:
    CardToneProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override {
        const auto prefix = QStringLiteral("power/");
        if (!id.startsWith(prefix)) return {};
        const QUrl source(QUrl::fromPercentEncoding(id.mid(prefix.size()).toUtf8()));
        if (!source.isLocalFile()) return {};
        QImageReader reader(source.toLocalFile());
        const auto original = reader.size();
        if (size) *size = original;
        if (original.isValid() && requestedSize.isValid())
            reader.setScaledSize(original.scaled(requestedSize, Qt::KeepAspectRatio));
        auto image = reader.read().convertToFormat(QImage::Format_ARGB32);
        for (int y = 0; y < image.height(); ++y) {
            auto* row = reinterpret_cast<QRgb*>(image.scanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                const QRgb pixel = row[x];
                const int r = qRed(pixel), g = qGreen(pixel), b = qBlue(pixel);
                const int gray = (24*r + 49*g + 9*b)/100;
                row[x] = qRgba(gray, gray, gray, qAlpha(pixel));
            }
        }
        return image;
    }
};

}
