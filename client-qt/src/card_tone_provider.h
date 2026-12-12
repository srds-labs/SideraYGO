#pragma once

#include <QImageReader>
#include <QQuickImageProvider>
#include <QUrl>

namespace sidera {

// 在 Image 解码尺寸上调色，再由场景图做与普通卡面相同的缩放、透视和纹理缓存。
class CardToneProvider final : public QQuickImageProvider {
public:
    CardToneProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override {
        const auto separator = id.indexOf('/');
        if (separator <= 0) return {};
        const auto tone = id.left(separator);
        const bool powerCut = tone == "power";
        bool valid = false;
        const int saturation = tone.toInt(&valid);
        if (!powerCut && (!valid || saturation < 0 || saturation > 100)) return {};
        const QUrl source(QUrl::fromPercentEncoding(id.mid(separator+1).toUtf8()));
        if (!source.isLocalFile()) return {};
        QImageReader reader(source.toLocalFile());
        const auto original = reader.size();
        if (size) *size = original;
        if (original.isValid() && requestedSize.isValid())
            reader.setScaledSize(original.scaled(requestedSize, Qt::KeepAspectRatio));
        auto image = reader.read().convertToFormat(QImage::Format_ARGB32);
        // 场上按指定百分比保留色度。中央断电动画沿用原来的亮度与纯灰终帧。
        for (int y = 0; y < image.height(); ++y) {
            auto* row = reinterpret_cast<QRgb*>(image.scanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                const QRgb pixel = row[x];
                const int r = qRed(pixel), g = qGreen(pixel), b = qBlue(pixel);
                if (powerCut) {
                    const int gray = (24*r + 49*g + 9*b)/100;
                    row[x] = qRgba(gray, gray, gray, qAlpha(pixel));
                } else {
                    const int base = (21*r + 72*g + 7*b) * (100 - saturation);
                    const auto mix = [=](int channel) { return (base + 100*saturation*channel + 5000)/10000; };
                    row[x] = qRgba(mix(r), mix(g), mix(b), qAlpha(pixel));
                }
            }
        }
        return image;
    }
};

}
