//
//  Services.swift
//  Vigil
//
//  Keychain, storage, networking, hotkey, OCR, dictation, speech and notifications.
//
//  CHANGES IN THIS REVISION
//  - ThreadStore: debounced background writes, flush on quit, 0600 permissions,
//    corrupt files are backed up instead of silently wiped.
//  - HotKeyManager: reports registration failure (e.g. combo already taken).
//  - LLMClient: OpenAI o-series / gpt-5 parameter handling, larger Anthropic default,
//    better error messages, model listing and a "Test connection" call.
//  - AttachmentLoader: typed errors (so the UI can explain failures), size limit,
//    text-encoding fallbacks, binary detection, OCR fallback for scanned PDFs.
//  - Dictation: checks speech + microphone permission, reports errors.
//  - Speaker: stop() method.
//  - Accessibility: safer AX type check.
//  - ChatImage & multimodal turn encoding for vision models.
//  - Configurable Ollama host URL for model discovery and tags.
//

import Foundation
import AppKit
import Combine
import Security
import Carbon.HIToolbox
import Vision
import PDFKit
import Speech
import AVFoundation
import ServiceManagement
import ApplicationServices
import UserNotifications

// MARK: - Keychain

enum Keychain {
    private static let service = "com.vigil.app"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - Thread storage

enum ThreadStore {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var latest: [ChatThread]?
        var scheduled = false
    }

    private static let box = Box()
    private static let queue = DispatchQueue(label: "com.vigil.threadstore", qos: .utility)

    private static var directoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vigil", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static var fileURL: URL { directoryURL.appendingPathComponent("threads.json") }

    static func load() -> [ChatThread]? {
        if let data = try? Data(contentsOf: fileURL) {
            if let threads = try? JSONDecoder().decode([ChatThread].self, from: data) {
                return threads
            }
            // File exists but can't be read: keep a copy so history isn't lost forever.
            let backup = directoryURL.appendingPathComponent("threads.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
        }
        if let data = UserDefaults.standard.data(forKey: "VigilThreads"),
           let threads = try? JSONDecoder().decode([ChatThread].self, from: data) {
            return threads
        }
        return nil
    }

    /// Debounced. Safe to call after every change; encoding and disk I/O happen off the main thread.
    static func save(_ threads: [ChatThread]) {
        box.lock.lock()
        box.latest = threads
        let shouldSchedule = !box.scheduled
        box.scheduled = true
        box.lock.unlock()

        if shouldSchedule {
            queue.asyncAfter(deadline: .now() + 0.5) { writeLatest() }
        }
    }

    /// Call from applicationWillTerminate so nothing pending is lost.
    static func flush() {
        queue.sync { writeLatest() }
    }

    private static func writeLatest() {
        box.lock.lock()
        let snapshot = box.latest
        box.latest = nil
        box.scheduled = false
        box.lock.unlock()

        guard let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        let url = fileURL
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// MARK: - Global hotkey

final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()
    var onTrigger: (() -> Void)?

    /// Non-nil when the last registration failed (usually: combo already used by another app).
    @Published var registrationError: String?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    @discardableResult
    func register(_ preset: HotKeyPreset) -> Bool {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if handlerRef == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKeyManager.shared.onTrigger?() }
                return noErr
            }, 1, &spec, nil, &handlerRef)
        }
        let id = EventHotKeyID(signature: OSType(0x56474C31), id: 1)
        let status = RegisterEventHotKey(preset.keyCode, preset.modifiers, id,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        let ok = status == noErr
        DispatchQueue.main.async {
            self.registrationError = ok
                ? nil
                : "\(preset.rawValue) is already used by another app or macOS. Pick a different shortcut."
        }
        return ok
    }
}

// MARK: - Launch at login

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            print("Launch at login failed: \(error)")
        }
    }
}

// MARK: - Accessibility

func getSystemSelectedText() -> String? {
    let systemWideElement = AXUIElementCreateSystemWide()
    var focusedElement: CFTypeRef?

    let error = AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElement)

    if error == .success, let element = focusedElement,
       CFGetTypeID(element) == AXUIElementGetTypeID() {
        var selectedText: CFTypeRef?
        // swiftlint:disable:next force_cast
        let textError = AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selectedText)

        if textError == .success, let text = selectedText as? String, !text.isEmpty {
            return text
        }
    }
    return nil
}

func requestAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Desktop notifications

enum NotificationService {
    static func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
    }

    static func sendReplyFinished(preview: String) {
        requestPermissionIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = "Vigil"
        content.subtitle = "Reply finished"
        let clean = preview
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        content.body = clean.count > 140 ? String(clean.prefix(140)) + "…" : clean

        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                          content: content,
                                          trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - LLM client

struct ChatImage {
    let mediaType: String
    let base64: String
}

struct ChatTurn {
    let role: String
    let content: String
    var images: [ChatImage] = []

    /// Rough size in characters for the context budget. An image counts as ~1,500 tokens.
    var cost: Int { content.count + images.count * 6_000 }
}

struct LLMConfig {
    var provider: Provider
    var model: String
    var apiKey: String
    var system: String
    var temperature: Double?
    var maxTokens: Int
}

enum LLMError: LocalizedError {
    case missingKey(Provider)
    case http(Int, String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingKey(let p): return "Add your \(p.rawValue) API key in Settings to continue."
        case .http(_, let message): return message
        case .network(let message): return message
        }
    }
}

final class StreamStats: @unchecked Sendable {
    private let lock = NSLock()
    var firstToken: Date?
    private var _chars = 0

    var chars: Int {
        lock.lock()
        defer { lock.unlock() }
        return _chars
    }

    func note(_ chunk: String) {
        lock.lock()
        defer { lock.unlock() }
        if firstToken == nil { firstToken = Date() }
        _chars += chunk.count
    }
}

private struct SSEStreamResponse: Decodable {
    struct Choice: Decodable { let delta: Delta }
    struct Delta: Decodable { let content: String? }
    let choices: [Choice]
}

private struct AnthropicEvent: Decodable {
    struct Delta: Decodable { let text: String? }
    struct ErrBody: Decodable { let message: String? }
    let type: String
    let delta: Delta?
    let error: ErrBody?
}

enum LLMClient {

    static func normalize(_ turns: [ChatTurn]) -> [ChatTurn] {
        var result: [ChatTurn] = []
        for turn in turns {
            if let last = result.last, last.role == turn.role {
                result[result.count - 1] = ChatTurn(role: last.role,
                                                    content: last.content + "\n\n" + turn.content,
                                                    images: last.images + turn.images)
            } else {
                result.append(turn)
            }
        }
        while let first = result.first, first.role != "user" { result.removeFirst() }
        return result
    }

    /// OpenAI reasoning-era models reject `max_tokens` and custom temperature.
    private static func isOpenAIReasoningFamily(_ model: String) -> Bool {
        let m = model.lowercased()
        return m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") || m.hasPrefix("gpt-5")
    }

    static func buildRequest(config: LLMConfig, turns: [ChatTurn], stream: Bool) throws -> URLRequest {
        guard let url = URL(string: config.provider.endpoint) else { throw LLMError.network("Invalid endpoint.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = ["model": config.model, "stream": stream]
        let isAnthropic = config.provider == .anthropic
        let messages: [[String: Any]] = turns.map { (turn: ChatTurn) -> [String: Any] in
            guard !turn.images.isEmpty else { return ["role": turn.role, "content": turn.content] }
            var parts: [[String: Any]] = []
            if isAnthropic {
                for image in turn.images {
                    parts.append(["type": "image",
                                  "source": ["type": "base64", "media_type": image.mediaType, "data": image.base64]])
                }
                parts.append(["type": "text", "text": turn.content])
            } else {
                parts.append(["type": "text", "text": turn.content])
                for image in turn.images {
                    parts.append(["type": "image_url",
                                  "image_url": ["url": "data:\(image.mediaType);base64,\(image.base64)"]])
                }
            }
            return ["role": turn.role, "content": parts]
        }

        if config.provider == .anthropic {
            request.setValue(config.apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            if !config.system.isEmpty { body["system"] = config.system }
            body["messages"] = messages
            body["max_tokens"] = config.maxTokens > 0 ? config.maxTokens : 8192
            if let t = config.temperature { body["temperature"] = min(max(t, 0), 1) }
        } else {
            if config.provider.needsKey {
                request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
            }
            body["messages"] = [["role": "system", "content": config.system]] + messages

            if config.provider == .openai && isOpenAIReasoningFamily(config.model) {
                if config.maxTokens > 0 { body["max_completion_tokens"] = config.maxTokens }
                // No temperature: these models only accept the default.
            } else {
                if config.maxTokens > 0 { body["max_tokens"] = config.maxTokens }
                if let t = config.temperature { body["temperature"] = t }
            }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func friendly(_ provider: Provider, _ code: Int, _ body: String) -> String {
        var detail = ""
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = object["error"] as? [String: Any], let m = err["message"] as? String { detail = m }
            else if let err = object["error"] as? String { detail = err }
        }
        switch code {
        case 401, 403:
            return "\(provider.rawValue) rejected the API key. Check it in Settings."
        case 404 where provider == .ollama:
            return "Ollama couldn't find that model. Check the model name in Settings."
        case 404:
            return detail.isEmpty ? "That model wasn't found. Check the model name in Settings." : detail
        case 413:
            return "That message is too large for \(provider.rawValue). Try a shorter message or a smaller attachment."
        case 429:
            return detail.isEmpty ? "Rate limit reached. Wait a moment, then retry." : "Rate limit or quota reached: \(detail)"
        case 500...599:
            return "\(provider.rawValue) is having trouble (\(code)). Try again shortly."
        default:
            return detail.isEmpty ? "The request failed (\(code))." : detail
        }
    }

    private static func describe(_ error: URLError, _ provider: Provider) -> String {
        switch error.code {
        case .notConnectedToInternet:
            return "You're offline."
        case .cannotConnectToHost, .networkConnectionLost, .cannotFindHost:
            return provider == .ollama ? "Can't reach Ollama. Make sure it's running." : "Can't reach \(provider.rawValue). Check your connection."
        case .timedOut:
            return "The request timed out. Try again."
        default:
            return error.localizedDescription
        }
    }

    static func stream(config: LLMConfig, turns: [ChatTurn], onChunk: @escaping (String) async -> Void) async throws {
        let request = try buildRequest(config: config, turns: turns, stream: true)

        let pair: (URLSession.AsyncBytes, URLResponse)
        do {
            pair = try await URLSession.shared.bytes(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw LLMError.network(describe(error, config.provider))
        }

        if let http = pair.1 as? HTTPURLResponse, http.statusCode != 200 {
            var body = ""
            for try await line in pair.0.lines {
                body += line + "\n"
                if body.count > 20_000 { break }
            }
            throw LLMError.http(http.statusCode, friendly(config.provider, http.statusCode, body))
        }

        do {
            for try await line in pair.0.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8) else { continue }

                if config.provider == .anthropic {
                    guard let event = try? JSONDecoder().decode(AnthropicEvent.self, from: data) else { continue }
                    if event.type == "error" {
                        throw LLMError.http(0, event.error?.message ?? "The model returned an error.")
                    }
                    if event.type == "content_block_delta", let text = event.delta?.text {
                        await onChunk(text)
                    }
                } else {
                    if let response = try? JSONDecoder().decode(SSEStreamResponse.self, from: data),
                       let chunk = response.choices.first?.delta.content {
                        await onChunk(chunk)
                    }
                }
            }
        } catch let error as URLError where error.code != .cancelled {
            throw LLMError.network(describe(error, config.provider))
        }
    }

    static func complete(config: LLMConfig, turns: [ChatTurn]) async throws -> String {
        let request = try buildRequest(config: config, turns: turns, stream: false)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw LLMError.network(describe(error, config.provider))
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.http(http.statusCode, friendly(config.provider, http.statusCode, body))
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if config.provider == .anthropic {
            if let content = object["content"] as? [[String: Any]] {
                return content.compactMap { $0["text"] as? String }.joined()
            }
        } else if let choices = object["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let text = message["content"] as? String {
            return text
        }
        return ""
    }

    // MARK: Models and connection test

    private static func modelsRequest(provider: Provider, apiKey: String) -> URLRequest? {
        let urlString: String
        switch provider {
        case .groq: urlString = "https://api.groq.com/openai/v1/models"
        case .openai: urlString = "https://api.openai.com/v1/models"
        case .anthropic: urlString = "https://api.anthropic.com/v1/models?limit=100"
        case .ollama: urlString = "\(Prefs.ollamaHost)/v1/models"
        }
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        if provider == .anthropic {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if provider.needsKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// Model IDs the key can use. Powers a picker so users never have to type IDs by hand.
    static func listModels(provider: Provider, apiKey: String) async throws -> [String] {
        if provider == .ollama { return await ollamaModels() }
        guard let request = modelsRequest(provider: provider, apiKey: apiKey) else {
            throw LLMError.network("Invalid endpoint.")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw LLMError.network(describe(error, provider))
        }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.http(http.statusCode, friendly(provider, http.statusCode, body))
        }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["data"] as? [[String: Any]] else { return [] }

        var ids = items.compactMap { $0["id"] as? String }
        if provider == .openai {
            let blocked = ["embedding", "whisper", "tts", "dall-e", "moderation", "davinci", "babbage",
                           "audio", "realtime", "transcribe", "image", "search"]
            ids = ids.filter { id in
                let l = id.lowercased()
                let chatLike = l.hasPrefix("gpt") || l.hasPrefix("o1") || l.hasPrefix("o3") ||
                               l.hasPrefix("o4") || l.hasPrefix("chatgpt")
                return chatLike && !blocked.contains(where: { l.contains($0) })
            }
        }
        return ids.sorted()
    }

    /// For onboarding / Settings: "Test connection".
    /// Success carries the number of models the key can see.
    static func testConnection(provider: Provider, apiKey: String) async -> Result<Int, LLMError> {
        if provider.needsKey && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure(.missingKey(provider))
        }
        do {
            let models = try await listModels(provider: provider, apiKey: apiKey)
            if provider == .ollama && models.isEmpty {
                return .failure(.network("Ollama isn't running, or no models are installed yet."))
            }
            return .success(models.count)
        } catch let error as LLMError {
            return .failure(error)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }

    static func ollamaModels() async -> [String] {
        guard let url = URL(string: "\(Prefs.ollamaHost)/api/tags") else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        guard let result = try? await URLSession.shared.data(for: request),
              let object = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { $0["name"] as? String }
    }
}

// MARK: - OCR and file attachments

enum OCR {
    static func recognize(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

enum AttachmentError: LocalizedError {
    case tooLarge(megabytes: Int)
    case unreadable
    case noTextInImage
    case noTextInPDF
    case binaryFile(String)

    var errorDescription: String? {
        switch self {
        case .tooLarge(let mb):
            return "That file is too large (limit \(mb) MB)."
        case .unreadable:
            return "Vigil couldn't read that file."
        case .noTextInImage:
            return "No readable text was found in that image. Vigil reads text from images (OCR); it can't see photos yet."
        case .noTextInPDF:
            return "No readable text was found in that PDF."
        case .binaryFile(let ext):
            return ext.isEmpty
                ? "That looks like a binary file. Attach text, code, a PDF or an image."
                : "Vigil can't read .\(ext) files. Attach text, code, a PDF or an image."
        }
    }
}

enum AttachmentLoader {
    static let maxChars = 60_000
    static let maxBytes = 25 * 1024 * 1024
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "bmp", "webp"]

    /// Compatibility wrapper. Prefer `loadResult` so you can show the failure reason.
    static func load(url: URL) -> (name: String, text: String)? {
        try? loadResult(url: url).get()
    }

    static func loadResult(url: URL) -> Result<(name: String, text: String), AttachmentError> {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
            return .failure(.tooLarge(megabytes: maxBytes / 1024 / 1024))
        }

        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        var text: String?

        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else { return .failure(.unreadable) }
            var extracted = (document.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if extracted.isEmpty {
                extracted = ocrPDF(document)   // scanned PDF
            }
            if extracted.isEmpty { return .failure(.noTextInPDF) }
            text = extracted
        } else if imageExtensions.contains(ext) {
            guard let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return .failure(.unreadable)
            }
            let recognized = OCR.recognize(cg).trimmingCharacters(in: .whitespacesAndNewlines)
            if recognized.isEmpty { return .failure(.noTextInImage) }
            text = recognized
        } else {
            guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
            if data.prefix(4096).contains(0) { return .failure(.binaryFile(ext)) }
            text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .utf16)
                ?? String(data: data, encoding: .isoLatin1)
            if text == nil { return .failure(.unreadable) }
        }

        guard var content = text?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty else {
            return .failure(.unreadable)
        }
        if content.count > maxChars { content = String(content.prefix(maxChars)) + "\n…[truncated]" }
        return .success((name, content))
    }

    /// OCR the first few pages of a scanned PDF.
    private static func ocrPDF(_ document: PDFDocument, maxPages: Int = 8) -> String {
        var pages: [String] = []
        for index in 0..<min(document.pageCount, maxPages) {
            guard let page = document.page(at: index) else { continue }
            let size = page.bounds(for: .mediaBox).size
            let image = page.thumbnail(of: CGSize(width: size.width * 2, height: size.height * 2), for: .mediaBox)
            if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let recognized = OCR.recognize(cg).trimmingCharacters(in: .whitespacesAndNewlines)
                if !recognized.isEmpty { pages.append(recognized) }
            }
        }
        return pages.joined(separator: "\n\n")
    }
}

// MARK: - Dictation

final class Dictation: ObservableObject {
    @Published var isListening = false
    /// Shown by the UI when permission is missing or the recognizer is unavailable.
    @Published var errorMessage: String?
    var onText: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start() {
        guard !isListening else { return }
        errorMessage = nil

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else {
                    self.errorMessage = "Speech recognition is turned off. Enable it in System Settings → Privacy & Security → Speech Recognition."
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            self.errorMessage = "Microphone access is turned off. Enable it in System Settings → Privacy & Security → Microphone."
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition isn't available right now."
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            errorMessage = "Couldn't start the microphone."
            return
        }

        self.request = request
        isListening = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                if let result { self?.onText?(result.bestTranscription.formattedString) }
                if error != nil || result?.isFinal == true { self?.stop() }
            }
        }
    }

    func stop() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
    }
}

// MARK: - Read aloud

final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    @Published var speakingID: UUID?
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speakingID = nil
    }

    func toggle(_ text: String, id: UUID) {
        if speakingID == id {
            stop()
            return
        }
        synthesizer.stopSpeaking(at: .immediate)
        let clean = text
            .replacingOccurrences(of: "```", with: " ")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
        synthesizer.speak(AVSpeechUtterance(string: clean))
        speakingID = id
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speakingID = nil }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speakingID = nil }
    }
}



