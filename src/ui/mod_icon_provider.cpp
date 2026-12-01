#include "ui/mod_icon_provider.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <QByteArray>
#include <QThreadPool>

#ifdef _WIN32
#include <windows.h>
#include <objbase.h>
#include <wincodec.h>
#endif

#include <filesystem>

namespace blaze::ui {

namespace {

#ifdef _WIN32
// Decode WebP (or any WIC-supported image format on Windows 10/11) into QImage RGBA8888
QImage DecodeViaWindowsWic(const std::filesystem::path& file_path) {
    QImage result;
    HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool must_uninit = (co_hr == S_OK || co_hr == S_FALSE);

    IWICImagingFactory* factory = nullptr;
    HRESULT hr = CoCreateInstance(
        CLSID_WICImagingFactory,
        nullptr,
        CLSCTX_INPROC_SERVER,
        IID_IWICImagingFactory,
        reinterpret_cast<void**>(&factory));
    if (SUCCEEDED(hr) && factory) {
        IWICBitmapDecoder* decoder = nullptr;
        hr = factory->CreateDecoderFromFilename(
            file_path.wstring().c_str(),
            nullptr,
            GENERIC_READ,
            WICDecodeMetadataCacheOnDemand,
            &decoder);
        if (SUCCEEDED(hr) && decoder) {
            IWICBitmapFrameDecode* frame = nullptr;
            if (SUCCEEDED(decoder->GetFrame(0, &frame)) && frame) {
                IWICFormatConverter* converter = nullptr;
                if (SUCCEEDED(factory->CreateFormatConverter(&converter)) && converter) {
                    if (SUCCEEDED(converter->Initialize(
                            frame,
                            GUID_WICPixelFormat32bppRGBA,
                            WICBitmapDitherTypeNone,
                            nullptr,
                            0.0,
                            WICBitmapPaletteTypeCustom))) {
                        UINT w = 0, h = 0;
                        converter->GetSize(&w, &h);
                        if (w > 0 && h > 0 && w <= 4096 && h <= 4096) {
                            QImage img(static_cast<int>(w), static_cast<int>(h), QImage::Format_RGBA8888);
                            UINT stride = static_cast<UINT>(img.bytesPerLine());
                            UINT buf_size = stride * h;
                            if (SUCCEEDED(converter->CopyPixels(nullptr, stride, buf_size, img.bits()))) {
                                result = std::move(img);
                            }
                        }
                    }
                    converter->Release();
                }
                frame->Release();
            }
            decoder->Release();
        }
        factory->Release();
    }

    if (must_uninit) CoUninitialize();
    return result;
}
#endif

class ModIconResponse : public QQuickImageResponse, public QRunnable {
public:
    ModIconResponse(const QString& encoded_id, const QSize& req_size)
        : encoded_id_(encoded_id), req_size_(req_size) {
        setAutoDelete(false);
    }

    QQuickTextureFactory* textureFactory() const override {
        return QQuickTextureFactory::textureFactoryForImage(image_);
    }

    void run() override {
        QString raw_id = encoded_id_;
        bool high_res = false;
        if (raw_id.startsWith(QStringLiteral("full/"))) {
            high_res = true;
            raw_id = raw_id.mid(5);
        }
        QByteArray raw_bytes = QByteArray::fromBase64(raw_id.toUtf8(), QByteArray::Base64UrlEncoding);
        std::string url(raw_bytes.constData(), static_cast<size_t>(raw_bytes.size()));

        if (!url.empty() && (url.rfind("http://", 0) == 0 || url.rfind("https://", 0) == 0)) {
            auto cache_dir = paths::DataDir() / "cache" / (high_res ? "gallery_imgs" : "mod_icons");
            std::error_code ec;
            std::filesystem::create_directories(cache_dir, ec);

            std::string hash = crypto::Sha1Hex(url);
            auto cached_png = cache_dir / (hash + ".png");
            auto cached_raw = cache_dir / (hash + ".bin");

            QImage loaded;
            if (std::filesystem::exists(cached_png, ec)) {
                loaded.load(QString::fromStdString(cached_png.string()));
            }

            if (loaded.isNull()) {
                if (!std::filesystem::exists(cached_raw, ec)) {
                    std::string dl_err;
                    http::Client::DownloadFile(url, cached_raw, dl_err);
                }
                if (std::filesystem::exists(cached_raw, ec)) {
                    loaded.load(QString::fromStdString(cached_raw.string()));
#ifdef _WIN32
                    if (loaded.isNull()) {
                        loaded = DecodeViaWindowsWic(cached_raw);
                    }
#endif
                    if (!loaded.isNull()) {
                        const int max_dim = high_res ? 1600 : 128;
                        if (loaded.width() > max_dim || loaded.height() > max_dim) {
                            loaded = loaded.scaled(max_dim, max_dim, Qt::KeepAspectRatio, Qt::SmoothTransformation);
                        }
                        loaded.save(QString::fromStdString(cached_png.string()), "PNG");
                        std::filesystem::remove(cached_raw, ec);
                    }
                }
            }

            if (!loaded.isNull()) {
                if (req_size_.width() > 0 && req_size_.height() > 0) {
                    if (loaded.width() > req_size_.width() || loaded.height() > req_size_.height()) {
                        image_ = loaded.scaled(req_size_, Qt::KeepAspectRatio, Qt::SmoothTransformation);
                    } else {
                        image_ = std::move(loaded);
                    }
                } else if (req_size_.width() > 0 && loaded.width() > req_size_.width()) {
                    image_ = loaded.scaledToWidth(req_size_.width(), Qt::SmoothTransformation);
                } else if (req_size_.height() > 0 && loaded.height() > req_size_.height()) {
                    image_ = loaded.scaledToHeight(req_size_.height(), Qt::SmoothTransformation);
                } else {
                    image_ = std::move(loaded);
                }
            }
        }

        emit finished();
    }

private:
    QString encoded_id_;
    QSize req_size_;
    QImage image_;
};

} // namespace

QQuickImageResponse* ModIconProvider::requestImageResponse(const QString& id, const QSize& requested_size) {
    auto* resp = new ModIconResponse(id, requested_size);
    QThreadPool::globalInstance()->start(resp);
    return resp;
}

} // namespace blaze::ui
