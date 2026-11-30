import SwiftUI
import Foundation
import ZIPFoundation

enum ArtifactArchiveService {
    static func extract(zipURL: URL, name: String, id: Int) throws -> URL {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = docs.appendingPathComponent("Artifacts", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let safeName = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let destination = root.appendingPathComponent("\(safeName)-\(id)", isDirectory: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        guard let archive = Archive(url: zipURL, accessMode: .read) else {
            throw NSError(domain: "BuildMonitor.Artifact", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法打开 ZIP 文件。"])
        }
        for entry in archive {
            let components = entry.path.split(separator: "/").map(String.init)
            guard !components.isEmpty, !components.contains(".."), !entry.path.hasPrefix("/") else {
                throw NSError(domain: "BuildMonitor.Artifact", code: 2, userInfo: [NSLocalizedDescriptionKey: "ZIP 中包含不安全的路径，已停止解压。"])
            }
            let target = components.reduce(destination) { $0.appendingPathComponent($1) }
            if entry.type == .directory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                let parent = target.deletingLastPathComponent()
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                _ = try archive.extract(entry, to: target)
            }
        }
        return destination
    }
}

struct ArtifactFileItem: Identifiable {
    let url: URL
    let isDirectory: Bool
    var id: String { url.path }
    var size: Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}

struct ArtifactBrowserView: View {
    let rootURL: URL
    @State private var files: [ArtifactFileItem] = []
    @State private var errorText: String?

    var body: some View {
        List {
            Section {
                ForEach(files) { item in
                    if item.isDirectory {
                        NavigationLink {
                            ArtifactBrowserView(rootURL: item.url)
                        } label: {
                            row(item)
                        }
                    } else {
                        NavigationLink {
                            ArtifactFilePreviewView(fileURL: item.url)
                        } label: {
                            row(item)
                        }
                    }
                }
            } header: {
                Text(rootURL.lastPathComponent)
            }
        }
        .navigationTitle("产物文件")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: rootURL) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .onAppear(perform: load)
    }

    @ViewBuilder private func row(_ item: ArtifactFileItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.isDirectory ? "folder.fill" : fileIcon(item.url))
                .foregroundStyle(item.isDirectory ? Palette.blue : Palette.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.lastPathComponent).font(.system(size: 13, weight: .medium))
                if !item.isDirectory { Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).font(.system(size: 10)).foregroundStyle(Palette.secondary) }
            }
        }
        .motionAppear(0.02)
    }

    private func load() {
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles])
            files = urls.sorted { a, b in
                let ad = (try? a.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let bd = (try? b.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if ad != bd { return ad }
                return a.lastPathComponent.localizedCaseInsensitiveCompare(b.lastPathComponent) == .orderedAscending
            }.map { url in
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return ArtifactFileItem(url: url, isDirectory: isDir)
            }
        } catch { errorText = error.localizedDescription }
    }

    private func fileIcon(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "ipa": return "app.badge"
        case "pdf": return "doc.richtext"
        case "json": return "curlybraces"
        case "txt", "log", "md": return "doc.text"
        case "png", "jpg", "jpeg", "gif", "webp": return "photo"
        case "zip": return "doc.zipper"
        default: return "doc"
        }
    }
}

struct ArtifactFilePreviewView: View {
    let fileURL: URL
    @State private var text: String?
    @State private var previewError: String?
    @State private var fileSize: Int64 = 0

    private var isTextFile: Bool {
        ["txt", "log", "md", "json", "xml", "plist", "yaml", "yml", "swift", "sh", "html", "css"].contains(fileURL.pathExtension.lowercased())
    }

    private var fileTypeLabel: String {
        let ext = fileURL.pathExtension.uppercased()
        return ext.isEmpty ? "文件" : ext + " 文件"
    }

    private var fileIcon: String {
        switch fileURL.pathExtension.lowercased() {
        case "ipa": return "app.badge"
        case "zip": return "doc.zipper"
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "webp": return "photo"
        default: return "doc"
        }
    }

    var body: some View {
        Group {
            if let text {
                ScrollView(showsIndicators: false) {
                    Text(text)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .motionAppear(0.03)
                }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        Spacer(minLength: 28)
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [Palette.blue.opacity(0.13), Color.purple.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 136, height: 136)
                            Circle().stroke(Palette.blue.opacity(0.12), lineWidth: 1).frame(width: 116, height: 116)
                            Image(systemName: fileIcon)
                                .font(.system(size: 48, weight: .medium))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(Palette.blue)
                        }
                        .padding(.top, 16)

                        VStack(spacing: 8) {
                            Text("文件已准备好分享")
                                .font(.system(size: 23, weight: .bold, design: .rounded))
                                .foregroundStyle(Palette.ink)
                            Text(fileURL.lastPathComponent)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Palette.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .textSelection(.enabled)
                            HStack(spacing: 8) {
                                Label(fileTypeLabel, systemImage: "doc")
                                Text("·")
                                Text(ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.secondary)
                            .padding(.top, 2)
                        }
                        .padding(.horizontal, 18)

                        ShareLink(item: fileURL) {
                            HStack(spacing: 12) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 20, weight: .bold))
                                Text("分享文件")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 14, weight: .bold))
                                    .opacity(0.85)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .background(LinearGradient(colors: [Palette.blue, Color(red: 0.32, green: 0.48, blue: 0.96)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: Palette.blue.opacity(0.24), radius: 16, y: 8)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)

                        VStack(spacing: 8) {
                            Text("发送到其他 App，或保存到「文件」")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Palette.secondary)
                            Text("此文件类型不支持在应用内预览，但可以正常导出和分享。")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.secondary.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 22)

                        if let previewError {
                            Text(previewError)
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.danger)
                                .padding(12)
                                .glassCard(14)
                                .padding(.horizontal, 20)
                        }
                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: 420)
                }
            }
        }
        .navigationTitle(fileURL.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: fileURL) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .onAppear(perform: loadFileInfo)
    }

    private func loadFileInfo() {
        fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        guard isTextFile else { return }
        do {
            let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
            guard data.count <= 2_000_000 else {
                previewError = "文件较大，已关闭文本预览以避免内存占用过高。"
                return
            }
            guard let content = String(data: data, encoding: .utf8) else {
                previewError = "无法读取文本编码，仍可通过分享按钮导出文件。"
                return
            }
            text = content
        } catch {
            previewError = "读取文件失败：\(error.localizedDescription)"
        }
    }
}
