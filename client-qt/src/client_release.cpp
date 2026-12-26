#include "client_release.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace sidera {
ClientRelease::ClientRelease() {
    poll_.setInterval(15 * 60 * 1000);
    connect(&poll_, &QTimer::timeout, this, [this] {
        if (!phase_.isEmpty() || helper_.state()!=QProcess::NotRunning) return;
        checkNow();
        automatic_ = true;
    });
    connect(&helper_, &QProcess::readyReadStandardOutput, this, &ClientRelease::readOutput);
    connect(&helper_, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        completed(code == 0 && status == QProcess::NormalExit);
    });
    connect(&helper_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) completed(false);
    });
}

QString ClientRelease::installedNotes() const {
    QFile file(QDir(QCoreApplication::applicationDirPath()).filePath("release-notes.txt"));
    if (!file.open(QIODevice::ReadOnly) || file.size() > 16384) return {};
    return QString::fromUtf8(file.readAll()).trimmed();
}

void ClientRelease::setPhase(const QString& phase) {
    phase_ = phase;
    emit changed();
}

void ClientRelease::check() {
#ifdef Q_OS_WIN
    // 只有发行包携带签名公钥和构建号。开发包不跟随公开发行渠道。
    const QDir program(QCoreApplication::applicationDirPath());
    if (!QFileInfo(program.filePath("release.json")).isFile()) return;
    wchar_t system[MAX_PATH];
    const auto length = GetSystemDirectoryW(system, MAX_PATH);
    if (!length || length >= MAX_PATH) return;
    helper_.setProgram(QString::fromWCharArray(system) + "/WindowsPowerShell/v1.0/powershell.exe");
    helper_.setWorkingDirectory(program.path());
    helper_.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args) {
        args->flags |= CREATE_NO_WINDOW;
    });
    checkNow();
    poll_.start();
#endif
}

void ClientRelease::checkNow() {
    if(!enabled() || !phase_.isEmpty() || helper_.state()!=QProcess::NotRunning)return;
    automatic_=false;
    build_=0;
    mirror_.clear();
    notes_.clear();
    checkResult_.clear();
    run(true);
}

void ClientRelease::checkAfterEngineFailure() {
    // 同一段脚本重复失败时不反复启动助手。手动检查不受此间隔影响。
    if(!phase_.isEmpty() || (failureCheck_.isValid() && failureCheck_.elapsed()<60000))return;
    failureCheck_.start();
    checkNow();
}

void ClientRelease::run(bool checkOnly) {
    QStringList args{"-NoLogo", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
                     "-File", QDir::toNativeSeparators(helper_.workingDirectory() + "/update-runtime.ps1")};
    if (checkOnly) args << "-CheckOnly";
    else {
        args << "-ExpectedBuild" << QString::number(build_);
        pauseDir_ = std::make_unique<QTemporaryDir>();
        if (pauseDir_->isValid()) args << "-PauseFile" << QDir::toNativeSeparators(pauseDir_->filePath("pause"));
    }
    helper_.setArguments(args);
    output_.clear();
    fullInstaller_=false;
    step_ = received_ = total_ = 0;
    emit progressChanged();
    setPhase(checkOnly ? "checking" : "installing");
    helper_.start();
}

void ClientRelease::readOutput() {
    // QProcess 的读取边界可能落在一行中间。最终结果仍必须是进程正常退出前的末行。
    const auto start = output_.lastIndexOf('\n') + 1;
    output_ += helper_.readAllStandardOutput();
    if (phase_ != "installing") return;
    static const QRegularExpression progress(R"(^SIDERA_PROGRESS=([0-3]),([0-9]{1,12}),([0-9]{1,12})$)");
    for (auto begin = start; ; ) {
        const auto end = output_.indexOf('\n', begin);
        if (end < 0) break;
        const auto line=QString::fromLatin1(output_.mid(begin, end - begin)).trimmed();
        begin = end + 1;
        if(line=="SIDERA_FULL" && !step_ && !fullInstaller_) {
            fullInstaller_=true;
            received_=total_=0;
            emit progressChanged();
            continue;
        }
        const auto match = progress.match(line);
        if (!match.hasMatch()) continue;
        const auto step = match.captured(1).toInt();
        const auto done = match.captured(2).toLongLong();
        const auto total = match.captured(3).toLongLong();
        if (step < step_ || done > total || (step && total)
            || (!step && (done < received_ || (total_ && total != total_)))) continue;
        step_ = step;
        received_ = done;
        total_ = total;
        emit progressChanged();
    }
}

void ClientRelease::completed(bool successful) {
    const bool checking = phase_ == "checking";
    pauseDir_.reset();
    if (checking) poll_.setInterval(successful ? 15 * 60 * 1000 : 2 * 60 * 1000);
    readOutput();
    const auto output = QString::fromLatin1(output_).trimmed();
    // 助手可输出维护日志，只接受最后一行的明确结果。无更新也是正常退出。
    static const QRegularExpression result(R"((?:^|\n)SIDERA_(AVAILABLE|READY|SETUP)=([1-9][0-9]*)$)");
    if (!checking && successful && output.section('\n', -1) == "SIDERA_PAUSED") {
        setPhase("paused");
        return;
    }
    const auto match = result.match(output);
    const int target = match.captured(2).toInt();
    if (successful && target > 0) {
        if (match.captured(1) == "AVAILABLE") {
            // 助手验签后用 ASCII 行传递 UTF-8，避免 Windows PowerShell 控制台代码页影响中文。
            notes_.clear();
            const auto lines = output.left(match.capturedStart()).trimmed();
            const auto line = lines.mid(lines.lastIndexOf('\n') + 1);
            if (line.startsWith("SIDERA_NOTES=") && line.size() <= 21861) {
                const auto bytes = QByteArray::fromBase64(line.mid(13).toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
                if (bytes.size() <= 16384 && bytes.isValidUtf8()) notes_ = QString::fromUtf8(bytes).trimmed();
            }
            // 仅接收已验签的公开项目路径。下载地址的主机和标签由客户端构造。
            static const QRegularExpression project(R"((?:^|\n)SIDERA_GITEE=([A-Za-z0-9_-]{1,64}/SideraYGO)\r?(?:\n|$))");
            mirror_ = project.match(lines).captured(1);
            if (automatic_ && target <= deferred_) { setPhase({}); return; }
            build_ = target;
            setPhase("available");
            return;
        }
        if (!checking && target == build_ && (match.captured(1)=="SETUP")==fullInstaller_) {
            setPhase("ready");
            return;
        }
    }
    if(checking)checkResult_=successful && output.isEmpty()?"current":"error";
    if (!successful) qWarning("客户端更新助手未完成。");
    setPhase(checking || (successful && output.isEmpty()) ? "" : "failed");
}

void ClientRelease::install() {
    if (phase_ == "available" || phase_ == "failed" || phase_ == "paused") run(false);
}

void ClientRelease::pause() {
    if (phase_ != "installing" || step_ != 0 || !pauseDir_ || !pauseDir_->isValid()) return;
    QFile marker(pauseDir_->filePath("pause"));
    if (marker.open(QIODevice::WriteOnly)) setPhase("pausing");
}

void ClientRelease::dismiss() {
    if (phase_ == "available" || phase_ == "failed" || phase_ == "paused" || phase_ == "ready") {
        deferred_ = build_;
        setPhase({});
    }
}

void ClientRelease::restart() {
    if (phase_ != "ready" || restart_) return;
    restart_ = true;
    QCoreApplication::exit(0);
}

bool ClientRelease::launchUpdated() const {
    // 从当前版本目录回到固定入口，和玩家双击使用同一个版本指针。
    QDir root(helper_.workingDirectory());
    if (!root.cdUp() || root.dirName() != "versions" || !root.cdUp()
        || root.dirName() != "sideraygo-portable" || !root.cdUp() || !root.cdUp()) return false;
    if(fullInstaller_) {
        // 安装器会检查会话锁。由独立助手等待旧进程退出，再复验并安装。
        QProcess installer;
        installer.setProgram(helper_.program());
        installer.setWorkingDirectory(helper_.workingDirectory());
        installer.setArguments({"-NoLogo","-NoProfile","-NonInteractive","-WindowStyle","Hidden",
            "-File",QDir::toNativeSeparators(helper_.workingDirectory()+"/update-runtime.ps1"),
            "-ExpectedBuild",QString::number(build_),"-WaitForClient",QString::number(QCoreApplication::applicationPid())});
#ifdef Q_OS_WIN
        installer.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args){args->flags|=CREATE_NO_WINDOW;});
#endif
        return installer.startDetached();
    }
    return QProcess::startDetached(root.filePath("SideraYGO.exe"), {}, root.absolutePath());
}
}
