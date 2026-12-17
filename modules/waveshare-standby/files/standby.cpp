#include <KIdleTime>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QLocalSocket>
#include <QTimer>
#include <QDebug>

// Leave the actual timeout and wake events to Plasma.
static QByteArray readFile(const QString &path) {
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed() : QByteArray();
}

static QString output() {
    QDir drm("/sys/class/drm");
    for (const auto &name : drm.entryList({"card*-HDMI-A-*"}, QDir::Dirs)) {
        const QString path = drm.filePath(name);
        if (readFile(path + "/status") == "connected" &&
            readFile(path + "/edid").contains("WS050R")) return path;
    }
    return {};
}

static bool command(const QByteArray &request) {
    for (const auto &name : {"/run/waveshare-standby/control", "/run/waveshare-test/control"}) {
        QLocalSocket socket;
        socket.connectToServer(name);
        if (!socket.waitForConnected(300)) continue;
        if (socket.write(request) != request.size()) return false;
        if (!socket.waitForReadyRead(1500)) return false;
        return socket.read(2) == "ok";
    }
    return false;
}

static bool inhibited() {
    QDBusInterface agent("org.kde.Solid.PowerManagement",
        "/org/kde/Solid/PowerManagement/PolicyAgent",
        "org.kde.Solid.PowerManagement.PolicyAgent");
    agent.setTimeout(500);
    QDBusReply<bool> result = agent.call("HasInhibition", uint(4));
    return !result.isValid() || result.value();
}

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    if (app.arguments().contains("--probe")) return command("ping") ? 0 : 1;
    auto idle = KIdleTime::instance();
    QTimer tick;
    QElapsedTimer age, renewal;
    QString path;
    bool dark = false, slept = false;
    bool synchronized = false;
    // A new Wayland idle timer starts at registration, even in an idle session.
    const int initialIdle = idle->addIdleTimeout(1000);
    auto restore = [&] {
        if (!dark) return;
        if (!command("restore")) qWarning() << "USB restore failed, waiting for watchdog";
        else qInfo() << "USB 80%";
        dark = slept = false;
    };
    auto dim = [&] {
        if (dark || !command("zero")) return;
        dark = true;
        age.start();
        renewal.start();
        qInfo() << "USB 0%";
    };
    QObject::connect(idle, &KIdleTime::timeoutReached, [&](int id, int) {
        if (id == initialIdle) {
            idle->removeIdleTimeout(initialIdle);
            idle->catchNextResumeEvent();
            return;
        }
        if (!synchronized) return;
        path = output();
        if (path.isEmpty() || dark || inhibited() || readFile(path + "/dpms") != "On") return;
        idle->catchNextResumeEvent();
        dim();
    });
    QObject::connect(idle, &KIdleTime::resumingFromIdle, [&] {
        synchronized = true;
        if (dark && !slept && readFile(path + "/dpms") == "On") restore();
    });
    QObject::connect(&tick, &QTimer::timeout, [&] {
        if (path.isEmpty() || readFile(path + "/status") != "connected") {
            restore();
            path = output();
            tick.setInterval(path.isEmpty() ? 3000 : 500);
            return;
        }
        const auto mode = readFile(path + "/dpms");
        if (mode == "Off") {
            if (!dark) dim();
            if (dark) {
                slept = true;
                if (renewal.elapsed() >= 45000) {
                    if (!command("zero")) restore();
                    renewal.restart();
                }
            }
        } else if (dark && (slept || age.elapsed() > 6000)) {
            restore();
        }
        tick.setInterval(dark ? 200 : mode == "Off" ? 5000 : 1000);
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, restore);
    path = output();
    idle->addIdleTimeout(298000);
    tick.start(500);
    return app.exec();
}
