#pragma once

#include <QImageReader>
#include <QPainter>
#include <QQuickImageProvider>
#include <QUrl>
#include <QUrlQuery>
#include <algorithm>
#include <cmath>

namespace sidera {

// 按固定尺寸生成可由 Qt Quick 缓存的卡背、无效卡面和断电灰阶终帧。
class CardToneProvider final : public QQuickImageProvider {
public:
    CardToneProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override {
        const auto split = id.indexOf('/');
        if (split < 0) return {};
        const auto mode = id.left(split);
        if(mode=="glints") {
            bool ok=false;
            const int angle=id.mid(split+1).toInt(&ok);
            if(!ok || angle < -73 || angle > 74)return {};
            auto image=glints(angle);
            if(size)*size=image.size();
            return image;
        }
        const QUrl source(QUrl::fromPercentEncoding(id.mid(split + 1).toUtf8()));
        if (mode == "back" || mode == "cover" || mode == "back-edit") {
            auto image = readBackSource(source);
            if (!image.isNull() && mode != "back-edit") image = cropBack(image, source);
            if (size) *size = image.size();
            if (!image.isNull() && mode == "cover") applyCoverMask(image);
            return image;
        }
        if (mode != "power" && mode != "negated") return {};
        if (!source.isLocalFile()) return {};
        QImageReader reader(source.toLocalFile());
        const auto original = reader.size();
        if (size) *size = original;
        if (original.isValid() && requestedSize.isValid())
            reader.setScaledSize(original.scaled(requestedSize, Qt::KeepAspectRatio));
        auto image = reader.read().convertToFormat(QImage::Format_ARGB32);
        if (mode == "negated") {
            applyNegation(image);
            return image;
        }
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

private:
    // 与 175 × 252 的飞牌内框对应，按原画布尺寸抗锯齿。所有卡共用同一组接光角。
    static QImage glints(int angle) {
        QImage image(angle==74 ? QSize(1,1) : QSize(175,252),QImage::Format_ARGB32_Premultiplied);
        image.fill(QColor(210,222,255,9));
        if(angle==74)return image;
        // 前两列为 416 × 596 设计稿上的星点位置，第三列是接光角，单位为百分之一弧度。
        static constexpr int stars[][3]={
            {370,263,38}, {13,337,2}, {353,172,-18}, {273,483,-27},
            {143,467,-49}, {363,311,38}, {95,423,-19}, {182,481,-25},
            {359,122,49}, {343,226,-25}, {70,427,36}, {343,193,0},
            {36,242,-48}, {368,253,16}, {258,71,-16}, {210,498,-46},
            {299,72,-5}, {72,140,0}, {308,424,19}, {112,442,26},
            {87,388,-21}, {366,208,26}, {336,248,13}, {301,79,9}
        };
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setPen(Qt::NoPen);
        const double r=image.width()/200.0;
        for(const auto& [u,v,tilt]:stars) {
            const double delta=(angle-tilt)/12.0;
            if(std::abs(delta)>2)continue;
            const double light=std::exp(-delta*delta);
            const QPointF pos(u*image.width()/416.0,v*image.height()/596.0);
            auto outer=u<208 ? QColor(167,230,255) : QColor(228,211,255);
            outer.setAlphaF(0.17*light);
            painter.setBrush(outer);
            painter.drawEllipse(pos,2.5*r,2.5*r);
            painter.setBrush(QColor(242,250,255,qRound(255*0.84*light)));
            painter.drawEllipse(pos,r,r);
        }
        return image;
    }

    static void applyNegation(QImage& image) {
        // 以卡宽为单位，四边等宽。冷灰中心保留明暗，暗色卡框的窄边稍亮。
        const int w = image.width(), h = image.height();
        for (int y = 0; y < h; ++y) {
            auto* row = reinterpret_cast<QRgb*>(image.scanLine(y));
            const int vertical = std::min(y, h - 1 - y);
            for (int x = 0; x < w; ++x) {
                const QRgb p = row[x];
                const double luma = (0.27*qRed(p) + 0.61*qGreen(p) + 0.12*qBlue(p)) / 255;
                const double t = std::clamp(1.08*luma - 0.04, 0.0, 1.0);
                const double d = (std::min({x, w - 1 - x, vertical}) + 0.5) / w;
                const double red = d < 0.17 ? std::min(1.0, 1.48*std::pow(1 - d/0.17, 2.1)) : 0;
                const double rim = (1.06 - 0.46*t) * std::max(0.0, 1 - std::abs(d - 0.025)/0.012);
                const auto channel = [red, rim](double center, double edge, double highlight) {
                    return std::clamp(qRound(center + red*(edge - center) + rim*highlight), 0, 255);
                };
                row[x] = qRgba(channel(13 + 200*t, 124 + 90*t, 61),
                               channel(20 + 199*t, 24 + 60*t, 68),
                               channel(31 + 196*t, 42 + 53*t, 62), qAlpha(p));
            }
        }
    }

    static QImage readBackSource(const QUrl& source) {
        QString path;
        if (source.scheme() == "qrc") path = ":" + source.path();
        else if (source.isLocalFile()) path = source.toLocalFile();
        else return {};
        QImageReader reader(path);
        const auto format = reader.format();
        if (format != "jpeg" && format != "png") return {};
        const auto original = reader.size();
        if (original.isEmpty()) return {};
        reader.setAutoTransform(true);
        // 取景与生成卡背按相同的方向和尺寸解码，给放大取景保留细节。
        if (original.width() > 2048 || original.height() > 2048)
            reader.setScaledSize(original.scaled(2048, 2048, Qt::KeepAspectRatio).expandedTo(QSize(1, 1)));
        return reader.read();
    }

    static QImage cropBack(const QImage& sourceImage, const QUrl& source) {
        const QSize target(354, 508);
        double zoom = 1, x = 0.5, y = 0.5;
        const auto crop = QUrlQuery(source).queryItemValue("crop").split(',');
        if (crop.size() == 3) {
            const double z = crop[0].toDouble(), u = crop[1].toDouble(), v = crop[2].toDouble();
            if (z >= 1 && z <= 4 && u >= 0 && u <= 1 && v >= 0 && v <= 1) {
                zoom = z;
                x = u;
                y = v;
            }
        }
        // 完整卡背与已知盖卡共用同一裁切。透明图片先铺深色底，避免透出下面的牌。
        QImage back(target, QImage::Format_ARGB32);
        back.fill(QColor("#070e22"));
        QPainter painter(&back);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        // x、y 是超出取景框部分的分配比例，和编辑窗口的尺寸无关。
        const QSizeF scaled = QSizeF(sourceImage.size()).scaled(target, Qt::KeepAspectRatioByExpanding) * zoom;
        const QPointF offset((target.width() - scaled.width()) * x, (target.height() - scaled.height()) * y);
        painter.drawImage(QRectF(offset, scaled), sourceImage);
        painter.end();
        return back;
    }

    static void applyCoverMask(QImage& image) {
        // 只调整卡背透明度，底色由原卡面提供。
        const auto fade = [](double start, double end, double position) {
            const double t = std::clamp((position - start) / (end - start), 0.0, 1.0);
            return t*t*(3 - 2*t);
        };
        constexpr double frameTexture = 0.29, artTexture = 0.08;
        for (int y = 0; y < image.height(); ++y) {
            const double v = (y + 0.5) / image.height();
            // 所有已知里侧卡共用同一张遮罩，两端以卡背为主，向插画渐隐。
            const double vertical = fade(0.075, 0.265, v) * fade(0.125, 0.395, 1 - v);
            const double artBand = fade(0.11, 0.245, v) * fade(0.23, 0.39, 1 - v);
            auto* row = reinterpret_cast<QRgb*>(image.scanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                const double u = (x + 0.5) / image.width();
                const double edge = std::min(u, 1 - u);
                // 插画主体少叠纹理，四周和上下文字区保留更多卡背线条。
                const double focus = artBand * (0.52 + 0.48 * fade(0.04, 0.28, edge));
                const double texture = frameTexture + (artTexture - frameTexture) * focus;
                const double horizontal = fade(0.070, 0.235, edge);
                const double opacity = 1 - (1 - texture) * vertical * horizontal;
                const QRgb p = row[x];
                row[x] = qRgba(qRed(p), qGreen(p), qBlue(p), qRound(qAlpha(p) * opacity));
            }
        }
    }
};

}
