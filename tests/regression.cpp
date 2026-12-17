#include "auth/skin_cape_service.h"
#include "core/crypto.h"
#include "core/paths.h"
#include "core/file_batch.h"
#include "core/http_client.h"
#include "core/schematic_parser.h"
#include "core/schematic_resources.h"
#include "ui/schematic_block_models.h"
#include <QBuffer>
#include <miniz.h>
#include "instances/instance_manager.h"
#include "instances/snapshot_manager.h"
#include "servers/server_manager.h"

#include "core/scratchpad.h"
#include <QGuiApplication>
#include <QImage>
#include <QJSEngine>
#include <QTcpServer>
#include <QTcpSocket>
#include <fstream>
#include <future>
#include <iostream>
#include <stdexcept>

namespace fs = std::filesystem;
using namespace blaze;
using instances::SnapshotManager;
using servers::ServerManager;

#define CHECK(expr) do { if (!(expr)) throw std::runtime_error( \
    std::string("line ") + std::to_string(__LINE__) + " failed: " #expr); } while (false)

static void Write(const fs::path& file, const std::string& data) {
    fs::create_directories(file.parent_path());
    std::ofstream stream(file, std::ios::binary | std::ios::trunc);
    stream.write(data.data(), data.size());
    stream.close();
    CHECK(stream.good());
}

static std::string Read(const fs::path& file) {
    std::ifstream stream(file, std::ios::binary);
    CHECK(stream.good());
    return {std::istreambuf_iterator<char>(stream), {}};
}

static void Files(const fs::path& root) {
    Write(root / "a", "old");
    Write(root / "b", "new");
    fs::create_directory(root / "blocked");
    std::string error;
    {
        files::FileBatch batch(root);
        CHECK(batch.Stage(root / "b", root / "a", error));
        CHECK(batch.Stage(root / "b", root / "blocked", error));
        CHECK(!batch.Apply(error));
        CHECK(!error.empty());
    }
    CHECK(Read(root / "a") == "old");
    CHECK(fs::is_directory(root / "blocked"));
}

static void Snapshots(const fs::path& root) {
    for (const std::string mode : {"copy", "hardlink", "missing", "corrupt", "config", "manifest", "legacy"}) {
        const auto dir = root / mode;
        const auto jar = dir / "mods/test.jar";
        const auto config = dir / "config/test.json";
        Write(jar, "original");
        Write(config, "{}");
        instances::SnapshotMeta meta;
        instances::SnapshotRollbackResult result;
        std::string error;
        const bool backup = mode != "missing";
        CHECK(SnapshotManager::CreateSnapshot(dir, {}, "before", "manual", false, backup,
                                              mode, 10, "", meta, error));
        const auto store = SnapshotManager::SnapshotsRoot(dir);
        const auto cache = store / "jars" / (crypto::Sha1Hex("original") + ".jar");
        if (mode == "legacy") {
            fs::remove(cache);
            fs::create_hard_link(jar, cache);
            CHECK(SnapshotManager::CreateSnapshot(dir, {}, "reuse", "manual", false, true,
                                                  "copy", 10, "", meta, error));
            CHECK(fs::hard_link_count(cache) == 1);
        }
        Write(jar, "edited");
        Write(config, "changed");
        Write(dir / "mods/extra.jar", "extra");
        if (backup) CHECK(Read(cache) == "original");
        if (mode == "manifest") Write(store / meta.id / "manifest.json", R"({"mods":[],"files":[]})");
        if (mode == "missing") fs::remove(jar);
        if (mode == "corrupt") Write(cache, "bad");
        if (mode == "config") fs::remove(store / "blobs" / crypto::Sha1Hex("{}"));
        bool ok = SnapshotManager::RollbackSnapshot(dir, {}, meta.id, true, true, true,
                                                    backup, mode, "", 10, "", result, error);
        if (mode == "copy" || mode == "hardlink" || mode == "legacy") {
            if (!ok) std::cerr << error << '\n';
            CHECK(ok);
            CHECK(Read(jar) == "original");
            CHECK(Read(config) == "{}");
            CHECK(!fs::exists(dir / "mods/extra.jar"));
            Write(jar, "edited again");
            CHECK(Read(cache) == "original");
        } else {
            CHECK(!ok && !error.empty());
            CHECK(Read(dir / "mods/extra.jar") == "extra");
            CHECK(Read(config) == "changed");
            if (mode != "missing") CHECK(Read(jar) == "edited");
            CHECK(!fs::exists(store / ".checkout-journal.json"));
            CHECK(SnapshotManager::GetHeadSnapshotId(dir) == meta.id);
        }
    }
}

static void Server(const fs::path& root) {
    auto src = root / "client", dst = root / "server";
    Write(src / "mods/test.jar", "new");
    Write(dst / "mods/test.jar", "old");
    Write(dst / "mods/stale.jar", "keep");
    Write(src / "config/test", "settings");
    Write(dst / "config/test", "previous");
    std::string error;
    int mods, configs;
    CHECK(!ServerManager::SyncFilesFromInstance(src, dst, {"missing.jar"}, true, true, mods, configs, error));
    CHECK(!error.empty() && Read(dst / "mods/stale.jar") == "keep");
    CHECK(ServerManager::SyncFilesFromInstance(src, dst, {"test.jar"}, true, true, mods, configs, error));
    CHECK(mods == 1 && configs == 1 && Read(dst / "mods/test.jar") == "new");
    CHECK(Read(dst / "config/test") == "settings");
    CHECK(!fs::exists(dst / "mods/stale.jar"));
    Write(src / "mods/test.jar", "two");
    int removed, skipped;
    bool lookup;
    CHECK(ServerManager::SyncInstanceModsToServerIncremental(src, dst, "Fabric", {}, mods,
                                                            removed, skipped, lookup, error));
    CHECK(Read(dst / "mods/test.jar") == "two");
    CHECK(!ServerManager::ImportWorld(src, dst, "example", error));
    CHECK(!fs::exists(dst / "world"));
    Write(src / "saves/example/level.dat", "world data");
    Write(src / "saves/example/session.lock", "lock");
    CHECK(ServerManager::ImportWorld(src, dst, "example", error));
    CHECK(!fs::exists(dst / "world/session.lock"));
    Write(src / "saves/example/level.dat", "different");
    CHECK(!ServerManager::ImportWorld(src, dst, "example", error));
    CHECK(Read(dst / "world/level.dat") == "world data");
}

static void ResourcePacks(const fs::path& root) {
    const auto folder = root / "resourcepacks" / "Loose";
    const auto zip = root / "resourcepacks" / "HD.zip";
    Write(folder / "pack.mcmeta", R"({"pack":{"description":["\u00a7aTest ",{"text":"Pack","extra":[{"text":"!"}]}]}})");
    CHECK(core::SchematicResources::DescribePack(QString::fromStdWString(folder.wstring()))["description"] == "Test Pack!");
    Write(folder / "assets/minecraft/blockstates/stone.json", R"({"variants":{"":{"model":"demo:block/test"}}})");
    Write(folder / "assets/demo/models/block/test.json", R"({"textures":{"side":"demo:block/stone"},
        "elements":[{"from":[0,0,0],"to":[16,16,16],"faces":{"up":{"texture":"#side"}}}]})");
    auto png = [](int side, Qt::GlobalColor color) {
        QImage tile(side, side, QImage::Format_RGBA8888);
        tile.fill(color);
        QBuffer buf;
        CHECK(buf.open(QIODevice::WriteOnly) && tile.save(&buf, "PNG"));
        return buf.data();
    };
    constexpr auto name = "assets/demo/textures/block/stone.png";
    Write(folder / name, png(16, Qt::red).toStdString());
    Write(folder / "assets/demo/textures/block/wood.png", png(16, Qt::yellow).toStdString());
    auto blue = png(64, Qt::blue);
    mz_zip_archive archive{};
    CHECK(mz_zip_writer_init_heap(&archive, 0, 0));
    CHECK(mz_zip_writer_add_mem(&archive, "pack.mcmeta", "{}", 2, 0));
    CHECK(mz_zip_writer_add_mem(&archive, name, blue.data(), blue.size(), 6));
    CHECK(mz_zip_writer_add_mem(&archive, "pack.png", blue.data(), blue.size(), 6));
    void* data = nullptr;
    size_t size = 0;
    CHECK(mz_zip_writer_finalize_heap_archive(&archive, &data, &size));
    Write(zip, std::string(static_cast<char*>(data), size));
    mz_free(data);
    mz_zip_writer_end(&archive);
    const auto info = core::SchematicResources::DescribePack(QString::fromStdWString(zip.wstring()));
    CHECK(info["icon"].toString().startsWith("data:image/png;base64,"));
    const std::string options = R"(resourcePacks:["vanilla","file/Loose","file/missing.zip","file/HD.zip"])";
    Write(root / "options.txt", options);
    const auto packs = core::ResourcePacks::Scan(QString::fromStdWString(root.wstring()));
    CHECK(packs.installed.size() == 2);
    CHECK(packs.active == QStringList({"HD.zip", "Loose"}));
    core::SchematicResources sources;
    CHECK(sources.Add(QString::fromStdWString(zip.wstring()), true));
    CHECK(sources.Add(QString::fromStdWString(folder.wstring()), true));
    ui::schematic::BlockModels models(sources);
    core::SchematicBlockState state;
    state.name = "minecraft:stone";
    Write(folder / "assets/minecraft/items/stone.json", R"({"model":{"type":"minecraft:model","model":"demo:block/test"}})");
    Write(folder / "assets/demo/models/item/pane.json",
          R"({"parent":"minecraft:item/generated","textures":{"layer0":"demo:block/stone"}})");
    std::string sprite;
    CHECK(models.Inventory("demo:pane", &sprite).faces.empty() && sprite == "demo:@block/stone");
    const auto inventory = models.Inventory(state.name);
    CHECK(inventory.faces.size() == 1 && inventory.faces.front().texture == "demo:stone");
    const auto model = models.Resolve(state);
    CHECK(model.faces.size() == 1 && model.faces.front().texture == "demo:stone");
    const auto image = sources.Texture("demo:stone", 512);
    CHECK(image.width() == 64 && image.pixelColor(0, 0) == QColor(Qt::blue));
    CHECK(sources.Texture("demo:stone", 32).width() == 32);
    CHECK(sources.Texture("demo:wood", 512).pixelColor(0, 0) == QColor(Qt::yellow));
    QImage strip(16, 32, QImage::Format_RGBA8888);
    strip.fill(Qt::green);
    strip.setPixelColor(0, 16, Qt::red);
    QBuffer stripBytes;
    CHECK(stripBytes.open(QIODevice::WriteOnly) && strip.save(&stripBytes, "PNG"));
    Write(folder / "assets/demo/textures/item/tall.png", stripBytes.data().toStdString());
    CHECK(sources.Texture("demo:@item/tall", 16).size() == QSize(8, 16));
    QBuffer wideBytes;
    CHECK(wideBytes.open(QIODevice::WriteOnly) && strip.transformed(QTransform().rotate(90)).save(&wideBytes, "PNG"));
    Write(folder / "assets/demo/textures/item/wide.png", wideBytes.data().toStdString());
    CHECK(sources.Texture("demo:@item/wide", 64).size() == QSize(32, 16));
    Write(folder / "assets/demo/textures/block/light.png", stripBytes.data().toStdString());
    Write(folder / "assets/demo/textures/block/light.png.mcmeta",
          R"({"animation":{"frametime":2,"frames":[1,{"index":0,"time":3}]}})");
    core::TextureAnimation animation;
    CHECK(sources.Texture("demo:light", 64, &animation).pixelColor(0, 0) == QColor(Qt::red));
    CHECK(animation.FrameAt(0) == 1 && animation.FrameAt(1) == 1 && animation.FrameAt(2) == 0);
    CHECK(animation.FrameAt(4) == 0 && animation.FrameAt(5) == 1);
    CHECK(sources.Json("assets/../pack.mcmeta").isEmpty());
    CHECK(Read(root / "options.txt") == options);
}

static void Schematics(const fs::path& root) {
    ResourcePacks(root);
    auto parse = [&](std::string bytes) {
        std::string nbt;
        auto tag = [&](char type, std::string name) {
            nbt += type;
            nbt += '\0';
            nbt += static_cast<char>(name.size());
            nbt += name;
        };
        tag(10, "Schematic");
        for (const std::string name : {"Width", "Length", "Height"}) {
            tag(2, name);
            nbt += '\0';
            nbt += (name == "Width" ? 2 : 1);
        }
        tag(10, "Palette");
        tag(3, "minecraft:stone");
        nbt.append(5, '\0');
        tag(7, "BlockData");
        nbt.append(3, '\0');
        nbt += static_cast<char>(bytes.size());
        nbt += bytes;
        nbt += '\0';
        Write(root / "test.schem", nbt);
        return core::ParseSchematicFile(root / "test.schem");
    };
    auto valid = parse({0, 0});
    CHECK(valid.ok && valid.total_blocks == 2);
    CHECK(!parse({0}).ok);
    CHECK(!parse({0, 1}).ok);
    CHECK(!parse({0, 0, 0}).ok);
    CHECK(!parse({0, char(0x80)}).ok);
}

static void Downloads(const fs::path& root) {
    const auto file = root / "download.jar";
    Write(file, "original");
    auto request = [&](int length, const std::string& hash) {
        QTcpServer server;
        CHECK(server.listen(QHostAddress::LocalHost, 0));
        auto url = "http://127.0.0.1:" + std::to_string(server.serverPort()) + "/test";
        std::string error;
        auto result = std::async(std::launch::async, [&] {
            return http::Client::DownloadFile(url, file, error, nullptr, nullptr, {}, hash);
        });
        CHECK(server.waitForNewConnection(5000));
        auto socket = server.nextPendingConnection();
        CHECK(socket && (socket->bytesAvailable() || socket->waitForReadyRead(5000)));
        socket->readAll();
        socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: " +
                      QByteArray::number(length) + "\r\n\r\nnew");
        socket->disconnectFromHost();
        if (socket->state() != QAbstractSocket::UnconnectedState) socket->waitForDisconnected(5000);
        bool ok = result.get();
        CHECK(ok || !error.empty());
        return ok;
    };
    CHECK(!request(6, ""));
    CHECK(Read(file) == "original");
    CHECK(!request(3, crypto::Sha1Hex("wrong")));
    CHECK(Read(file) == "original");
    CHECK(request(3, crypto::Sha1Hex("new")));
    CHECK(Read(file) == "new");
}

static void Appearance(const fs::path& root) {
    using auth::MicrosoftAuth;
    using auth::SkinCapeService;
    CHECK(fs::equivalent(paths::DataDir().parent_path(), root));
    auto profile = MicrosoftAuth::CreateDevOfflineAccount("Test");
    const auto png = root / "skin.png";
    auth::WardrobeSkin skin;
    std::string error;
    Write(png, "invalid");
    CHECK(!SkinCapeService::AddLocalSkinToWardrobe(png, "Test", true, skin, error));
    QImage image(64, 64, QImage::Format_ARGB32);
    image.fill(Qt::blue);
    CHECK(image.save(QString::fromStdWString(png.wstring())));
    CHECK(SkinCapeService::AddLocalSkinToWardrobe(png, "Test", true, skin, error));
    auto library = SkinCapeService::LoadWardrobe();
    CHECK(library.size() == 1 && library.front().slim);
    CHECK(SkinCapeService::EquipSkinFromFile(skin.png_path, skin.slim, "", profile, error));
    CHECK(profile.skin_slim && Read(profile.cached_skin_path) == Read(png));
    CHECK(!SkinCapeService::EquipOwnedCape("cape", "", profile, error));

    // Simulate two immutable profile textures and a cape already in the cache.
    profile.is_microsoft = true;
    profile.capes = {{"one", "Test cape", "https://example.invalid/cape", "ACTIVE", ""}};
    profile.active_cape_id = "one";
    auto cape = paths::SkinsCacheDir() / "cape_one.png";
    Write(cape, Read(png));
    for (auto name : {"first", "second"}) {
        profile.skin_url = std::string("https://example.invalid/") + name;
        auto texture = paths::SkinsCacheDir() / ("skin_" + crypto::Sha1Hex(profile.skin_url) + ".png");
        Write(texture, Read(png));
        auto previous = profile.cached_skin_path;
        MicrosoftAuth::CacheAccountSkin(profile);
        CHECK(profile.cached_skin_path != previous && profile.cached_skin_path == texture.string());
        CHECK(profile.cached_cape_path == cape.string());
    }
    profile.skin_url.clear();
    MicrosoftAuth::CacheAccountSkin(profile);
    CHECK(profile.cached_skin_path.empty());
}

static void OverlaySettings() {
    instances::InstanceManager manager;
    auto& cfg = manager.Config();
    CHECK(cfg.on_launch_behavior == "stay" && cfg.pin_limit == 4 && cfg.pin_seconds == 5);
    cfg.SetLaunchBehavior("tray");
    cfg.SetPinDisplay("tiles", 7, 8);
    CHECK(cfg.pin_x == 1.0 && cfg.pin_y == 0.0 && cfg.pin_icon_size == 32);
    cfg.SetPinPosition(.125, .75);
    cfg.SetPinIconSize(48);
    manager.SaveConfig();

    instances::InstanceManager restored;
    restored.Load();
    auto& saved = restored.Config();
    CHECK(saved.on_launch_behavior == "tray" && saved.pin_layout == "tiles");
    CHECK(saved.pin_limit == 7 && saved.pin_seconds == 8);
    CHECK(saved.pin_x == .125 && saved.pin_y == .75 && saved.pin_icon_size == 48);
    saved.SetPinPosition(-.5, 2);
    saved.SetPinIconSize(1024);
    CHECK(saved.pin_x == 0 && saved.pin_y == 1 && saved.pin_icon_size == 64);
    saved.SetPinIconSize(0);
    CHECK(saved.pin_icon_size == 16);
    saved.SetPinDisplay("text", -1, 999);
    CHECK(saved.pin_layout == "text" && saved.pin_limit == 1 && saved.pin_seconds == 30);
    saved.SetPinDisplay("unknown", 99, 0);
    saved.SetLaunchBehavior("unknown");
    CHECK(saved.pin_layout == "labels" && saved.pin_limit == 12 && saved.pin_seconds == 2);
    CHECK(saved.on_launch_behavior == "stay");
}

static void Materials(const fs::path& root) {
    CHECK(fs::equivalent(paths::DataDir().parent_path(), root));
    const auto jar = paths::VersionsDir() / "fixture/fixture.jar";
    Write(jar / "assets/minecraft/lang/en_us.json", R"({
        "block.minecraft.stone":"Stone", "block.minecraft.stone_bricks":"Stone Bricks",
        "block.minecraft.oak_planks":"Oak Planks", "block.minecraft.cobblestone":"Cobblestone",
        "item.minecraft.stick":"Stick", "block.minecraft.chest":"Chest",
        "block.minecraft.copper_bulb":"Copper Bulb", "block.minecraft.air":"Air"
    })");
    Scratchpad pad(root / "pad");
    auto suggest = [&](const QString& text) { return pad.suggestions(text, text.size(), "fixture"); };
    auto first = [&](const QString& text) {
        auto choices = suggest(text);
        CHECK(!choices.isEmpty());
        return choices.first().toMap();
    };
    CHECK(first("stone")["blockId"] == "minecraft:stone");
    CHECK(first("stone block")["displayName"] == "Stone");
    CHECK(first("cobble")["displayName"] == "Cobblestone");
    CHECK(first("sticks x8")["count"] == 8);
    CHECK(first("12x oak_planks")["count"] == 12);
    CHECK(first("oak plnaks 12")["displayName"] == "Oak Planks");
    CHECK(first("stone bricks × 36")["count"] == 36);
    CHECK(first("stnoe")["confident"].toBool());
    CHECK(!first("sto")["confident"].toBool());
    CHECK(first("copper bul")["displayName"] == "Copper Bulb");
    CHECK(suggest("# Stone").isEmpty() && suggest("0 stone").isEmpty());
    CHECK(suggest("Gather stone tomorrow.").isEmpty());
    CHECK(suggest("~~~\nstone").isEmpty() && suggest("    stone").isEmpty());
    CHECK(pad.suggestions("stone", 3, "fixture").isEmpty());
    const auto text = QStringLiteral("# Base\n64 stones\n- [x] Oak Planks × 12\n~~~\nstone\n~~~\nA sentence about stone.");
    auto rows = pad.noteRows(text, "fixture");
    CHECK(rows.size() == 4 && rows[0].toMap().contains("html") && rows[3].toMap().contains("html"));
    auto stone = rows[1].toMap();
    CHECK(stone["count"] == 64 && stone["line"] == 1 && stone["icon"].toString().endsWith("/stone"));
    CHECK(rows[2].toMap()["checked"].toBool());
    CHECK(pad.saveNote("global", "note", text));
    pad.setPin("one", "note/global/note", stone, true);
    pad.setPin("one", "note/global/note", stone, true);
    CHECK(pad.pins().size() == 1);
    CHECK(pad.saveNote("global", "note", "Stone x32"));
    CHECK(pad.pins().size() == 1 && pad.pins()[0].toMap()["count"] == 32);
    CHECK(pad.saveNote("global", "note", "- [x] Stone x32"));
    CHECK(pad.pins().isEmpty());
    CHECK(pad.storeList("global", "house", "House", "Stacks", "Highest first", {stone}));
    const auto list = pad.lists("global").first().toMap()["id"].toString();
    pad.setPin("one", "list/global/" + list, stone, true);
    pad.setPin("two", "schematic/other", stone, true);
    CHECK(pad.checkItem("global", list, 0, true));
    CHECK(pad.pins().size() == 1 && pad.pins()[0].toMap()["instance"] == "two");
    pad.setPin("two", "schematic/other", stone, false);
    CHECK(pad.pins().isEmpty());
}

static void ScratchpadRegression(const fs::path& root) {
    const QString world = "world/vanilla/Base";
    const QString server = "server/play.example";
    const QString markdown = "# Base\n\n**Home** at ~ 68 ~\n\n- [x] Wood\n- [ ] Stone";
    {
        Scratchpad pad(root);
        CHECK(pad.saveNote(world, "note", markdown));
        CHECK(pad.saveNote("global", "note", "Shared"));
        CHECK(pad.saveNote(server, "note", "Server note"));
        CHECK(pad.plainText("**Coordinates** [Home](https://example.com)") == "Coordinates Home");
        CHECK(pad.preview("~~old~~\n\n|a|b|\n|-|-|\n|c|d|").contains("<table"));
        CHECK(!pad.preview("<span style=\"color:#f00\">abc</span>").contains("color:#ff0000"));
        QJSEngine js;
        auto script = QString::fromUtf8(Read(MATERIAL_SCRIPT)).section('\n', 1);
        auto result = js.evaluate(script + R"(
            var a = {blockId:'minecraft:dirt',displayName:'Dirt',count:1793,icon:'icon'};
            var b = {blockId:'minecraft:beacon',displayName:'Beacon',count:12,icon:'icon2'};
            [quantity(a,'Shulkers'), quantity(a,'Chests'), quantity(a,'Stacks'), quantity(a,'Exact'),
             sorted([a,b],'Lowest first')[0] === b, sorted([a,b],'Highest first')[0] === a,
             sorted([a,b],'Easy first')[0] === a, sorted([a,b],'Hard first')[0] === b,
             exportRows(sorted([a,b],'Hard first'),'Chests'), quantity(b, 'Chests'),
             line({displayName:'Dirt', quantity:'1 st + 2'}),
             quantity({blockId:'minecraft:oak_sign', count:33}, 'Stacks'),
             quantity({blockId:'minecraft:red_bed', count:55}, 'Chests'),
             storage([a,b], 'Chests'),
             storage([b, {blockId:'minecraft:shulker_box',count:2}], 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:6977}, 'Chests'),
             portions({blockId:'minecraft:stone',count:3456}, 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:3455}, 'Chests'),
             quantity({blockId:'minecraft:stone',count:4}, 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:1727}, 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:1728}, 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:1729}, 'Shulkers'),
             quantity({blockId:'minecraft:stone',count:3456}, 'Chests'),
             quantity({blockId:'minecraft:stone',count:64}, 'Stacks'),
             quantity({blockId:'minecraft:stone',count:63}, 'Stacks'),
             quantity({blockId:'minecraft:shulker_box',count:27}, 'Shulkers')]
        )");
        CHECK(!result.isError());
        CHECK(result.property(0).toString() == "1 sb + 1 slot + 1");
        CHECK(result.property(1).toString() == "28 slots + 1");
        CHECK(result.property(2).toString() == "28 st + 1");
        CHECK(result.property(3).toString() == "1793");
        for (int k = 4; k < 8; ++k) CHECK(result.property(k).toBool());
        CHECK(result.property(9).toString() == "12");
        CHECK(result.property(10).toString() == QStringLiteral("Dirt \u00d7 1 stack + 2"));
        CHECK(result.property(11).toString() == "2 st + 1");
        CHECK(result.property(12).toString() == "1 ch + 1 slot");
        CHECK(result.property(13).toString() == QStringLiteral("30 slots \u00b7 1 double chest"));
        CHECK(result.property(14).toString() == QStringLiteral("1 slot \u00b7 1 shulker + 2 carried separately"));
        CHECK(result.property(15).toString() == "2 ch + 1 slot + 1");
        CHECK(result.property(16).property(0).property("count").toInt() == 2);
        CHECK(result.property(16).property(0).property("kind").toString() == "Shulkers");
        CHECK(result.property(17).toString() == "53 slots + 63");
        CHECK(result.property(18).toString() == "4");
        CHECK(result.property(19).toString() == "26 slots + 63");
        CHECK(result.property(20).toString() == "1 sb");
        CHECK(result.property(21).toString() == "1 sb + 1");
        CHECK(result.property(22).toString() == "1 ch");
        CHECK(result.property(23).toString() == "1 st");
        CHECK(result.property(24).toString() == "63");
        CHECK(result.property(25).toString() == "27");
        auto checkQuantity = [&](const char* unit, int count, const char* expected, const char* block = "minecraft:stone") {
            auto row = js.newObject();
            row.setProperty("blockId", QString::fromLatin1(block));
            row.setProperty("count", count);
            auto formatted = js.globalObject().property("quantity").call({row, QString::fromLatin1(unit)});
            CHECK(!formatted.isError() && formatted.toString() == QString::fromLatin1(expected));
        };
        for (auto unit : {"Shulkers", "Chests"}) {
            checkQuantity(unit, 32, "32");
            checkQuantity(unit, 63, "63");
            checkQuantity(unit, 64, "1 slot");
            checkQuantity(unit, 384, "6 slots");
            checkQuantity(unit, 385, "6 slots + 1");
            checkQuantity(unit, 15, "15", "minecraft:oak_sign");
            checkQuantity(unit, 96, "6 slots", "minecraft:oak_sign");
        }
        checkQuantity("Shulkers", 2112, "1 sb + 6 slots");
        checkQuantity("Chests", 1728, "27 slots");
        checkQuantity("Stacks", 384, "6 st");
        checkQuantity("Exact", 384, "384");
        CHECK(pad.storeList(world, "house", "House", "Chests", "Hard first", result.property(8).toVariant().toList()));
        const auto id = pad.lists(world).first().toMap().value("id").toString();
        CHECK(pad.checkItem(world, id, 0, true));
        CHECK(!pad.checkItem(world, id, 2, true));
    }
    Scratchpad reopened(root);
    CHECK(reopened.readNote("global", "note").value("text") == "Shared");
    CHECK(reopened.readNote(server, "note").value("text") == "Server note");
    CHECK(reopened.readNote(world, "note").value("text") == markdown);
    const auto second = reopened.newNoteId();
    CHECK(reopened.saveNote(world, second, "# Supplies\n\nWood"));
    CHECK(reopened.notes(world).size() == 2);
    CHECK(reopened.notes(server).size() == 1);
    CHECK(!reopened.saveNote(world, "../note", "unsafe"));
    CHECK(!reopened.removeNote(world, "../note"));
    CHECK(!reopened.readNote(server, second)["ok"].toBool());
    CHECK(reopened.saveNote(world, second, "# Updated\n\nGlass"));
    Scratchpad again(root);
    CHECK(again.readNote(world, second)["text"] == "# Updated\n\nGlass");
    CHECK(again.removeNote(world, second));
    CHECK(again.notes(world).size() == 1);
    CHECK(again.notes(world).first().toMap()["title"] == "Base");
    CHECK(reopened.lists(server).isEmpty());
    CHECK(reopened.lists("world/other/Base").isEmpty());
    auto saved = reopened.lists(world).first().toMap();
    CHECK(saved["unit"] == "Chests" && saved["order"] == "Hard first");
    const auto rows = saved["rows"].toList();
    CHECK(rows[0].toMap()["checked"].toBool() && rows[0].toMap()["icon"] == "icon2");
    CHECK(rows[1].toMap()["quantity"] == "28 slots + 1");
    CHECK(reopened.storeList(world, "house", "House", "Chests", "Hard first", rows));
    CHECK(reopened.lists(world).size() == 1);
    CHECK(reopened.removeList(world, saved["id"].toString()));
    CHECK(reopened.lists(world).isEmpty() && reopened.readNote(world, "note").value("text") == markdown);
}

int main(int argc, char** argv) try {
    QGuiApplication app(argc, argv);
    QTemporaryDir temp;
    CHECK(argc == 2 && temp.isValid());
    qputenv("APPDATA", temp.path().toLocal8Bit());
    const fs::path root(temp.path().toStdWString());
    const std::string suite(argv[1]);
    if (suite == "files") Files(root);
    else if (suite == "snapshots") Snapshots(root);
    else if (suite == "server") Server(root);
    else if (suite == "schematics") Schematics(root);
    else if (suite == "downloads") Downloads(root);
    else if (suite == "scratchpad") ScratchpadRegression(root);
    else if (suite == "appearance") Appearance(root);
    else if (suite == "materials") Materials(root);
    else if (suite == "overlay") OverlaySettings();
    else return 2;
    return 0;
} catch (const std::exception& e) {
    std::cerr << e.what() << '\n';
    return 1;
}
