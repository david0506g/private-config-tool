import SwiftUI
import AppKit
import CryptoKit
import Foundation

// MARK: - Model types

enum ToolMode: String, CaseIterable, Identifiable {
    case export = "导出"
    case importMode = "导入"
    var id: String { rawValue }
}

struct PrivateFile: Identifiable {
    let id = UUID()
    var relativePath: String
    var sourceURL: URL?
    var data: Data?
    var selected: Bool = true
    var isCertificate: Bool
    var sha256: String
    var size: Int
    var status: String
    var isText: Bool
}

struct EditItem: Identifiable {
    let id = UUID()
    let fileID: UUID
    var path: String
    var text: String
    var isText: Bool
    var isBinary: Bool
}

struct ProjectConfig: Decodable {
    let include: [String]?
    let exclude: [String]?
}

struct Manifest: Codable {
    var format: Int
    var tool: String
    var project: String
    var created_at: String
    var files: [ManifestFile]
}

struct ManifestFile: Codable {
    var path: String
    var sha256: String
    var size: Int
}

// MARK: - Generic discovery

enum Discovery {
    static let defaultPatterns = [
        ".env", ".env.*", "*.env",
        "local.properties", "local.env",
        "config.local.js", "config.local.ts", "config.local.*",
        "project.private.config.json",
        "secrets.*", "credentials.*", "*.secret", "*.secrets",
        "id_rsa", "id_ed25519", "*.pem", "*.key",
        "*.jks", "*.keystore", "keystore-password*.txt",
        "*.p12", "*.pfx", "*.cer", "*.mobileprovision",
        "*.tfvars", "*.tfstate", "*.tfstate.backup"
    ]
    static let defaultDirs = Set(["private", ".secrets", "secrets", "certs"])
    static let excludeDirs = Set([
        ".git", ".hg", ".svn", "node_modules", "bower_components",
        "build", "dist", "out", "target", "vendor", "Pods", "DerivedData",
        ".venv", "venv", "env", "__pycache__", ".gradle", ".idea", ".vscode",
        ".cache", ".next", ".nuxt", "coverage", "tmp", "temp",
        "android/tools", "windows/.cache", "windows/.native-build", "macos/build"
    ])
    static let excludePatterns = ["*.example", "*.sample", "*.template", "*.md", "*.rst", "*.lock", "*.log", ".DS_Store"]

    static func configURL(_ root: URL) -> URL {
        root.appendingPathComponent(".private-config.json")
    }

    static func loadConfig(_ root: URL) -> ProjectConfig? {
        let url = configURL(root)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ProjectConfig.self, from: data)
    }

    static func globRegex(_ pattern: String) -> NSRegularExpression? {
        var out = "^"
        let chars = Array(pattern)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "*" {
                if i + 1 < chars.count && chars[i + 1] == "*" {
                    if i + 2 < chars.count && chars[i + 2] == "/" {
                        out += "(?:.*/)?"
                        i += 3
                    } else {
                        out += ".*"
                        i += 2
                    }
                } else {
                    out += "[^/]*"
                    i += 1
                }
            } else if c == "?" {
                out += "[^/]"
                i += 1
            } else {
                out += NSRegularExpression.escapedPattern(for: String(c))
                i += 1
            }
        }
        out += "$"
        return try? NSRegularExpression(pattern: out)
    }

    static func matches(_ relative: String, _ patterns: [String]) -> Bool {
        let name = URL(fileURLWithPath: relative).lastPathComponent
        for pattern in patterns {
            if let regex = globRegex(pattern) {
                let range = NSRange(relative.startIndex..<relative.endIndex, in: relative)
                if regex.firstMatch(in: relative, options: [], range: range) != nil {
                    return true
                }
                let nameRange = NSRange(name.startIndex..<name.endIndex, in: name)
                if regex.firstMatch(in: name, options: [], range: nameRange) != nil {
                    return true
                }
            }
        }
        return false
    }

    static func excluded(_ relative: String, patterns: [String]) -> Bool {
        let parts = relative.split(separator: "/").map(String.init)
        for part in parts {
            if excludeDirs.contains(part) { return true }
            if excludeDirs.contains(relative) { return true }
        }
        return matches(relative, patterns + excludePatterns)
    }

    static func discover(_ root: URL) -> (files: [URL], source: String) {
        let config = loadConfig(root)
        let include = config?.include ?? []
        let exclude = config?.exclude ?? []
        var urls: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants], errorHandler: { _, _ in true }) else {
            return ([], config != nil ? ".private-config.json" : "自动发现")
        }
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { continue }
            guard values?.isRegularFile == true else { continue }
            let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
            guard url.path.hasPrefix(base) else { continue }
            let relative = String(url.path.dropFirst(base.count))
            if excluded(relative, patterns: exclude) { continue }
            if config != nil {
                if matches(relative, include) { urls.append(url) }
            } else {
                let parts = relative.split(separator: "/").map(String.init)
                let inPrivate = parts.dropLast().contains { defaultDirs.contains($0) }
                if inPrivate || matches(relative, defaultPatterns) {
                    urls.append(url)
                }
            }
        }
        urls.sort { $0.path < $1.path }
        return (urls, config != nil ? ".private-config.json" : "自动发现")
    }
}

// MARK: - Helpers

func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func textData(_ data: Data) -> String? {
    String(data: data, encoding: .utf8)
}

func isCertificate(_ path: String) -> Bool {
    let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
    return ext == "p12" || ext == "pfx"
}

func identityHint(_ path: String) -> String {
    let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent.lowercased()
    if stem.contains("developer") { return "Developer ID Application" }
    if stem.contains("development") || stem.contains("apple") { return "Apple Development" }
    return ""
}

func byteText(_ size: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
}

func timestamp() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter.string(from: Date())
}

func timeStampForFile() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd"
    return formatter.string(from: Date())
}

func isoNow() -> String {
    let formatter = ISO8601DateFormatter()
    return formatter.string(from: Date())
}

func safeRelative(_ value: String) -> String? {
    if value.isEmpty || value.hasPrefix("/") || value.hasPrefix("\\") { return nil }
    let parts = value.split(separator: "/")
    if parts.contains("..") { return nil }
    return value
}

func chmod600(_ url: URL) {
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}

func runProcess(_ executable: String, _ arguments: [String]) -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        return (-1, error.localizedDescription)
    }
    process.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

// MARK: - App model

@MainActor
final class PrivateConfigModel: ObservableObject {
    @Published var mode: ToolMode = .export
    @Published var projectURL: URL?
    @Published var bundleURL: URL?
    @Published var files: [PrivateFile] = []
    @Published var log: String = ""
    @Published var busy = false
    @Published var editing: EditItem?
    @Published var errorMessage: String?
    @Published var showError = false

    func append(_ message: String) {
        log += log.isEmpty ? message : "\n" + message
        if log.count > 200_000 { log = String(log.suffix(150_000)) }
    }

    func fail(_ message: String) {
        append("✗ " + message)
        errorMessage = message
        showError = true
    }

    func reset() {
        files = []
        bundleURL = nil
        log = ""
        editing = nil
    }

    // MARK: Export scan

    func scanProject() {
        guard let root = projectURL else { return }
        files = []
        let result = Discovery.discover(root)
        append("扫描来源: \(result.source)，找到 \(result.files.count) 个文件")
        for url in result.files {
            guard let data = try? Data(contentsOf: url) else { continue }
            let relative = relativePath(url, root: root)
            guard let relative, let safe = safeRelative(relative) else { continue }
            let text = textData(data)
            files.append(PrivateFile(
                relativePath: safe,
                sourceURL: url,
                data: data,
                selected: true,
                isCertificate: isCertificate(safe),
                sha256: sha256(data),
                size: data.count,
                status: "待导出",
                isText: text != nil
            ))
        }
    }

    func relativePath(_ url: URL, root: URL) -> String? {
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard url.path.hasPrefix(base) else { return nil }
        return String(url.path.dropFirst(base.count))
    }

    func addFiles(_ urls: [URL]) {
        guard let root = projectURL else { return }
        var existing = Set(files.map { $0.relativePath })
        for url in urls {
            guard let relative = relativePath(url, root: root), let safe = safeRelative(relative) else {
                append("跳过项目外文件: \(url.path)")
                continue
            }
            if existing.contains(safe) { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            files.append(PrivateFile(
                relativePath: safe, sourceURL: url, data: data,
                selected: true, isCertificate: isCertificate(safe),
                sha256: sha256(data), size: data.count,
                status: "待导出", isText: textData(data) != nil))
            existing.insert(safe)
        }
    }

    // MARK: Export

    func export(to zipURL: URL) {
        guard let root = projectURL else { return }
        let selected = files.filter { $0.selected }
        guard !selected.isEmpty else { fail("没有选中要导出的文件。"); return }
        let projectName = root.lastPathComponent.replacingOccurrences(of: " ", with: "-")
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("private-config-export-\(UUID().uuidString)")
        let folder = temp.appendingPathComponent("\(projectName)-private-\(timestamp())")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var entries: [ManifestFile] = []
            for file in selected {
                let data: Data
                if let stored = file.data { data = stored }
                else if let source = file.sourceURL, let loaded = try? Data(contentsOf: source) { data = loaded }
                else { throw NSError(domain: "PrivateConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法读取 \(file.relativePath)"]) }
                let destination = folder.appendingPathComponent("files").appendingPathComponent(file.relativePath)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
                chmod600(destination)
                entries.append(ManifestFile(path: file.relativePath, sha256: sha256(data), size: data.count))
            }
            let manifest = Manifest(format: 1, tool: "private-config-macos", project: root.lastPathComponent,
                                    created_at: isoNow(), files: entries.sorted { $0.path < $1.path })
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)

            try? FileManager.default.removeItem(at: zipURL)
            let (code, output) = runProcess("/usr/bin/ditto", [
                "-c", "-k", "--sequesterRsrc", "--keepParent",
                folder.path, zipURL.path
            ])
            guard code == 0, FileManager.default.fileExists(atPath: zipURL.path) else {
                fail("ZIP 创建失败：\(output)")
                return
            }
            chmod600(zipURL)
            append("已导出配置包: \(zipURL.path)")
            append("ZIP 内包含文件夹 \(folder.lastPathComponent) 和 manifest.json。")
            append("注意：内容不加密，请放在安全位置。")
            NSWorkspace.shared.activateFileViewerSelecting([zipURL])
        } catch {
            fail(error.localizedDescription)
        }
    }

    // MARK: Import preview

    func loadBundle(_ url: URL) {
        reset()
        var root = url
        var temp: URL?
        if url.pathExtension.lowercased() == "zip" {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("private-config-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let (code, output) = runProcess("/usr/bin/ditto", ["-x", "-k", url.path, dir.path])
            guard code == 0 else { fail("ZIP 解压失败: \(output)"); return }
            temp = dir
            root = dir
        }
        defer { if let temp { try? FileManager.default.removeItem(at: temp) } }
        guard let manifestURL = findManifest(in: root) else {
            fail("没有找到 manifest.json；请选择本工具导出的文件夹或 ZIP。")
            return
        }
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.format == 1 else {
            fail("manifest.json 格式不正确。")
            return
        }
        let base = manifestURL.deletingLastPathComponent()
        append("归档项目: \(manifest.project)，创建于 \(manifest.created_at)")
        var loaded: [PrivateFile] = []
        for entry in manifest.files {
            guard let safe = safeRelative(entry.path) else { continue }
            let source = base.appendingPathComponent("files").appendingPathComponent(safe)
            let fileData = try? Data(contentsOf: source)
            if let fileData, sha256(fileData) == entry.sha256 {
                loaded.append(PrivateFile(
                    relativePath: safe, sourceURL: source, data: fileData,
                    selected: true, isCertificate: isCertificate(safe),
                    sha256: entry.sha256, size: fileData.count,
                    status: "SHA-256 校验通过", isText: textData(fileData) != nil))
            } else {
                loaded.append(PrivateFile(
                    relativePath: safe, sourceURL: source, data: fileData,
                    selected: false, isCertificate: isCertificate(safe),
                    sha256: entry.sha256, size: fileData?.count ?? entry.size,
                    status: "校验失败，已取消选择", isText: fileData.flatMap(textData) != nil))
            }
        }
        files = loaded
        bundleURL = url
        append("预览 \(files.count) 个文件，确认后点“应用导入”。")
    }

    func findManifest(in root: URL) -> URL? {
        let direct = root.appendingPathComponent("manifest.json")
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        for case let url as URL in enumerator where url.lastPathComponent == "manifest.json" {
            return url
        }
        return nil
    }

    // MARK: Import apply

    func applyImport() {
        guard let root = projectURL else { fail("请先选择导入目标项目文件夹。"); return }
        let selected = files.filter { $0.selected }
        guard !selected.isEmpty else { fail("没有选中要导入的文件。"); return }
        let backupRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".private-config-backups")
            .appendingPathComponent("\(root.lastPathComponent)-\(timestamp())")
        do {
            try FileManager.default.createDirectory(at: backupRoot, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupRoot.path)
            for file in selected {
                guard let data = file.data else { continue }
                let destination = root.appendingPathComponent(file.relativePath)
                if FileManager.default.fileExists(atPath: destination.path) {
                    let backup = backupRoot.appendingPathComponent(file.relativePath)
                    try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? FileManager.default.copyItem(at: destination, to: backup)
                    chmod600(backup)
                }
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
                chmod600(destination)
                append("已写入 \(file.relativePath)")
            }
            append("原文件备份: \(backupRoot.path)")
            installCertificates(selected)
            append("导入完成。")
        } catch {
            fail(error.localizedDescription)
        }
    }

    // MARK: Certificates

    func securityIdentities() -> String {
        let (_, output) = runProcess("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"])
        return output
    }

    func identityExists(hint: String) -> Bool {
        let output = securityIdentities()
        if hint.isEmpty {
            return output.contains("Developer ID Application") || output.contains("Apple Development")
        }
        return output.lowercased().contains(hint.lowercased())
    }

    func installCertificates(_ selected: [PrivateFile]) {
        let certs = selected.filter { $0.isCertificate }
        if certs.isEmpty { return }
        for cert in certs {
            let hint = identityHint(cert.relativePath)
            if identityExists(hint: hint) {
                append("证书已存在，跳过: \(cert.relativePath)")
                continue
            }
            guard cert.data != nil else { continue }
            guard let password = askCertificatePassword(name: URL(fileURLWithPath: cert.relativePath).lastPathComponent) else {
                append("跳过证书: \(cert.relativePath)")
                continue
            }
            guard let root = projectURL else { continue }
            let path = root.appendingPathComponent(cert.relativePath)
            let (code, output) = runProcess("/usr/bin/security", [
                "import", path.path,
                "-k", FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Keychains/login.keychain-db").path,
                "-P", password,
                "-T", "/usr/bin/codesign",
                "-T", "/usr/bin/security"
            ])
            if code == 0 {
                append("证书已导入: \(cert.relativePath)")
                append("如系统弹窗，请允许 codesign/security 访问该私钥。")
            } else {
                append("证书导入失败 \(cert.relativePath): \(output)")
            }
        }
    }

    func askCertificatePassword(name: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "安装证书"
        alert.informativeText = "输入 \(name) 的密码；留空跳过。"
        alert.addButton(withTitle: "安装")
        alert.addButton(withTitle: "跳过")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue
        return value.isEmpty ? nil : value
    }

    // MARK: Standalone certificate export

    func exportMacCertificates() {
        let identities = securityIdentities().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identities.isEmpty else {
            fail("没有找到代码签名身份。请确认登录钥匙串里有 Apple Development / Developer ID Application 证书。")
            return
        }
        let alert = NSAlert()
        alert.messageText = "导出 Mac 开发者证书"
        alert.informativeText = """
        将从登录钥匙串导出代码签名身份（包含私钥）到 .p12。

        \(identities)

        系统随后会要求设置 .p12 的保护密码；请把密码单独保存。
        """
        alert.addButton(withTitle: "选择保存位置")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let panel = NSSavePanel()
        panel.title = "导出 Mac 开发者证书"
        panel.nameFieldStringValue = "Mac-Developer-Identities-\(timeStampForFile()).p12"
        panel.allowedFileTypes = ["p12"]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? FileManager.default.removeItem(at: url)
        setBusy(true)
        defer { setBusy(false) }
        let keychain = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Keychains/login.keychain-db")
        let (code, output) = runProcess("/usr/bin/security", [
            "export", "-t", "identities", "-f", "pkcs12",
            "-k", keychain.path, "-o", url.path
        ])
        guard code == 0, FileManager.default.fileExists(atPath: url.path) else {
            fail("证书导出失败：\(output)")
            return
        }
        if let data = try? Data(contentsOf: url) {
            append("已导出 Mac 证书: \(url.path)")
            append("大小: \(byteText(data.count))，SHA-256: \(sha256(data))")
        } else {
            append("已导出 Mac 证书: \(url.path)")
        }
        append("p12 密码由系统弹窗设置；不要把密码和 p12 放在一起。")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func setBusy(_ value: Bool) {
        busy = value
    }

    func timeStampForFile() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter.string(from: Date())
    }

    // MARK: Editing

    func beginEdit(_ id: UUID) {
        guard let file = files.first(where: { $0.id == id }) else { return }
        let data = file.data ?? file.sourceURL.flatMap { try? Data(contentsOf: $0) }
        let text = data.flatMap(textData) ?? ""
        editing = EditItem(fileID: id, path: file.relativePath, text: text,
                           isText: data.flatMap(textData) != nil, isBinary: data.flatMap(textData) == nil)
    }

    func saveEdit(_ item: EditItem) {
        guard let index = files.firstIndex(where: { $0.id == item.fileID }) else { return }
        guard let safe = safeRelative(item.path) else {
            fail("相对路径不合法：\(item.path)")
            return
        }
        var file = files[index]
        file.relativePath = safe
        file.isCertificate = isCertificate(safe)
        if item.isText {
            let data = Data(item.text.utf8)
            file.data = data
            file.size = data.count
            file.sha256 = sha256(data)
            file.isText = true
            file.status = mode == .export ? "待导出（已修改）" : "已修改，待导入"
        }
        files[index] = file
        editing = nil
    }

    func selectAll(_ value: Bool) {
        for i in files.indices { files[i].selected = value }
    }

    func removeSelected() {
        files.removeAll { $0.selected }
    }
}

// MARK: - UI

private enum Palette {
    static let bg = Color(red: 0.035, green: 0.055, blue: 0.09)
    static let bg2 = Color(red: 0.02, green: 0.032, blue: 0.055)
    static let card = Color(red: 0.07, green: 0.105, blue: 0.16)
    static let field = Color(red: 0.045, green: 0.07, blue: 0.11)
    static let stroke = Color.white.opacity(0.09)
    static let accent = Color(red: 0.98, green: 0.73, blue: 0.30)
    static let accentSoft = Color(red: 0.98, green: 0.73, blue: 0.30).opacity(0.14)
    static let text = Color.white.opacity(0.92)
    static let muted = Color(red: 0.62, green: 0.68, blue: 0.76)
    static let green = Color(red: 0.44, green: 0.84, blue: 0.63)
    static let red = Color(red: 0.96, green: 0.42, blue: 0.40)
    static let darkText = Color(red: 0.08, green: 0.10, blue: 0.13)
}

private struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Palette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 7)
    }
}

private extension View {
    func cardStyle() -> some View { modifier(CardModifier()) }
}

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Palette.darkText)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.accent.opacity(configuration.isPressed ? 0.78 : 1))
            )
            .shadow(color: Palette.accent.opacity(0.18), radius: 8, x: 0, y: 3)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

private struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(Palette.text)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.13 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
    }
}

private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(configuration.isPressed ? Palette.accent : Palette.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
    }
}

struct ContentView: View {
    @StateObject private var model = PrivateConfigModel()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.bg, Palette.bg2],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                header
                workspaceCard
                actionBar
                fileCard
                logCard
                footer
            }
            .padding(22)
        }
        .frame(minWidth: 980, minHeight: 760)
        .preferredColorScheme(.dark)
        .sheet(item: $model.editing) { item in
            EditView(item: item) { updated in model.saveEdit(updated) }
        }
        .alert("操作失败", isPresented: $model.showError) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.accent, Color(red: 0.90, green: 0.58, blue: 0.18)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "lock.doc.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundColor(Palette.darkText)
            }
            .frame(width: 52, height: 52)
            .shadow(color: Palette.accent.opacity(0.18), radius: 10, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 3) {
                Text("项目敏感配置")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundColor(Palette.text)
                Text("导出配置包（ZIP）；导入前预览、勾选和编辑。不加密，便于手动检查。")
                    .font(.system(size: 12))
                    .foregroundColor(Palette.muted)
            }
            Spacer()
            Button("导出 Mac 证书") { model.exportMacCertificates() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.busy)
            if model.busy {
                ProgressView().controlSize(.small).tint(Palette.accent)
            }
        }
    }

    private var workspaceCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("模式")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Palette.muted)
                Picker("模式", selection: $model.mode) {
                    ForEach(ToolMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 250)
                .onChange(of: model.mode) { _ in model.reset() }
                Spacer()
                Text(model.mode == .export ? "生成配置包" : "从配置包恢复")
                    .font(.system(size: 11.5))
                    .foregroundColor(Palette.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            Rectangle().fill(Palette.stroke).frame(height: 1)

            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 15))
                    .foregroundColor(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("项目文件夹")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(Palette.muted)
                    Text(model.projectURL?.path ?? "未选择")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("选择项目") { chooseProject() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .cardStyle()
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if model.mode == .export {
                Button("重新扫描") { model.scanProject() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("添加文件") { addFiles() }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("导出配置包") { chooseExportDestination() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.files.filter { $0.selected }.isEmpty)
            } else {
                Button("选择配置包") { chooseBundle() }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("应用导入") { model.applyImport() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.files.isEmpty || model.projectURL == nil)
            }
        }
    }

    private var fileCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("文件清单")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Palette.text)
                Text("\(model.files.count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(Palette.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Palette.accentSoft))
                Spacer()
                Text("\(model.files.filter { $0.selected }.count) 已选")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.muted)
                Button("全选") { model.selectAll(true) }
                    .buttonStyle(QuietButtonStyle())
                Button("取消全选") { model.selectAll(false) }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle().fill(Palette.stroke).frame(height: 1)

            if model.files.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: model.mode == .export ? "folder.badge.questionmark" : "shippingbox")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(Palette.muted.opacity(0.7))
                    Text(model.mode == .export ? "选择项目后开始扫描" : "选择一个配置包开始预览")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Palette.muted)
                    Text(model.mode == .export ? "会自动发现 .env、local.properties、private/ 和证书等文件"
                                               : "支持本工具导出的 ZIP，或已解压的文件夹")
                        .font(.system(size: 11))
                        .foregroundColor(Palette.muted.opacity(0.75))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach($model.files) { $file in
                            fileRow($file)
                            Rectangle().fill(Palette.stroke).frame(height: 1)
                                .padding(.leading, 58)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cardStyle()
    }

    private func fileRow(_ file: Binding<PrivateFile>) -> some View {
        HStack(spacing: 12) {
            Toggle("", isOn: file.selected)
                .labelsHidden()
                .toggleStyle(.checkbox)
            ZStack {
                Circle().fill(file.wrappedValue.isCertificate ? Palette.accentSoft : Color.white.opacity(0.06))
                Image(systemName: file.wrappedValue.isCertificate ? "lock.shield.fill" : "doc.text.fill")
                    .font(.system(size: 12))
                    .foregroundColor(file.wrappedValue.isCertificate ? Palette.accent : Palette.muted)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.wrappedValue.relativePath)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(file.wrappedValue.status)
                    .font(.system(size: 10.5))
                    .foregroundColor(statusColor(file.wrappedValue.status))
            }
            Spacer()
            Text(byteText(file.wrappedValue.size))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(Palette.muted)
            Button("编辑") { model.beginEdit(file.wrappedValue.id) }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .opacity(file.wrappedValue.selected ? 1 : 0.55)
    }

    private func statusColor(_ status: String) -> Color {
        if status.contains("失败") { return Palette.red }
        if status.contains("通过") { return Palette.green }
        return Palette.muted
    }

    private var logCard: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Palette.accent)
                Text("日志")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Palette.text)
                Spacer()
                Button("清空") { model.log = "" }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            Rectangle().fill(Palette.stroke).frame(height: 1)
            ScrollView {
                Text(model.log.isEmpty ? "等待操作…" : model.log)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(model.log.isEmpty ? Palette.muted.opacity(0.6) : Palette.text.opacity(0.82))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(height: 118)
        }
        .cardStyle()
    }

    private var footer: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundColor(Palette.accent.opacity(0.8))
            Text("配置包是明文 ZIP，包含私钥/密码等敏感内容，请妥善保管。")
                .font(.system(size: 10.5))
                .foregroundColor(Palette.muted)
            Spacer()
            Text("Private Config Tool 1.4")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(Palette.muted.opacity(0.65))
        }
        .padding(.horizontal, 2)
    }

    private func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择项目文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            model.projectURL = url
            if model.mode == .export { model.scanProject() }
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "添加文件"
        if panel.runModal() == .OK { model.addFiles(panel.urls) }
    }

    private func chooseExportDestination() {
        let projectName = model.projectURL?.lastPathComponent ?? "项目"
        let panel = NSSavePanel()
        panel.title = "导出配置包"
        panel.nameFieldStringValue = "\(projectName)-private-\(timeStampForFile()).zip"
        panel.allowedFileTypes = ["zip"]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            model.export(to: url)
        }
    }

    private func chooseBundle() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择配置包 ZIP 或文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            model.loadBundle(url)
        }
    }
}

struct EditView: View {
    let item: EditItem
    let onSave: (EditItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path: String
    @State private var text: String
    @State private var localError = ""

    init(item: EditItem, onSave: @escaping (EditItem) -> Void) {
        self.item = item
        self.onSave = onSave
        _path = State(initialValue: item.path)
        _text = State(initialValue: item.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(Palette.accentSoft)
                    Image(systemName: "pencil.line").foregroundColor(Palette.accent)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("编辑文件").font(.system(size: 18, weight: .bold)).foregroundColor(Palette.text)
                    Text(item.isText ? "可修改内容和项目内相对路径" : "二进制文件仅可修改相对路径")
                        .font(.system(size: 11)).foregroundColor(Palette.muted)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("项目内相对路径").font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.muted)
                TextField("relative/path", text: $path)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Palette.text)
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.stroke))
            }
            if item.isText {
                VStack(alignment: .leading, spacing: 5) {
                    Text("内容").font(.system(size: 10.5, weight: .semibold)).foregroundColor(Palette.muted)
                    TextEditor(text: $text)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(Palette.text)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.stroke))
                        .frame(minHeight: 300)
                }
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "lock.fill").foregroundColor(Palette.accent)
                    Text("二进制文件（keystore/证书），内容不可编辑。")
                        .font(.system(size: 11.5)).foregroundColor(Palette.muted)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
            }
            if !localError.isEmpty {
                Text(localError).foregroundColor(Palette.red).font(.system(size: 11))
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                Button("保存") {
                    guard let safe = safeRelative(path) else {
                        localError = "路径不能为空、不能是绝对路径、不能包含 .."
                        return
                    }
                    onSave(EditItem(fileID: item.fileID, path: safe, text: text,
                                    isText: item.isText, isBinary: item.isBinary))
                    dismiss()
                }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(22)
        .background(Palette.bg)
        .preferredColorScheme(.dark)
        .frame(width: 700, height: item.isText ? 540 : 280)
    }
}

@main
struct PrivateConfigToolApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
