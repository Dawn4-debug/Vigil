//
//  Models.swift
//  Vigil
//
//  Data types, preferences, design tokens and shared app state.
//
//  CHANGES IN THIS REVISION
//  - Selection capture moved out of initializeIfNeeded (see pendingSelection).
//  - axTrusted refreshes whenever the app becomes active.
//  - themeVersion: bumps when any appearance preference changes so views can refresh live.
//  - Stop/cancel no longer shows an error or triggers the Ollama fallback.
//  - Request token prevents an old stream from clobbering a newer one.
//  - Retry re-runs the existing user message (no duplicate text, keeps attachment).
//  - Streaming chunks are batched (~40 ms) to avoid re-rendering markdown per token.
//  - Context budget: oldest turns are dropped when the history gets too large.
//  - The user's message is saved before the reply starts (nothing lost on quit).
//  - Real auto-titling using the first exchange.
//  - Removed dead code: Attachment, attachment, openToken, isPinned, modalOpen.
//  - Added JSON backup & restore (`VigilBackup`, `exportBackupJSON()`, `restoreBackupJSON(_:)`).
//  - Added vision attachments (`imageNames`, `imageOCR`), edit & resend, and clipboard selection fallback.
//  - Added custom Ollama host URL, per-thread persona/temperature overrides, and slash command expansion.
//
//  NEW IN THIS REVISION
//  - Per-thread model: each thread remembers its provider + model (`providerOverride`, `modelOverride`).
//    New threads start from the last model you picked. Legacy threads are pinned on their next send.
//  - Context trimming is now visible: `contextCutoff(provider:)` says where the model's window starts.
//    The same function decides what is sent, so the notice can never disagree with the request.
//  - Rename thread (`renameThread`); a manual title is never overwritten by auto-title or edit & resend.
//  - Regenerate keeps earlier replies (`Message.versions`, `selectVersion`). A failed or stopped
//    regeneration falls back to the previous reply instead of losing it.
//  - Edit & resend can be undone (`editUndo`, `undoEdit()`), including the removed replies.
//  - Streaming is per thread. You can start, open or delete other threads while a reply runs.
//    `isStreaming` now means "the thread on screen is streaming"; `anyStreaming` covers all threads.
//

import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox
import ApplicationServices

// MARK: - Providers

enum Provider: String, CaseIterable, Codable, Identifiable {
    case groq = "Groq"
    case openai = "OpenAI"
    case anthropic = "Anthropic"
    case ollama = "Ollama"

    var id: String { rawValue }

    var defaultModel: String {
        switch self {
        case .groq: return "openai/gpt-oss-20b"
        case .openai: return "gpt-4o-mini"
        case .anthropic: return "claude-sonnet-5-5"
        case .ollama: return "llama3"
        }
    }

    var endpoint: String {
        switch self {
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .anthropic: return "https://api.anthropic.com/v1/messages"
        case .ollama: return "\(Prefs.ollamaHost)/v1/chat/completions"
        }
    }

    var needsKey: Bool { self != .ollama }
    var keychainAccount: String { "apikey.\(rawValue)" }
    var modelKey: String { "model.\(rawValue)" }

    var keyHint: String {
        switch self {
        case .groq: return "gsk_…"
        case .openai: return "sk-…"
        case .anthropic: return "sk-ant-…"
        case .ollama: return ""
        }
    }

    var configuredModel: String {
        let stored = UserDefaults.standard.string(forKey: modelKey) ?? ""
        return stored.isEmpty ? defaultModel : stored
    }
}

// MARK: - Hotkey presets

enum HotKeyPreset: String, CaseIterable, Identifiable {
    case optSpace = "⌥ Space"
    case ctrlSpace = "⌃ Space"
    case ctrlOptSpace = "⌃⌥ Space"
    case cmdShiftSpace = "⌘⇧ Space"

    var id: String { rawValue }
    var keyCode: UInt32 { UInt32(kVK_Space) }
    var modifiers: UInt32 {
        switch self {
        case .optSpace: return UInt32(optionKey)
        case .ctrlSpace: return UInt32(controlKey)
        case .ctrlOptSpace: return UInt32(controlKey | optionKey)
        case .cmdShiftSpace: return UInt32(cmdKey | shiftKey)
        }
    }
}

// MARK: - Appearance, theme presets, fonts & notifications

enum ColorModeChoice: String, CaseIterable, Identifiable {
    case system = "System"
    case dark = "Dark"
    case light = "Light"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum ThemePreset: String, CaseIterable, Identifiable {
    case obsidian = "Obsidian"
    case brassStudio = "Brass Studio"
    case nordicIce = "Nordic Ice"
    case emberNight = "Ember Night"

    var id: String { rawValue }

    var topHex: String {
        switch self {
        case .obsidian: return "#15171B"
        case .brassStudio: return "#1A1611"
        case .nordicIce: return "#101720"
        case .emberNight: return "#1C1311"
        }
    }

    var bottomHex: String {
        switch self {
        case .obsidian: return "#0A0B0D"
        case .brassStudio: return "#0D0B08"
        case .nordicIce: return "#070B10"
        case .emberNight: return "#0E0807"
        }
    }
}

enum UIFontChoice: String, CaseIterable, Identifiable {
    case system = "System"
    case serif = "Serif"
    case rounded = "Rounded"
    case monospaced = "Monospaced"

    var id: String { rawValue }

    var fontDesign: Font.Design {
        switch self {
        case .system: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .monospaced: return .monospaced
        }
    }
}

enum CompletionNotifyMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case unfocused = "Only when unfocused"
    case always = "Always"

    var id: String { rawValue }
}

enum NotificationSoundChoice: String, CaseIterable, Identifiable {
    case none = "None"
    case `default` = "Default"
    case glass = "Glass"
    case pop = "Pop"

    var id: String { rawValue }
}

// MARK: - Persona, length, accent

enum Persona: String, CaseIterable, Codable, Identifiable {

    case standard = "Standard"
    case coder = "Coder"
    case editor = "Editor"
    case translator = "Translator"
    case concise = "Concise"
    case custom = "Custom"

    var id: String { rawValue }

    var prompt: String {
        switch self {
        case .standard:
            return "You are Vigil, a fast, helpful macOS AI assistant. Provide clear, conversational, well-structured, and detailed answers, and always refer to yourself as Vigil rather than another assistant name."
        case .coder:
            return "You are Vigil, an expert software engineer. Give correct, idiomatic code in fenced blocks with the language tag, explain only what is non-obvious, and point out edge cases and likely bugs."
        case .editor:
            return "You are Vigil, a careful editor. Improve clarity, grammar and flow while preserving the author's voice and meaning. When rewriting, return the revised text first, then a short list of notable changes."
        case .translator:
            return "You are Vigil, a precise translator. Translate faithfully, preserve tone and formatting, and keep proper nouns. If the target language isn't specified, translate to English; if the text is already English, ask which language is wanted."
        case .concise:
            return "You are Vigil, a concise assistant. Answer in as few words as possible without losing accuracy. No preamble."
        case .custom:
            return ""
        }
    }
}

enum ResponseLength: String, CaseIterable, Identifiable {
    case brief = "Brief"
    case balanced = "Balanced"
    case detailed = "Detailed"

    var id: String { rawValue }

    var instruction: String? {
        switch self {
        case .brief: return "Keep answers brief: a few sentences unless the user asks for more."
        case .balanced: return nil
        case .detailed: return "Be thorough and detailed. Include reasoning, examples and edge cases where useful."
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case brass = "Brass"
    case ice = "Ice"
    case ember = "Ember"
    case blue = "Blue"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .brass: return Color(red: 0.812, green: 0.694, blue: 0.455)
        case .ice: return Color(red: 0.553, green: 0.718, blue: 0.851)
        case .ember: return Color(red: 0.925, green: 0.545, blue: 0.337)
        case .blue: return Color(red: 0.25, green: 0.54, blue: 0.96)
        }
    }

    static var current: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accent") ?? "") ?? .brass
    }
}

// MARK: - Color hex helpers

func colorFromHex(_ hex: String) -> Color? {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
    let r = Double((value & 0xFF0000) >> 16) / 255.0
    let g = Double((value & 0x00FF00) >> 8) / 255.0
    let b = Double(value & 0x0000FF) / 255.0
    return Color(red: r, green: g, blue: b)
}

func hexFromColor(_ color: Color) -> String {
    let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
    let r = Int(round(max(0, min(1, nsColor.redComponent)) * 255))
    let g = Int(round(max(0, min(1, nsColor.greenComponent)) * 255))
    let b = Int(round(max(0, min(1, nsColor.blueComponent)) * 255))
    return String(format: "#%02X%02X%02X", r, g, b)
}

// MARK: - Preferences (read from anywhere)

enum Prefs {
    private static var defaults: UserDefaults { .standard }
    static let defaultOllamaHost = "http://localhost:11434"

    private static let backupKeys: [String] = [
        "activeProvider", "hotkey", "showMetricsBadge", "onboardingDone",
        "colorMode", "themePreset", "accent", "backgroundHex", "foregroundHex",
        "uiFont", "textSize", "completionNotify", "dotNotifications",
        "notificationSound", "autoReadReplies", "persona", "length",
        "customPrompt", "customTemp", "temperature", "maxTokens",
        "fallbackLocal", "autoTitle", "clipboardFallback", "ollamaHost",
        "model.Groq", "model.OpenAI", "model.Anthropic", "model.Ollama"
    ]

    static var persona: Persona { Persona(rawValue: defaults.string(forKey: "persona") ?? "") ?? .standard }
    static var length: ResponseLength { ResponseLength(rawValue: defaults.string(forKey: "length") ?? "") ?? .balanced }
    static var customPrompt: String { defaults.string(forKey: "customPrompt") ?? "" }
    static var customTemp: Bool { defaults.bool(forKey: "customTemp") }
    static var temperature: Double { defaults.object(forKey: "temperature") as? Double ?? 0.7 }
    static var maxTokens: Int { defaults.integer(forKey: "maxTokens") }
    static var fallbackLocal: Bool { defaults.bool(forKey: "fallbackLocal") }
    static var autoTitle: Bool { defaults.object(forKey: "autoTitle") as? Bool ?? true }
    static var clipboardFallback: Bool { defaults.object(forKey: "clipboardFallback") as? Bool ?? true }
    static var hotkey: HotKeyPreset { HotKeyPreset(rawValue: defaults.string(forKey: "hotkey") ?? "") ?? .optSpace }

    static var ollamaHost: String {
        let raw = (defaults.string(forKey: "ollamaHost") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return defaultOllamaHost }
        var normalized = raw
        while normalized.hasSuffix("/") { normalized.removeLast() }
        if normalized.hasSuffix("/v1") { normalized.removeLast(3) }
        return normalized.isEmpty ? defaultOllamaHost : normalized
    }

    // Appearance & UI
    static var colorMode: ColorModeChoice { ColorModeChoice(rawValue: defaults.string(forKey: "colorMode") ?? "") ?? .dark }
    static var themePreset: ThemePreset { ThemePreset(rawValue: defaults.string(forKey: "themePreset") ?? "") ?? .obsidian }
    static var uiFont: UIFontChoice { UIFontChoice(rawValue: defaults.string(forKey: "uiFont") ?? "") ?? .system }
    static var backgroundHex: String {
        let s = defaults.string(forKey: "backgroundHex") ?? ""
        return s.isEmpty ? themePreset.bottomHex : s
    }
    static var foregroundHex: String {
        let s = defaults.string(forKey: "foregroundHex") ?? ""
        return s.isEmpty ? "#E8E8EC" : s
    }

    // Notifications & Voice
    static var completionNotify: CompletionNotifyMode {
        CompletionNotifyMode(rawValue: defaults.string(forKey: "completionNotify") ?? "") ?? .unfocused
    }
    static var dotNotifications: Bool {
        defaults.object(forKey: "dotNotifications") as? Bool ?? true
    }
    static var notificationSound: NotificationSoundChoice {
        NotificationSoundChoice(rawValue: defaults.string(forKey: "notificationSound") ?? "") ?? .default
    }
    static var autoReadReplies: Bool {
        defaults.bool(forKey: "autoReadReplies")
    }
    static var showMetricsBadge: Bool {
        defaults.object(forKey: "showMetricsBadge") as? Bool ?? true
    }

    static func systemPrompt(for personaOverride: Persona? = nil) -> String {
        let effectivePersona = personaOverride ?? persona
        var prompt = effectivePersona.prompt
        if effectivePersona == .custom {
            let custom = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            prompt = custom.isEmpty ? Persona.standard.prompt : custom
        }
        if let extra = length.instruction { prompt += "\n\n" + extra }
        return prompt
    }

    static var systemPrompt: String {
        systemPrompt(for: nil)
    }

    static func exportDictionary() -> [String: String] {
        var dict: [String: String] = [:]
        for key in backupKeys {
            if let value = defaults.object(forKey: key) {
                dict[key] = "\(value)"
            }
        }
        return dict
    }

    static func importDictionary(_ dict: [String: String]) {
        for key in backupKeys {
            guard let raw = dict[key] else { continue }
            switch key {
            case "showMetricsBadge", "onboardingDone", "customTemp",
                 "fallbackLocal", "autoTitle", "dotNotifications", "autoReadReplies", "clipboardFallback":
                if raw == "true" || raw == "1" { defaults.set(true, forKey: key) }
                else if raw == "false" || raw == "0" { defaults.set(false, forKey: key) }
            case "textSize", "temperature":
                if let dbl = Double(raw) { defaults.set(dbl, forKey: key) }
            case "maxTokens":
                if let intVal = Int(raw) { defaults.set(intVal, forKey: key) }
            default:
                defaults.set(raw, forKey: key)
            }
        }
        HotKeyManager.shared.register(hotkey)
    }
}

// MARK: - Messages, threads & JSON backup

/// One answer to a question. Regenerating keeps the earlier answers as extra versions.
struct ReplyVersion: Codable, Equatable {
    var text: String
    var info: String? = nil
}

struct Message: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    let isUser: Bool
    var date: Date? = Date()
    var error: String? = nil
    var info: String? = nil
    var attachmentName: String? = nil
    var attachmentText: String? = nil
    /// File names inside ImageStore (Application Support/Vigil/images).
    var imageNames: [String]? = nil
    /// Text found in the images, used when the model can't see images.
    var imageOCR: String? = nil
    /// All answers to the same question, oldest first. nil for a reply that was never regenerated.
    /// `text` and `info` always show the entry at `versionIndex`.
    var versions: [ReplyVersion]? = nil
    var versionIndex: Int? = nil
}

extension Message {
    /// How many finished versions the switcher can page through (0 or 1 means: no switcher).
    var versionCount: Int { finishedVersions.count }

    /// Versions that actually contain an answer. A slot that is still empty, or that holds a failed
    /// reply, is left out.
    var finishedVersions: [ReplyVersion] {
        var list = versions ?? []
        if error != nil {
            if let i = versionIndex, list.indices.contains(i) { list.remove(at: i) }
        } else if let i = versionIndex, list.indices.contains(i) {
            list[i] = ReplyVersion(text: text, info: info)
        } else if list.isEmpty {
            list = [ReplyVersion(text: text, info: info)]
        }
        return list.filter { !$0.text.isEmpty }
    }

    /// Copies the visible text back into its slot in `versions`.
    mutating func syncVersion() {
        guard error == nil, var list = versions, let i = versionIndex, list.indices.contains(i) else { return }
        list[i] = ReplyVersion(text: text, info: info)
        versions = list
    }

    /// The form of this message that is safe to keep. A reply that failed or came back empty falls back
    /// to the newest earlier version; with no earlier version there is nothing to keep (nil).
    func settled() -> Message? {
        if isUser { return self }
        if error == nil && !text.isEmpty {
            var copy = self
            copy.syncVersion()
            return copy
        }
        let finished = finishedVersions
        guard let last = finished.last else { return nil }
        var copy = self
        copy.text = last.text
        copy.info = last.info
        copy.error = nil
        copy.versions = finished
        copy.versionIndex = finished.count - 1
        return copy
    }
}

struct ChatThread: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var messages: [Message]
    var updatedAt: Date
    var pinned: Bool? = nil
    var autoTitled: Bool? = nil
    var personaOverride: Persona? = nil
    var temperatureOverride: Double? = nil
    /// The model this conversation uses. Set when you pick one, or on the first send.
    var providerOverride: Provider? = nil
    var modelOverride: String? = nil
    /// True once the user typed a title, so nothing overwrites it.
    var userRenamed: Bool? = nil
}

struct VigilBackup: Codable, Equatable {
    var schemaVersion: Int = 1
    var exportedAt: Date = Date()
    var threads: [ChatThread]
    var preferences: [String: String]
}

func isPlaceholder(_ message: Message) -> Bool {
    !message.isUser &&
    (message.text == "Systems online. Awaiting command." || message.text == "Thread cleared. Ready.")
}

// MARK: - Streaming chunk buffer

/// Collects streamed tokens so the UI updates ~25x/second instead of once per token.
final class ChunkBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = ""
    private var flushScheduled = false

    /// Returns true when the caller should schedule a flush.
    func add(_ chunk: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pending += chunk
        if flushScheduled { return false }
        flushScheduled = true
        return true
    }

    func drain() -> String {
        lock.lock()
        defer { lock.unlock() }
        let out = pending
        pending = ""
        flushScheduled = false
        return out
    }
}

// MARK: - Shared state

final class AppState: ObservableObject {
    static let shared = AppState()

    static func timeBasedGreeting() -> (title: String, subtitle: String) {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<5:
            return ("Hello, night owl 🦉", "Burning the midnight oil. What are we working on?")
        case 5..<9:
            return ("Hello, early riser 🐦", "Fresh morning, clear mind. How can Vigil help?")
        case 9..<12:
            return ("Good morning ☀️", "Ready when you are. Ask anything or paste text.")
        case 12..<17:
            return ("Good afternoon 🌤️", "Need a quick answer, summary, or code check?")
        case 17..<21:
            return ("Good evening 🌅", "Winding down or wrapping up tasks? Let's dive in.")
        default:
            return ("Hello, night owl 🦉", "Late-night session underway. What's on your mind?")
        }
    }

    /// A request that is running for one thread. Several threads can stream at the same time.
    private struct StreamHandle {
        let requestID: UUID
        let replyID: UUID
        var task: Task<Void, Never>?
    }

    /// Snapshot taken by "edit & resend" so the edit can be undone.
    struct EditUndo {
        let threadID: UUID
        let messages: [Message]
        let title: String?
        let autoTitled: Bool?
    }

    /// Threads that have a reply streaming right now.
    @Published private(set) var streamingThreadIDs: Set<UUID> = []
    /// Threads that finished a reply while you were looking at something else.
    @Published private(set) var unreadThreadIDs: Set<UUID> = []

    @Published var unread = false
    @Published var popoverVisible = false
    @Published var axTrusted = AXIsProcessTrusted()
    @Published var isTemporaryChat = false

    /// Set after "edit & resend"; cleared when you send something else or leave the thread.
    @Published private(set) var editUndo: EditUndo?

    /// Per-thread overrides for the active conversation (or temporary chat).
    @Published var threadPersonaOverride: Persona? = nil
    @Published var threadTemperatureOverride: Double? = nil
    @Published var threadProviderOverride: Provider? = nil
    @Published var threadModelOverride: String? = nil

    /// Text selected in another app, captured BEFORE the popover took focus.
    /// ContentView consumes it with `consumePendingSelection()`.
    @Published var pendingSelection: String?

    /// Bumps whenever an appearance preference changes. Apply `.id(appState.themeVersion)`
    /// to the visual subtree so Gotham.* / Theme values are re-read.
    @Published var themeVersion = 0

    // Shared conversation state across compact and full windows
    @Published var messages: [Message] = [Message(text: "Systems online. Awaiting command.", isUser: false)]
    @Published var threads: [ChatThread] = []
    @Published var currentID = UUID()

    /// The thread on screen has a reply streaming.
    var isStreaming: Bool { streamingThreadIDs.contains(currentID) }
    /// Any thread has a reply streaming (menu bar icon, restore backup).
    var anyStreaming: Bool { !streamingThreadIDs.isEmpty }
    /// You can leave the current thread unless it is a temporary chat that is still streaming
    /// (a temporary chat has nowhere to keep a background reply).
    var canSwitchThreads: Bool { !(isTemporaryChat && isStreaming) }

    private var streams: [UUID: StreamHandle] = [:]
    private var initialized = false
    private var themeSignature = ""
    private var observers = Set<AnyCancellable>()
    private static let currentKey = "VigilCurrentThread"

    /// Rough character budget for what we send to the model (~12k tokens).
    private static let contextCharBudget = 48_000

    private static let themeKeys = ["colorMode", "themePreset", "accent", "backgroundHex",
                                    "foregroundHex", "uiFont", "textSize"]

    private static func currentThemeSignature() -> String {
        themeKeys
            .map { "\($0)=\(UserDefaults.standard.object(forKey: $0).map { "\($0)" } ?? "")" }
            .joined(separator: "|")
    }

    private init() {
        themeSignature = Self.currentThemeSignature()

        NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let signature = Self.currentThemeSignature()
                if signature != self.themeSignature {
                    self.themeSignature = signature
                    self.themeVersion += 1
                }
            }
            .store(in: &observers)

        NotificationCenter.default
            .publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshAccessibility() }
            .store(in: &observers)
    }

    var visibleMessages: [Message] {
        messages.filter { !isPlaceholder($0) }
    }

    var recentUserPrompts: [String] {
        let savedPrompts = threads.flatMap { $0.messages.filter { $0.isUser }.map { $0.text } }
        let currentPrompts = messages.filter { $0.isUser }.map { $0.text }
        var seen = Set<String>()
        var result: [String] = []
        for item in (currentPrompts + savedPrompts).reversed() {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("Attached "), !trimmed.hasPrefix("Attached:") else { continue }
            if seen.insert(trimmed).inserted {
                result.append(trimmed)
                if result.count >= 40 { break }
            }
        }
        return result
    }

    // MARK: Per-thread settings

    func setThreadPersonaOverride(_ persona: Persona?) {
        threadPersonaOverride = persona
        if !isTemporaryChat, let idx = threads.firstIndex(where: { $0.id == currentID }) {
            threads[idx].personaOverride = persona
            persist()
        }
    }

    func setThreadTemperatureOverride(_ temp: Double?) {
        threadTemperatureOverride = temp
        if !isTemporaryChat, let idx = threads.firstIndex(where: { $0.id == currentID }) {
            threads[idx].temperatureOverride = temp
            persist()
        }
    }

    /// The model this thread uses for `provider`: the thread's own pick if it has one for that provider,
    /// otherwise the model configured in Settings.
    func effectiveModel(for provider: Provider) -> String {
        if threadProviderOverride == provider, let model = threadModelOverride, !model.isEmpty {
            return model
        }
        return provider.configuredModel
    }

    /// Pins this thread to a provider and model.
    func setThreadModel(provider: Provider, model: String) {
        threadProviderOverride = provider
        threadModelOverride = model
        if !isTemporaryChat, let idx = threads.firstIndex(where: { $0.id == currentID }) {
            threads[idx].providerOverride = provider
            threads[idx].modelOverride = model
            persist()
        }
    }

    private func syncThreadOverrides(from thread: ChatThread?) {
        threadPersonaOverride = thread?.personaOverride
        threadTemperatureOverride = thread?.temperatureOverride
        threadProviderOverride = thread?.providerOverride
        threadModelOverride = thread?.modelOverride
    }

    func refreshAccessibility() {
        let trusted = AXIsProcessTrusted()
        if trusted != axTrusted { axTrusted = trusted }
    }

    /// Call from the menu bar controller / hotkey BEFORE showing the popover,
    /// while the other app still has focus.
    func captureSelectionFromFrontApp() {
        refreshAccessibility()
        guard axTrusted else { return }
        let captured = getSystemSelectedText() ?? (Prefs.clipboardFallback ? copySelectionViaClipboard() : nil)
        if let text = captured?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            pendingSelection = text
        }
    }

    func consumePendingSelection() -> String? {
        defer { pendingSelection = nil }
        return pendingSelection
    }

    /// Loads saved threads once. `prefillInput` is kept for source compatibility with the
    /// old ContentView; it receives any selection captured before the popover opened.
    func initializeIfNeeded(prefillInput: ((String) -> Void)? = nil) {
        refreshAccessibility()

        if !initialized {
            initialized = true
            if let saved = ThreadStore.load() {
                threads = saved
                if let idStr = UserDefaults.standard.string(forKey: Self.currentKey),
                   let id = UUID(uuidString: idStr),
                   let current = saved.first(where: { $0.id == id }) {
                    currentID = current.id
                    messages = current.messages
                    syncThreadOverrides(from: current)
                } else if let first = saved.first {
                    currentID = first.id
                    messages = first.messages
                    syncThreadOverrides(from: first)
                }
            }
        }

        if let prefillInput, let selection = consumePendingSelection() {
            prefillInput(selection)
        }
    }

    // MARK: Threads & Backup

    private static func makeTitle(from messages: [Message]) -> String {
        guard let first = messages.first(where: { $0.isUser }) else { return "New Conversation" }
        var title = first.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return "New Conversation" }
        if title.count > 44 { title = String(title.prefix(44)) + "…" }
        return title
    }

    /// What goes to disk: errors and empty replies are dropped, and a reply that failed while being
    /// regenerated is replaced by the reply it was meant to replace.
    private func persistableThreads() -> [ChatThread] {
        threads.map { thread in
            var copy = thread
            copy.messages = thread.messages.compactMap { $0.settled() }
            return copy
        }
    }

    private func persist() {
        ThreadStore.save(persistableThreads())
    }

    /// Copies the conversation on screen into `threads` and writes it out.
    /// A reply that is still streaming stays in memory so it can keep updating in the background.
    func saveThread() {
        guard !isTemporaryChat else { return }
        let liveReply = streams[currentID]?.replyID
        let cleanMessages = messages.compactMap { message -> Message? in
            message.id == liveReply ? message : message.settled()
        }
        guard cleanMessages.contains(where: { !isPlaceholder($0) }) else { return }
        if let idx = threads.firstIndex(where: { $0.id == currentID }) {
            threads[idx].messages = cleanMessages
            threads[idx].updatedAt = Date()
            threads[idx].personaOverride = threadPersonaOverride
            threads[idx].temperatureOverride = threadTemperatureOverride
            threads[idx].providerOverride = threadProviderOverride
            threads[idx].modelOverride = threadModelOverride
        } else {
            threads.append(ChatThread(id: currentID,
                                      title: Self.makeTitle(from: cleanMessages),
                                      messages: cleanMessages,
                                      updatedAt: Date(),
                                      personaOverride: threadPersonaOverride,
                                      temperatureOverride: threadTemperatureOverride,
                                      providerOverride: threadProviderOverride,
                                      modelOverride: threadModelOverride))
        }
        UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
        persist()
    }

    func exportBackupJSON() -> Data? {
        saveThread()
        let backup = VigilBackup(
            threads: persistableThreads(),
            preferences: Prefs.exportDictionary()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(backup)
    }

    @discardableResult
    func restoreBackupJSON(_ data: Data) -> Result<Int, Error> {
        guard !anyStreaming else {
            return .failure(NSError(domain: "com.vigil.backup", code: 1,
                                    userInfo: [NSLocalizedDescriptionKey: "Finish or stop the active replies before restoring a backup."]))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let backup = try decoder.decode(VigilBackup.self, from: data)
            Prefs.importDictionary(backup.preferences)

            var merged = threads
            for incoming in backup.threads {
                if let idx = merged.firstIndex(where: { $0.id == incoming.id }) {
                    if incoming.updatedAt >= merged[idx].updatedAt {
                        merged[idx] = incoming
                    }
                } else {
                    merged.append(incoming)
                }
            }
            threads = merged.sorted { $0.updatedAt > $1.updatedAt }
            persist()
            ThreadStore.flush()

            if let first = threads.first {
                clearEditUndo()
                isTemporaryChat = false
                currentID = first.id
                messages = first.messages
                syncThreadOverrides(from: first)
                unreadThreadIDs.remove(first.id)
                UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
            }
            themeVersion += 1
            return .success(backup.threads.count)
        } catch {
            return .failure(error)
        }
    }

    func startNewThread() {
        guard canSwitchThreads else { return }
        clearEditUndo()
        saveThread()
        isTemporaryChat = false
        syncThreadOverrides(from: nil)
        currentID = UUID()
        messages = [Message(text: "Thread cleared. Ready.", isUser: false)]
        UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
    }

    func toggleTemporaryChat() {
        guard canSwitchThreads else { return }
        clearEditUndo()
        if isTemporaryChat {
            isTemporaryChat = false
            syncThreadOverrides(from: nil)
            currentID = UUID()
            messages = [Message(text: "Thread cleared. Ready.", isUser: false)]
            UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
        } else {
            saveThread()
            isTemporaryChat = true
            syncThreadOverrides(from: nil)
            currentID = UUID()
            messages = [Message(text: "Thread cleared. Ready.", isUser: false)]
        }
    }

    func openThread(_ thread: ChatThread) {
        guard canSwitchThreads || thread.id == currentID else { return }
        if thread.id != currentID || isTemporaryChat {
            clearEditUndo()
            saveThread()
            isTemporaryChat = false
            let latest = threads.first(where: { $0.id == thread.id }) ?? thread
            currentID = latest.id
            messages = latest.messages
            syncThreadOverrides(from: latest)
            unreadThreadIDs.remove(latest.id)
            UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
        }
    }

    func deleteThread(_ thread: ChatThread) {
        cancelStream(thread: thread.id)
        if thread.id == currentID { clearEditUndo() }
        ImageStore.delete(thread.messages.flatMap { $0.imageNames ?? [] })
        threads.removeAll { $0.id == thread.id }
        unreadThreadIDs.remove(thread.id)
        if thread.id == currentID {
            syncThreadOverrides(from: nil)
            currentID = UUID()
            messages = [Message(text: "Thread cleared. Ready.", isUser: false)]
            UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
        }
        persist()
    }

    func clearAllThreads() {
        for id in Array(streams.keys) { cancelStream(thread: id) }
        clearEditUndo()
        ImageStore.delete((threads.flatMap { $0.messages } + messages).flatMap { $0.imageNames ?? [] })
        threads.removeAll()
        unreadThreadIDs.removeAll()
        syncThreadOverrides(from: nil)
        currentID = UUID()
        messages = [Message(text: "Thread cleared. Ready.", isUser: false)]
        UserDefaults.standard.set(currentID.uuidString, forKey: Self.currentKey)
        persist()
    }

    func togglePin(_ thread: ChatThread) {
        guard let idx = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        threads[idx].pinned = !(threads[idx].pinned ?? false)
        persist()
    }

    /// Gives a saved thread a title of the user's choosing. Auto-titling and edit & resend leave it alone.
    func renameThread(_ thread: ChatThread, to newTitle: String) {
        let trimmed = newTitle
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        threads[idx].title = trimmed.count > 80 ? String(trimmed.prefix(80)) : trimmed
        threads[idx].userRenamed = true
        threads[idx].autoTitled = true
        persist()
    }

    func exportCurrentThreadMarkdown() -> String {
        let title = threads.first(where: { $0.id == currentID })?.title ?? "Vigil Conversation"
        var lines = ["# \(title)\n"]
        for msg in visibleMessages where msg.error == nil {
            let speaker = msg.isUser ? "**You**" : "**Vigil**"
            lines.append("\(speaker)\n\n\(msg.text)\n\n---\n")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Streaming control

    /// Stops the reply that is streaming in the thread on screen.
    func stopStream() {
        stopStream(thread: currentID)
    }

    /// Ends a request without touching the conversation.
    private func cancelStream(thread tid: UUID) {
        guard let handle = streams[tid] else { return }
        streams[tid] = nil                 // late callbacks from the old task are ignored
        streamingThreadIDs.remove(tid)
        handle.task?.cancel()
    }

    private func stopStream(thread tid: UUID) {
        guard let handle = streams[tid] else { return }
        cancelStream(thread: tid)
        if tid == currentID {
            Self.settleStoppedReply(in: &messages, replyID: handle.replyID)
            saveThread()
        } else if let t = threads.firstIndex(where: { $0.id == tid }) {
            Self.settleStoppedReply(in: &threads[t].messages, replyID: handle.replyID)
            persist()
        }
    }

    /// After a stop: keep what streamed in. If nothing arrived, bring back the reply that a regeneration
    /// was replacing, or remove the empty bubble when there was none.
    private static func settleStoppedReply(in list: inout [Message], replyID: UUID) {
        guard let i = list.firstIndex(where: { $0.id == replyID }) else { return }
        if list[i].error != nil { return }
        if list[i].text.isEmpty {
            if let restored = list[i].settled() {
                list[i] = restored
            } else {
                list.remove(at: i)
            }
        } else {
            list[i].syncVersion()
        }
    }

    /// Re-runs the model on the existing conversation. The user message (and its
    /// attachment) stay exactly as they were, so nothing is duplicated.
    /// `restoreInput` is unused now; kept so existing call sites still compile.
    func retryLastMessage(provider: Provider, restoreInput: ((String) -> Void)? = nil) {
        guard !isStreaming else { return }
        var prior: [ReplyVersion]? = nil
        if let last = messages.last, !last.isUser, last.error != nil {
            let finished = last.finishedVersions
            prior = finished.isEmpty ? nil : finished
            messages.removeLast()
        }
        guard messages.last?.isUser == true else { return }
        runCompletion(provider: provider, priorVersions: prior)
    }

    /// Asks again. The reply being replaced is kept as an earlier version.
    func regenerateLastReply(provider: Provider) {
        guard !isStreaming else { return }
        clearEditUndo()
        var prior: [ReplyVersion]? = nil
        if let last = messages.last, !last.isUser {
            let finished = last.finishedVersions
            prior = finished.isEmpty ? nil : finished
            messages.removeLast()
        }
        guard messages.last?.isUser == true else { return }
        runCompletion(provider: provider, priorVersions: prior)
    }

    /// Switches the newest reply to another of its versions.
    func selectVersion(messageID: UUID, to index: Int) {
        guard !isStreaming,
              messages.last?.id == messageID,
              let i = messages.firstIndex(where: { $0.id == messageID && !$0.isUser }),
              let list = messages[i].versions,
              list.indices.contains(index) else { return }
        messages[i].text = list[index].text
        messages[i].info = list[index].info
        messages[i].versionIndex = index
        saveThread()
    }

    func sendMessage(text: String, provider: Provider,
                     attachmentName: String? = nil, attachmentText: String? = nil,
                     imageNames: [String] = [], imageOCR: String? = nil) {
        let expanded = SlashCommand.expandIfMatched(in: text)
        let trimmed = expanded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || attachmentText != nil || !imageNames.isEmpty), !isStreaming else { return }
        clearEditUndo()

        let displayText: String
        if !trimmed.isEmpty {
            displayText = trimmed
        } else if let name = attachmentName {
            displayText = "Attached: \(name)"
        } else if !imageNames.isEmpty {
            displayText = imageNames.count == 1 ? "Attached image" : "Attached \(imageNames.count) images"
        } else {
            displayText = "Attached: document"
        }

        var message = Message(text: displayText,
                              isUser: true,
                              attachmentName: attachmentName,
                              attachmentText: attachmentText)
        if !imageNames.isEmpty {
            message.imageNames = imageNames
            message.imageOCR = (imageOCR?.isEmpty == false) ? imageOCR : nil
        }
        messages.append(message)
        runCompletion(provider: provider)
    }

    /// Replaces the text of an earlier user message, discards everything after it, and asks again.
    /// The message keeps its attachments and images. The old conversation is kept for `undoEdit()`.
    func editAndResend(messageID: UUID, newText: String, provider: Provider) {
        guard !isStreaming,
              let idx = messages.firstIndex(where: { $0.id == messageID && $0.isUser }) else { return }
        let trimmed = SlashCommand.expandIfMatched(in: newText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Drop the previous undo first (this deletes its leftover images), then take a new snapshot.
        // Images in the removed replies stay on disk until the undo is dismissed.
        clearEditUndo()
        let saved = threads.first(where: { $0.id == currentID })
        editUndo = EditUndo(threadID: currentID,
                            messages: messages,
                            title: saved?.title,
                            autoTitled: saved?.autoTitled)

        messages.removeSubrange((idx + 1)...)
        messages[idx].text = trimmed
        messages[idx].date = Date()

        // Editing the opening message makes an automatic title stale: rebuild it and allow re-titling.
        // A title the user typed is left alone.
        if !isTemporaryChat,
           let t = threads.firstIndex(where: { $0.id == currentID }),
           threads[t].userRenamed != true,
           messages.first(where: { $0.isUser })?.id == messageID {
            threads[t].title = Self.makeTitle(from: messages)
            threads[t].autoTitled = nil
        }
        runCompletion(provider: provider)
    }

    /// Puts the conversation back the way it was before the last edit.
    func undoEdit() {
        guard let undo = editUndo, undo.threadID == currentID else { return }
        if isStreaming { stopStream() }
        editUndo = nil                      // every image in the snapshot is live again
        messages = undo.messages
        if !isTemporaryChat, let t = threads.firstIndex(where: { $0.id == currentID }) {
            if let title = undo.title { threads[t].title = title }
            threads[t].autoTitled = undo.autoTitled
        }
        saveThread()
    }

    /// Dismisses the undo banner and deletes the images that only it still referenced.
    func dismissEditUndo() { clearEditUndo() }

    /// Forgets the undo snapshot and deletes the images that only it still referenced.
    private func clearEditUndo() {
        guard let undo = editUndo else { return }
        editUndo = nil
        let live = Set(messages.flatMap { $0.imageNames ?? [] })
        let orphaned = undo.messages.flatMap { $0.imageNames ?? [] }.filter { !live.contains($0) }
        ImageStore.delete(orphaned)
    }

    // MARK: Context window

    private static func estimatedCost(_ message: Message, vision: Bool) -> Int {
        var cost = message.text.count + (message.attachmentText?.count ?? 0)
        if let names = message.imageNames, !names.isEmpty {
            cost += vision ? names.count * 6_000 : (message.imageOCR?.count ?? 0)
        }
        return cost
    }

    /// The messages that fit the budget, newest first in priority. The newest message is always kept,
    /// even if it alone is over budget, and the window always starts on a user message.
    /// `dropped` counts the messages left out. Both the request and the on-screen notice use this.
    private func contextWindow(vision: Bool, excluding liveReply: UUID?) -> (included: [Message], dropped: Int) {
        let all = visibleMessages.filter { $0.error == nil && !$0.text.isEmpty && $0.id != liveReply }
        guard !all.isEmpty else { return ([], 0) }

        var start = all.count - 1
        var total = Self.estimatedCost(all[start], vision: vision)
        while start > 0 {
            let cost = Self.estimatedCost(all[start - 1], vision: vision)
            if total + cost > Self.contextCharBudget { break }
            total += cost
            start -= 1
        }
        while start < all.count, !all[start].isUser { start += 1 }
        return (Array(all[start...]), start)
    }

    /// Where the model's view of this conversation begins, when older messages no longer fit.
    /// `id` is the first message that is still sent; show a divider above it.
    func contextCutoff(provider: Provider) -> (id: UUID, dropped: Int)? {
        let vision = LLMClient.supportsVision(provider: provider, model: effectiveModel(for: provider))
        let window = contextWindow(vision: vision, excluding: streams[currentID]?.replyID)
        guard window.dropped > 0, let first = window.included.first else { return nil }
        return (first.id, window.dropped)
    }

    private static func makeTurns(from messages: [Message], vision: Bool) -> [ChatTurn] {
        let turns = messages.map { msg -> ChatTurn in
            var content = msg.text
            if let att = msg.attachmentText, !att.isEmpty {
                let label = msg.attachmentName ?? "Attachment"
                content += "\n\n[\(label)]\n\"\"\"\n\(att)\n\"\"\""
            }

            var images: [ChatImage] = []
            if let names = msg.imageNames, !names.isEmpty {
                if vision {
                    for name in names {
                        if let data = ImageStore.data(for: name) {
                            images.append(ChatImage(mediaType: "image/jpeg", base64: data.base64EncodedString()))
                        }
                    }
                    if images.count < names.count {
                        content += "\n\n[Some attached images are no longer available.]"
                    }
                } else if let ocr = msg.imageOCR, !ocr.isEmpty {
                    content += "\n\n[Text extracted from attached image]\n\"\"\"\n\(ocr)\n\"\"\""
                } else {
                    content += "\n\n[An image was attached here, but this model can't read images.]"
                }
            }
            return ChatTurn(role: msg.isUser ? "user" : "assistant", content: content, images: images)
        }
        return LLMClient.normalize(turns)
    }

    // MARK: Completion

    private func notifyCompletionIfNeeded(replyText: String) {
        let isFocused = NSApp.isActive
        let shouldNotify: Bool
        switch Prefs.completionNotify {
        case .off: shouldNotify = false
        case .unfocused: shouldNotify = !isFocused && !popoverVisible
        case .always: shouldNotify = true
        }

        if Prefs.dotNotifications && !popoverVisible {
            unread = true
        }

        if Prefs.notificationSound != .none {
            switch Prefs.notificationSound {
            case .none: break
            case .default: NSSound.beep()
            case .glass: NSSound(named: "Glass")?.play()
            case .pop: NSSound(named: "Pop")?.play()
            }
        }

        if shouldNotify {
            NotificationService.sendReplyFinished(preview: replyText)
        }
    }

    /// Changes a message in a thread, whether that thread is on screen or stored in the background.
    private func mutateMessage(thread tid: UUID, id: UUID, _ change: (inout Message) -> Void) {
        if tid == currentID {
            guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
            change(&messages[idx])
        } else if let t = threads.firstIndex(where: { $0.id == tid }),
                  let idx = threads[t].messages.firstIndex(where: { $0.id == id }) {
            change(&threads[t].messages[idx])
        }
    }

    private func message(in tid: UUID, id: UUID) -> Message? {
        if tid == currentID { return messages.first(where: { $0.id == id }) }
        return threads.first(where: { $0.id == tid })?.messages.first(where: { $0.id == id })
    }

    /// Applies a change to the streaming reply only if this request is still the active one for its thread.
    private func updateReply(thread tid: UUID, request: UUID, id: UUID, _ change: (inout Message) -> Void) {
        guard streams[tid]?.requestID == request else { return }
        mutateMessage(thread: tid, id: id, change)
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    private func makeConfig(provider: Provider, model: String, apiKey: String) -> LLMConfig {
        let effectiveTemp: Double?
        if let overrideTemp = threadTemperatureOverride {
            effectiveTemp = overrideTemp
        } else if Prefs.customTemp {
            effectiveTemp = Prefs.temperature
        } else {
            effectiveTemp = nil
        }

        return LLMConfig(
            provider: provider,
            model: model,
            apiKey: apiKey,
            system: Prefs.systemPrompt(for: threadPersonaOverride),
            temperature: effectiveTemp,
            maxTokens: Prefs.maxTokens
        )
    }

    private func runCompletion(provider: Provider, priorVersions: [ReplyVersion]? = nil) {
        var bubble = Message(text: "", isUser: false)
        if let prior = priorVersions, !prior.isEmpty {
            bubble.versions = prior + [ReplyVersion(text: "")]
            bubble.versionIndex = prior.count
        }
        messages.append(bubble)
        let replyID = bubble.id
        let tid = currentID
        let model = effectiveModel(for: provider)

        let apiKey = Keychain.get(provider.keychainAccount) ?? ""
        if provider.needsKey && apiKey.isEmpty {
            messages[messages.count - 1].error = LLMError.missingKey(provider).errorDescription
            return
        }

        // Remember which model this conversation uses, so reopening it later keeps using it.
        if threadProviderOverride == nil {
            threadProviderOverride = provider
            threadModelOverride = model
        }

        let requestID = UUID()
        streams[tid] = StreamHandle(requestID: requestID, replyID: replyID, task: nil)
        streamingThreadIDs.insert(tid)
        unreadThreadIDs.remove(tid)

        // Persist the user's message right away so a crash or quit can't lose it.
        saveThread()

        let startedAt = Date()
        let vision = LLMClient.supportsVision(provider: provider, model: model)

        // The newest message has images this model can't read and there is no extracted text to fall back on.
        if let last = visibleMessages.last(where: { $0.isUser }),
           let names = last.imageNames, !names.isEmpty, !vision, (last.imageOCR ?? "").isEmpty {
            cancelStream(thread: tid)
            if let i = messages.firstIndex(where: { $0.id == replyID }) {
                messages[i].error = "\(model) can't read images, and no text was found in them. Pick a vision-capable model in the model menu, then retry."
            }
            return
        }

        let window = contextWindow(vision: vision, excluding: replyID)
        let turns = Self.makeTurns(from: window.included, vision: vision)

        let config = makeConfig(provider: provider, model: model, apiKey: apiKey)
        let fallbackConfig: LLMConfig? = (Prefs.fallbackLocal && provider != .ollama)
            ? makeConfig(provider: .ollama, model: effectiveModel(for: .ollama), apiKey: "")
            : nil

        let task = Task { [weak self] in
            guard let self else { return }
            let stats = StreamStats()
            let buffer = ChunkBuffer()

            let flush: @Sendable () async -> Void = { [weak self] in
                let text = buffer.drain()
                guard !text.isEmpty else { return }
                await MainActor.run {
                    self?.updateReply(thread: tid, request: requestID, id: replyID) { $0.text += text }
                }
            }

            let onChunk: @Sendable (String) async -> Void = { chunk in
                stats.note(chunk)
                if buffer.add(chunk) {
                    Task {
                        try? await Task.sleep(nanoseconds: 40_000_000)
                        await flush()
                    }
                }
            }

            do {
                try await LLMClient.stream(config: config, turns: turns, onChunk: onChunk)
                await flush()
                let elapsed = Date().timeIntervalSince(startedAt)
                let approxTokens = max(1, stats.chars / 4)
                await MainActor.run {
                    self.updateReply(thread: tid, request: requestID, id: replyID) {
                        $0.info = String(format: "%.1fs · ~%d tok · %@", elapsed, approxTokens, provider.rawValue)
                    }
                }
            } catch {
                await flush()

                if Task.isCancelled || Self.isCancellation(error) {
                    // Stopped by the user. stopStream() already cleaned up.
                } else if let fallbackConfig {
                    do {
                        await MainActor.run {
                            self.updateReply(thread: tid, request: requestID, id: replyID) { $0.text = "" }
                        }
                        try await LLMClient.stream(config: fallbackConfig, turns: turns, onChunk: onChunk)
                        await flush()
                        await MainActor.run {
                            self.updateReply(thread: tid, request: requestID, id: replyID) { $0.info = "Fallback · Ollama" }
                        }
                    } catch {
                        await flush()
                        if !(Task.isCancelled || Self.isCancellation(error)) {
                            let message = error.localizedDescription
                            await MainActor.run {
                                self.updateReply(thread: tid, request: requestID, id: replyID) { $0.error = message }
                            }
                        }
                    }
                } else {
                    let message = error.localizedDescription
                    await MainActor.run {
                        self.updateReply(thread: tid, request: requestID, id: replyID) { $0.error = message }
                    }
                }
            }

            await MainActor.run {
                // If the user stopped (or started something newer) this request is no longer active.
                guard self.streams[tid]?.requestID == requestID else { return }
                self.streams[tid] = nil
                self.streamingThreadIDs.remove(tid)

                let reply = self.message(in: tid, id: replyID)
                let finalReply = reply?.text ?? ""
                let hadError = reply?.error != nil

                // Store the finished text in its version slot. An empty answer to a regeneration
                // falls back to the reply it was replacing.
                if !hadError {
                    self.mutateMessage(thread: tid, id: replyID) { message in
                        if message.text.isEmpty, let restored = message.settled() {
                            message = restored
                        } else {
                            message.syncVersion()
                        }
                    }
                }

                if tid != self.currentID {
                    self.unreadThreadIDs.insert(tid)
                }

                if !hadError && !finalReply.isEmpty {
                    self.notifyCompletionIfNeeded(replyText: finalReply)
                    if Prefs.autoReadReplies && tid == self.currentID {
                        Speaker.shared.toggle(finalReply, id: replyID)
                    }
                }

                if tid == self.currentID { self.saveThread() } else { self.persist() }

                if !hadError && !finalReply.isEmpty {
                    self.generateTitleIfNeeded(threadID: tid, config: config)
                }
            }
        }
        streams[tid]?.task = task
    }

    // MARK: Auto-title

    /// After the first exchange of a saved thread, ask the model for a short title.
    /// Any failure silently keeps the existing first-message title, and a title the user typed
    /// (or changed while this was running) is never replaced.
    private func generateTitleIfNeeded(threadID: UUID, config baseConfig: LLMConfig) {
        guard Prefs.autoTitle else { return }
        if isTemporaryChat && threadID == currentID { return }
        guard let idx = threads.firstIndex(where: { $0.id == threadID }),
              threads[idx].autoTitled != true else { return }

        // Only title right after the very first exchange.
        let userCount = threads[idx].messages.filter { $0.isUser }.count
        threads[idx].autoTitled = true
        guard userCount == 1,
              let firstUser = threads[idx].messages.first(where: { $0.isUser }),
              let firstReply = threads[idx].messages.first(where: { !$0.isUser && !isPlaceholder($0) && !$0.text.isEmpty }) else {
            persist()
            return
        }
        let originalTitle = threads[idx].title

        let prompt = """
        Conversation:
        User: \(String(firstUser.text.prefix(600)))
        Assistant: \(String(firstReply.text.prefix(600)))

        Write a title of 3 to 6 words for this conversation. Reply with only the title, no quotes, no punctuation at the end.
        """

        var config = baseConfig
        config.system = "You write short, plain conversation titles."
        config.temperature = nil
        config.maxTokens = 200   // headroom for reasoning models

        Task { [weak self] in
            let raw = try? await LLMClient.complete(config: config, turns: [ChatTurn(role: "user", content: prompt)])
            guard var title = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return }
            title = title
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’.「」 "))
            if title.count > 60 { title = String(title.prefix(60)) + "…" }
            guard !title.isEmpty else { return }
            let finalTitle = title

            await MainActor.run {
                guard let self,
                      let i = self.threads.firstIndex(where: { $0.id == threadID }),
                      self.threads[i].userRenamed != true,
                      self.threads[i].title == originalTitle else { return }
                self.threads[i].title = finalTitle
                self.persist()
            }
        }
    }
}

// MARK: - Design tokens

enum Gotham {
    static var top: Color {
        colorFromHex(Prefs.themePreset.topHex) ?? Color(red: 0.082, green: 0.090, blue: 0.106)
    }
    static var bottom: Color {
        colorFromHex(Prefs.backgroundHex) ?? Color(red: 0.039, green: 0.043, blue: 0.051)
    }
    static var brass: Color { AccentChoice.current.color }
    static let frost    = Color(red: 0.553, green: 0.718, blue: 0.851)
    static let danger   = Color(red: 0.902, green: 0.431, blue: 0.404)
    static var text: Color {
        colorFromHex(Prefs.foregroundHex) ?? Color(white: 0.91)
    }
    static let muted    = Color(red: 0.62, green: 0.64, blue: 0.69)
    static let hairline = Color.white.opacity(0.07)
    static let fill     = Color.white.opacity(0.055)

    static var bodySize: CGFloat {
        let v = UserDefaults.standard.double(forKey: "textSize")
        return v == 0 ? 13.5 : CGFloat(v)
    }
}

func copyToClipboard(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}
