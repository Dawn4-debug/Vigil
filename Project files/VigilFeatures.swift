//
//  VigilFeatures.swift
//  Vigil
//
//  New in this revision:
//  - Vision input: ImageStore (downscale + store images on disk), PendingImage,
//    thumbnails, the pending-image strip, and ⌘V paste of images / files.
//  - Model picker: ModelCatalog (cached model lists per provider) used by the composer menu.
//  - Clipboard fallback for selected text (apps that don't expose AX selection).
//  - LLMClient.supportsVision heuristic.
//  - Slash commands (/explain, /fix, /summarize, /rewrite, /translate, /code) & palette.
//
//  Add this file to the Vigil target in Xcode.
//

import SwiftUI
import AppKit
import ImageIO
import Combine
import Carbon.HIToolbox
import ApplicationServices

// MARK: - Image store

/// Attached images are downscaled to <= 1568 px, flattened onto white, saved as JPEG in
/// ~/Library/Application Support/Vigil/images and referenced from messages by file name.
/// Keeping them out of threads.json stops the history file from ballooning.
enum ImageStore {
    static let maxDimension = 1568

    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 60
        return c
    }()

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vigil", isDirectory: true)
            .appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// `lastPathComponent` keeps names from an imported backup from escaping the folder.
    static func url(for name: String) -> URL {
        directory.appendingPathComponent((name as NSString).lastPathComponent)
    }

    static func data(for name: String) -> Data? {
        try? Data(contentsOf: url(for: name))
    }

    static func image(for name: String) -> NSImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let image = NSImage(contentsOf: url(for: name)) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    /// Imports an image file (PNG, JPEG, HEIC, GIF, TIFF, WebP...). Returns the stored file name.
    static func importImage(at url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? maxDimension
        let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? maxDimension
        let target = max(16, min(maxDimension, max(w, h)))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // respects EXIF orientation
            kCGImageSourceThumbnailMaxPixelSize: target
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return save(cg)
    }

    /// Imports an in-memory image (for example a screenshot copied to the clipboard).
    static func importImage(_ image: NSImage) -> String? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return save(cg)
    }

    /// Text found in a stored image, used when the selected model can't see images.
    static func ocrText(for name: String) -> String {
        guard let source = CGImageSourceCreateWithURL(url(for: name) as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "" }
        let text = OCR.recognize(cg).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 20_000 ? String(text.prefix(20_000)) : text
    }

    static func delete(_ names: [String]) {
        for name in names {
            try? FileManager.default.removeItem(at: url(for: name))
            cache.removeObject(forKey: name as NSString)
        }
    }

    private static func save(_ cg: CGImage) -> String? {
        guard let flat = flatten(cg) else { return nil }
        let name = UUID().uuidString + ".jpg"
        let fileURL = url(for: name)
        guard let destination = CGImageDestinationCreateWithURL(fileURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, flat,
                                   [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        return name
    }

    /// Scales down to `maxDimension` and drops alpha (JPEG has none) by drawing over white.
    private static func flatten(_ cg: CGImage) -> CGImage? {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return nil }
        let scale = min(1.0, Double(maxDimension) / Double(max(w, h)))
        let nw = max(1, Int((Double(w) * scale).rounded()))
        let nh = max(1, Int((Double(h) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: nw, height: nh)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: rect)
        return ctx.makeImage()
    }
}

// MARK: - Vision capability (heuristic)

extension LLMClient {
    /// Best guess from the provider and model ID. When it says "no", Vigil falls back to
    /// sending the text found in the image (OCR) instead of the image itself.
    static func supportsVision(provider: Provider, model: String) -> Bool {
        let m = model.lowercased()
        switch provider {
        case .anthropic:
            return true
        case .openai:
            if m.contains("o1-mini") || m.contains("o3-mini") || m.contains("gpt-3.5") || m.contains("instruct") {
                return false
            }
            return ["gpt-4o", "gpt-4.1", "gpt-4.5", "gpt-4-turbo", "gpt-4-vision", "gpt-5", "chatgpt-4o", "o1", "o3", "o4"]
                .contains { m.hasPrefix($0) }
        case .groq:
            return ["llama-4", "scout", "maverick", "vision", "llava"].contains { m.contains($0) }
        case .ollama:
            return ["llava", "vision", "bakllava", "moondream", "minicpm-v", "gemma3", "qwen2.5vl",
                    "qwen2-vl", "qwen3-vl", "llama4", "mistral-small3"].contains { m.contains($0) }
        }
    }
}

// MARK: - Model catalog (powers the composer's model picker)

final class ModelCatalog: ObservableObject {
    static let shared = ModelCatalog()

    @Published private(set) var lists: [Provider: [String]] = [:]
    @Published private(set) var refreshing: Set<Provider> = []
    private var observer: AnyCancellable?

    private init() {
        for provider in Provider.allCases {
            if let saved = UserDefaults.standard.stringArray(forKey: "modelCache.\(provider.rawValue)") {
                lists[provider] = saved
            }
        }
        // The composer reads `configuredModel` straight from UserDefaults. Poking
        // objectWillChange on any defaults change keeps its label current after a pick
        // here or an edit in Settings.
        observer = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Cached models plus whatever is currently configured, so the active one is always listed.
    func models(for provider: Provider) -> [String] {
        var set = Set(lists[provider] ?? [])
        set.insert(provider.configuredModel)
        return set.sorted()
    }

    func store(_ list: [String], for provider: Provider) {
        guard !list.isEmpty else { return }
        let sorted = list.sorted()
        lists[provider] = sorted
        UserDefaults.standard.set(sorted, forKey: "modelCache.\(provider.rawValue)")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "modelCacheDate.\(provider.rawValue)")
    }

    func refresh(_ provider: Provider) {
        guard !refreshing.contains(provider) else { return }
        let key = provider.needsKey ? (Keychain.get(provider.keychainAccount) ?? "") : ""
        if provider.needsKey && key.isEmpty { return }
        refreshing.insert(provider)
        Task {
            let list = try? await LLMClient.listModels(provider: provider, apiKey: key)
            await MainActor.run {
                self.refreshing.remove(provider)
                if let list { self.store(list, for: provider) }
            }
        }
    }

    /// Refreshes any provider whose list is empty or older than an hour (Ollama always,
    /// since local installs change often). Providers without a key are skipped.
    func refreshIfStale() {
        let now = Date().timeIntervalSince1970
        for provider in Provider.allCases {
            let last = UserDefaults.standard.double(forKey: "modelCacheDate.\(provider.rawValue)")
            let empty = lists[provider]?.isEmpty ?? true
            if provider == .ollama || empty || now - last > 3600 {
                refresh(provider)
            }
        }
    }
}

// MARK: - Clipboard fallback for selected text

/// Many apps (Chrome, Electron, Java apps) don't expose their selection through Accessibility.
/// For those, briefly press ⌘C in the frontmost app, read the result, and put the user's
/// previous clipboard back. Needs the Accessibility permission Vigil already asks for.
/// Blocks for at most ~0.3 s, and only runs when the AX route found nothing.
func copySelectionViaClipboard() -> String? {
    guard AXIsProcessTrusted() else { return nil }
    if let front = NSWorkspace.shared.frontmostApplication,
       front.bundleIdentifier == Bundle.main.bundleIdentifier {
        return nil
    }

    let pasteboard = NSPasteboard.general
    let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).map { item in
        item.types.compactMap { type in
            item.data(forType: type).map { (type, $0) }
        }
    }
    let before = pasteboard.changeCount

    // A private event source ignores modifier keys still held from the hotkey (e.g. ⌥).
    guard let source = CGEventSource(stateID: .privateState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else {
        return nil
    }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)

    var waited = 0.0
    while pasteboard.changeCount == before && waited < 0.3 {
        Thread.sleep(forTimeInterval: 0.01)
        waited += 0.01
    }
    guard pasteboard.changeCount != before else { return nil }   // nothing was selected

    let text = pasteboard.string(forType: .string)

    pasteboard.clearContents()
    let items: [NSPasteboardItem] = saved.map { pairs in
        let item = NSPasteboardItem()
        for (type, data) in pairs { item.setData(data, forType: type) }
        return item
    }
    if !items.isEmpty { pasteboard.writeObjects(items) }

    let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
}

// MARK: - Slash commands

struct SlashCommand: Identifiable, Equatable {
    let command: String
    let title: String
    let summary: String
    let prefix: String
    var id: String { command }

    static let all: [SlashCommand] = [
        SlashCommand(command: "/explain", title: "Explain", summary: "Clear breakdown of a concept or snippet", prefix: "Explain this clearly and step by step:"),
        SlashCommand(command: "/fix", title: "Fix & Debug", summary: "Spot bugs, edge cases, and fixes", prefix: "Find and fix issues in this, and explain why:"),
        SlashCommand(command: "/summarize", title: "Summarize", summary: "Concise key takeaways", prefix: "Summarize the key points concisely:"),
        SlashCommand(command: "/rewrite", title: "Rewrite", summary: "Sharper phrasing, same meaning", prefix: "Rewrite this to be clearer and more natural:"),
        SlashCommand(command: "/translate", title: "Translate", summary: "Translate to English", prefix: "Translate this faithfully to English:"),
        SlashCommand(command: "/code", title: "Code", summary: "Clean implementation with notes", prefix: "Write clean, idiomatic code for this:")
    ]

    static func matching(query: String) -> [SlashCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("/") else { return [] }
        let token = trimmed.split(separator: " ", maxSplits: 1).first.map(String.init) ?? trimmed
        if token == "/" { return all }
        return all.filter { $0.command.hasPrefix(token) }
    }

    static func expandIfMatched(in text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return text }
        let parts = trimmed.split(separator: " ", maxSplits: 1)
        let cmd = String(parts[0]).lowercased()
        let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        guard let match = all.first(where: { $0.command == cmd }) else { return text }
        return rest.isEmpty ? match.prefix + "\n\n" : "\(match.prefix)\n\n\"\"\"\n\(rest)\n\"\"\""
    }
}

struct SlashCommandPalette: View {
    let commands: [SlashCommand]
    let onSelect: (SlashCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(commands) { item in
                Button {
                    onSelect(item)
                } label: {
                    HStack(spacing: 10) {
                        Text(item.command)
                            .font(.system(size: VType.caption, weight: .semibold, design: .monospaced))
                            .foregroundColor(Gotham.brass)
                            .frame(width: 82, alignment: .leading)
                        Text(item.summary)
                            .font(.system(size: VType.small))
                            .foregroundColor(Gotham.text.opacity(0.88))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vigilSurface(radius: 14, fill: 0.08)
    }
}

// MARK: - Pending images (composer)

struct PendingImage: Identifiable, Equatable {
    let id = UUID()
    let fileName: String
    /// Text found in the image, used when the model can't see images.
    let ocr: String
}

struct ImageThumb: View {
    let fileName: String
    var width: CGFloat = 56
    var height: CGFloat = 56
    var fill: Bool = true
    var onRemove: (() -> Void)? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Group {
            if let image = ImageStore.image(for: fileName) {
                if fill {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: width, maxHeight: height)
                }
            } else {
                ZStack {
                    Color.white.opacity(0.06)
                    Image(systemName: "photo").foregroundColor(Gotham.muted)
                }
                .frame(width: width, height: height)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Gotham.hairline, lineWidth: 1))
        .overlay(alignment: .topTrailing) { removeButton }
    }

    @ViewBuilder
    private var removeButton: some View {
        if let onRemove {
            Button(action: onRemove) {
                ZStack {
                    Circle().fill(Color.black.opacity(0.65))
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .padding(3)
            .accessibilityLabel("Remove image")
        }
    }
}

struct PendingImageStrip: View {
    let images: [PendingImage]
    let visionOK: Bool
    let onRemove: (PendingImage) -> Void

    private var hasText: Bool { images.contains { !$0.ocr.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images) { image in
                        ImageThumb(fileName: image.fileName, onRemove: { onRemove(image) })
                    }
                }
                .padding(.top, 2)
            }
            if !visionOK {
                Text(hasText
                     ? "This model can't see images, so Vigil will send the text found in them. Pick a vision model to send the image itself."
                     : "This model can't see images and no text was found in them. Pick a vision model to send them.")
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vigilSurface(radius: 14, fill: 0.06)
    }
}

// MARK: - ⌘V interception (images and files from the clipboard)

/// Watches ⌘V for the window it lives in. If `onPaste` returns true the event is consumed;
/// otherwise normal text paste proceeds untouched.
struct PasteInterceptor: NSViewRepresentable {
    let onPaste: () -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.onPaste = onPaste
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.onPaste = onPaste
    }

    final class MonitorView: NSView {
        var onPaste: (() -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                      event.charactersIgnoringModifiers == "v" else { return event }
                return (self.onPaste?() ?? false) ? nil : event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}


