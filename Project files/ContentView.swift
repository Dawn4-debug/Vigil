///
//  ContentView.swift
//  Vigil
//
//  "Obsidian" — complete feature + premium pass.
//  Design tokens, glass, backdrop, markdown theme and syntax highlighting
//  live in VigilPremium.swift.
//
//  CHANGES IN THIS REVISION
//  - First-run onboarding (pick provider, paste key, test, done).
//  - Settings > Configuration: per-provider cards with Test connection, model picker, and Ollama Base URL.
//  - Settings and Full View open through WindowManager (no more sheet inside the popover).
//  - Popover is pinned while the file picker is open; attachment failures now explain themselves.
//  - Dictation appends to what you already typed and reports permission problems.
//  - Selected text from other apps is picked up every time the popover opens.
//  - Live theme: the visual tree is re-created when appearance settings change.
//  - Dark-only: Light/System picker removed (the design is dark-only).
//  - Error card gets an "Open Settings" button; VoiceOver labels on icon buttons.
//  - Hotkey conflicts are shown in Settings; privacy note, "Save as file", and JSON backup/restore in Data.
//  - Vision input (⌘V paste, drag & drop, file picker), edit & resend, and composer model picker.
//  - Slash commands (/explain, /fix, /summarize, /rewrite, /translate, /code), per-thread persona/temp
//    overrides, prompt history cycling (↑/↓), and ⌘⇧T temporary chat shortcut.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MarkdownUI

// MARK: - Code block

struct VigilCodeBlock: View {
    let configuration: CodeBlockConfiguration
    var isFullWindow: Bool = false
    @State private var hovering = false
    @State private var copied = false

    private var radius: CGFloat { isFullWindow ? 14 : 12 }

    private var lineCount: Int {
        configuration.content
            .trimmingCharacters(in: .newlines)
            .split(separator: "\n", omittingEmptySubsequences: false).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Gotham.brass.opacity(0.85)).frame(width: 5, height: 5)
                Text((configuration.language ?? "code").lowercased())
                    .font(.system(size: isFullWindow ? VType.small : VType.caption, design: .monospaced))
                    .foregroundColor(Gotham.muted)
                if lineCount > 1 {
                    Text("· \(lineCount) lines")
                        .font(.system(size: VType.micro, design: .monospaced))
                        .foregroundColor(Gotham.muted.opacity(0.65))
                }
                Spacer()
                Button {
                    copyToClipboard(configuration.content)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Copied" : "Copy")
                    }
                    .font(.system(size: isFullWindow ? VType.small : VType.caption, weight: .medium))
                    .foregroundColor(copied ? Gotham.brass : Gotham.muted)
                }
                .buttonStyle(PressableStyle())
                .opacity(hovering || copied ? 1 : 0)
                .accessibilityLabel("Copy code")
            }
            .padding(.horizontal, isFullWindow ? 14 : 12)
            .padding(.vertical, isFullWindow ? 9 : 7)
            .background(Color.white.opacity(0.04))

            Rectangle().fill(Gotham.hairline).frame(height: 1)

            ScrollView(.horizontal, showsIndicators: false) {
                configuration.label
                    .relativeLineSpacing(.em(0.25))
                    .markdownTextStyle {
                        FontFamily(.system(.monospaced))
                        FontSize(.em(isFullWindow ? 0.92 : 0.85))
                        ForegroundColor(Gotham.text)
                        BackgroundColor(Color.clear)
                    }
                    .padding(isFullWindow ? 16 : 12)
            }
        }
        .background(Color.black.opacity(isFullWindow ? 0.50 : 0.40))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(hovering ? Color.white.opacity(0.16) : Gotham.hairline, lineWidth: 1)
        )
        .markdownMargin(top: 6, bottom: 14)
        .onHover { hovering = $0 }
        .animation(VMotion.hover, value: hovering)
    }
}

// MARK: - Reusable UI helpers

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct HoverIconButton: View {
    let systemName: String
    let help: String
    var isFullWindow: Bool = false
    var disabled: Bool = false
    var isActive: Bool = false
    var tint: Color? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: isFullWindow ? 14 : 12, weight: isActive ? .semibold : .regular))
                .foregroundColor(tint ?? (isActive ? Gotham.brass : (hovering && !disabled ? Gotham.text : Gotham.muted)))
                .frame(width: isFullWindow ? 34 : 28, height: isFullWindow ? 34 : 28)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isActive ? Gotham.brass.opacity(0.14) : (hovering && !disabled ? Color.white.opacity(0.09) : Color.clear))
                )
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovering = $0 }
        .animation(VMotion.hover, value: hovering)
    }
}

struct StatusDot: View {
    let color: Color
    let active: Bool
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .shadow(color: color.opacity(active ? 0.8 : 0), radius: active ? 5 : 0)
            .scaleEffect(active && pulse ? 1.45 : 1)
            .opacity(active && pulse ? 0.65 : 1)
            .animation(active ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
                       value: pulse)
            .onChange(of: active) { _, newValue in
                pulse = newValue
            }
    }
}

/// Vigil's mark: thin ring, orbiting arc, glowing core. The arc orbits while streaming.
struct SigilMark: View {
    var color: Color = Gotham.brass
    var active: Bool = false
    var size: CGFloat = 20
    var period: Double = 1.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Slow decorative orbits don't need 30 fps.
        let interval = period > 5 ? 1.0 / 12.0 : 1.0 / 30.0

        TimelineView(.animation(minimumInterval: interval, paused: !active || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = (active && !reduceMotion) ? (t.truncatingRemainder(dividingBy: period) / period) * 360 : 0

            ZStack {
                Circle()
                    .stroke(color.opacity(0.30), lineWidth: 1)

                Circle()
                    .trim(from: 0, to: 0.26)
                    .stroke(color, style: StrokeStyle(lineWidth: max(1.2, size * 0.08), lineCap: .round))
                    .rotationEffect(.degrees(angle - 90))

                Circle()
                    .fill(color)
                    .frame(width: size * 0.26, height: size * 0.26)
                    .shadow(color: color.opacity(active ? 0.9 : 0.5), radius: active ? 6 : 3)
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ThinkingDots: View {
    @State private var on = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Gotham.brass)
                    .frame(width: 5, height: 5)
                    .opacity(on ? 0.95 : 0.2)
                    .animation(
                        .easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.18),
                        value: on)
            }
        }
        .padding(.vertical, 6)
        .onAppear { on = true }
        .accessibilityLabel("Vigil is thinking")
    }
}

struct StreamCursor: View {
    @State private var on = false

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(Gotham.brass)
            .frame(width: 2, height: 15)
            .opacity(on ? 1 : 0.15)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    on = true
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Empty state

struct PromptSeed: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let detail: String
    let seed: String
}

private struct SuggestionRow: View {
    let prompt: PromptSeed
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: prompt.icon)
                    .font(.system(size: VType.small, weight: .medium))
                    .foregroundColor(Gotham.brass)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Gotham.brass.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(prompt.label)
                        .font(.system(size: VType.small, weight: .medium))
                        .foregroundColor(Gotham.text)
                    Text(prompt.detail)
                        .font(.system(size: VType.caption))
                        .foregroundColor(Gotham.muted)
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: VType.micro, weight: .medium))
                    .foregroundColor(Gotham.muted)
                    .opacity(hovering ? 1 : 0)
                    .offset(x: hovering ? 0 : -3)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(hovering ? Color.white.opacity(0.06) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(VMotion.hover, value: hovering)
    }
}

struct WelcomeEmptyView: View {
    var isFullWindow: Bool = false
    var isTemporary: Bool = false
    var onPick: (String) -> Void = { _ in }

    private let prompts: [PromptSeed] = [
        PromptSeed(icon: "text.alignleft", label: "Summarize",
                   detail: "Boil text down to what matters",
                   seed: "Summarize the following:"),
        PromptSeed(icon: "chevron.left.forwardslash.chevron.right", label: "Explain code",
                   detail: "Walk through it step by step",
                   seed: "Explain this code step by step:"),
        PromptSeed(icon: "wand.and.stars", label: "Polish writing",
                   detail: "Clearer, tighter, same voice",
                   seed: "Rewrite this to be clearer and tighter:")
    ]

    private var greeting: (title: String, subtitle: String) {
        if isTemporary {
            return ("Temporary Chat", "Messages in this session won't appear in your history.")
        }
        return AppState.timeBasedGreeting()
    }

    var body: some View {
        VStack(spacing: isFullWindow ? 26 : 20) {
            VStack(spacing: isFullWindow ? 12 : 10) {
                SigilMark(color: Gotham.brass, active: true, size: isFullWindow ? 34 : 28, period: 12)
                    .padding(.bottom, 4)

                Text(greeting.title)
                    .font(.system(size: isFullWindow ? 30 : 24, weight: .light, design: .serif))
                    .foregroundStyle(
                        LinearGradient(colors: [Gotham.text, Gotham.text.opacity(0.65)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .multilineTextAlignment(.center)

                Text(greeting.subtitle)
                    .font(.system(size: isFullWindow ? VType.ui : VType.small))
                    .foregroundColor(Gotham.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }

            VStack(spacing: 0) {
                ForEach(Array(prompts.enumerated()), id: \.element.id) { index, prompt in
                    SuggestionRow(prompt: prompt) { onPick(prompt.seed + " ") }
                    if index < prompts.count - 1 {
                        Rectangle()
                            .fill(Gotham.hairline)
                            .frame(height: 1)
                            .padding(.leading, 52)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .vigilSurface(radius: 16, fill: 0.04)
            .frame(maxWidth: isFullWindow ? 460 : .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, isFullWindow ? 40 : 8)
    }
}

// MARK: - Onboarding

private struct OnboardingView: View {
    var isFullWindow: Bool
    @Binding var activeProvider: Provider
    let onFinish: () -> Void

    @State private var provider: Provider = .groq
    @State private var key = ""
    @State private var testing = false
    @State private var errorText: String?

    private var keyURL: URL? {
        switch provider {
        case .groq: return URL(string: "https://console.groq.com/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .anthropic: return URL(string: "https://console.anthropic.com/settings/keys")
        case .ollama: return URL(string: "https://ollama.com/download")
        }
    }

    private var blurb: String {
        switch provider {
        case .groq: return "Very fast responses through Groq's hosted models."
        case .openai: return "GPT models. Requires an OpenAI API account."
        case .anthropic: return "Claude models. Requires an Anthropic API account."
        case .ollama: return "Runs models on your Mac. No account or key, and nothing leaves your computer."
        }
    }

    var body: some View {
        ZStack {
            AmbientBackdrop()

            ScrollView {
                VStack(spacing: 14) {
                    SigilMark(color: Gotham.brass, active: true, size: 30, period: 12)
                        .padding(.top, 8)

                    Text("Welcome to Vigil")
                        .font(.system(size: isFullWindow ? 28 : 23, weight: .light, design: .serif))
                        .foregroundColor(Gotham.text)

                    Text("Connect an AI provider to get started. Your key is saved in the macOS Keychain.")
                        .font(.system(size: VType.small))
                        .foregroundColor(Gotham.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        ForEach(Provider.allCases) { option in
                            Button {
                                provider = option
                                errorText = nil
                            } label: {
                                Text(option.rawValue)
                                    .font(.system(size: VType.caption, weight: provider == option ? .semibold : .medium))
                                    .foregroundColor(provider == option ? Gotham.text : Gotham.muted)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(provider == option ? Gotham.brass.opacity(0.20) : Color.white.opacity(0.06)))
                                    .overlay(Capsule().strokeBorder(provider == option ? Gotham.brass.opacity(0.6) : Color.clear, lineWidth: 1))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }

                    Text(blurb)
                        .font(.system(size: VType.caption))
                        .foregroundColor(Gotham.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    if provider.needsKey {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .font(.system(size: VType.micro))
                                .foregroundColor(key.isEmpty ? Gotham.muted : Gotham.brass)
                                .frame(width: 14)
                            SecureField(provider.keyHint, text: $key)
                                .textFieldStyle(.plain)
                                .font(.system(size: VType.small, design: .monospaced))
                                .foregroundColor(Gotham.text)
                                .onSubmit { connect() }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.30)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(key.isEmpty ? Gotham.hairline : Gotham.brass.opacity(0.35), lineWidth: 0.75)
                        )
                    } else {
                        Text("Install Ollama, then run `ollama pull llama3` in Terminal.")
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let keyURL {
                        Button {
                            NSWorkspace.shared.open(keyURL)
                        } label: {
                            HStack(spacing: 4) {
                                Text(provider.needsKey ? "Get a \(provider.rawValue) key" : "Download Ollama")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: VType.micro, weight: .semibold))
                            }
                            .font(.system(size: VType.caption, weight: .medium))
                            .foregroundColor(Gotham.brass)
                        }
                        .buttonStyle(.plain)
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.danger)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        connect()
                    } label: {
                        HStack(spacing: 8) {
                            if testing { ProgressView().controlSize(.small) }
                            Text(testing ? "Checking…" : "Connect")
                                .font(.system(size: VType.small, weight: .semibold))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 8)
                        .background(AccentBackground(shape: Capsule()))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(testing)

                    Button("Skip for now") { onFinish() }
                        .buttonStyle(.plain)
                        .font(.system(size: VType.caption))
                        .foregroundColor(Gotham.muted)

                    Text("Your messages go to the provider you choose. Chats are stored only on this Mac.")
                        .font(.system(size: VType.micro))
                        .foregroundColor(Gotham.muted.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity, minHeight: isFullWindow ? 460 : 0)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func connect() {
        errorText = nil
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider.needsKey && trimmed.isEmpty {
            errorText = "Paste your \(provider.rawValue) API key first."
            return
        }
        testing = true
        let chosen = provider

        Task {
            do {
                let models = try await LLMClient.listModels(provider: chosen, apiKey: trimmed)
                await MainActor.run {
                    testing = false
                    if chosen == .ollama && models.isEmpty {
                        errorText = "Ollama isn't running, or no models are installed. Run `ollama pull llama3`, then try again."
                        return
                    }
                    if chosen.needsKey {
                        Keychain.set(trimmed, account: chosen.keychainAccount)
                    }
                    if chosen == .ollama, let first = models.first, !models.contains(chosen.configuredModel) {
                        UserDefaults.standard.set(first, forKey: chosen.modelKey)
                    }
                    ModelCatalog.shared.store(models, for: chosen)
                    activeProvider = chosen
                    onFinish()
                }
            } catch {
                await MainActor.run {
                    testing = false
                    errorText = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Message views

struct UserMessageView: View {
    let message: Message
    var isFullWindow: Bool = false
    var canEdit: Bool = false
    var onEdit: ((String) -> Void)? = nil
    @State private var hovering = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var draftFocused: Bool

    private var fontSize: CGFloat {
        isFullWindow ? max(Gotham.bodySize + 1, 14.5) : Gotham.bodySize
    }

    private func beginEdit() {
        draft = message.text
        editing = true
        DispatchQueue.main.async { draftFocused = true }
    }

    private func commitEdit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        editing = false
        guard !trimmed.isEmpty, trimmed != message.text else { return }
        onEdit?(trimmed)
    }

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField("Edit message", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...10)
                .font(.system(size: fontSize))
                .foregroundColor(Gotham.text)
                .focused($draftFocused)
                .onSubmit { commitEdit() }

            HStack(spacing: 10) {
                Text("Replies after this message will be replaced.")
                    .font(.system(size: VType.micro))
                    .foregroundColor(Gotham.muted)
                Spacer(minLength: 8)
                Button("Cancel") { editing = false }
                    .buttonStyle(.plain)
                    .font(.system(size: VType.small, weight: .medium))
                    .foregroundColor(Gotham.muted)
                Button {
                    commitEdit()
                } label: {
                    Text("Send")
                        .font(.system(size: VType.small, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(AccentBackground(shape: Capsule()))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, isFullWindow ? 15 : 13)
        .padding(.vertical, isFullWindow ? 11 : 10)
        .frame(maxWidth: .infinity)
        .vigilSurface(radius: 16, fill: 0.10)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Gotham.brass.opacity(0.5), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .onExitCommand { editing = false }
    }

    private var bubble: some View {
        HStack(alignment: .center, spacing: 6) {
            HoverIconButton(systemName: "pencil", help: "Edit message") { beginEdit() }
                .opacity(hovering && canEdit ? 1 : 0)
                .allowsHitTesting(hovering && canEdit)

            Text(message.text)
                .font(.system(size: fontSize))
                .foregroundColor(Gotham.text)
                .textSelection(.enabled)
                .padding(.horizontal, isFullWindow ? 15 : 13)
                .padding(.vertical, isFullWindow ? 10 : 9)
                .vigilSurface(radius: 16, fill: 0.08)
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let names = message.imageNames, !names.isEmpty {
                HStack(spacing: 6) {
                    if names.count == 1, let only = names.first {
                        ImageThumb(fileName: only, width: 220, height: 160, fill: false)
                    } else {
                        ForEach(names, id: \.self) { name in
                            ImageThumb(fileName: name, width: 64, height: 64)
                        }
                    }
                }
            }

            if let name = message.attachmentName {
                HStack(spacing: 5) {
                    Image(systemName: "paperclip")
                        .font(.system(size: VType.micro))
                    Text(name)
                        .font(.system(size: VType.caption, weight: .medium))
                }
                .foregroundColor(Gotham.brass)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Gotham.brass.opacity(0.12)))
            }

            if editing {
                editor
            } else {
                bubble
            }
        }
        .frame(maxWidth: isFullWindow ? (editing ? 640 : 520) : .infinity, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, isFullWindow ? 80 : (editing ? 16 : 48))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(VMotion.hover, value: hovering)
    }
}

struct AssistantMessageView: View {
    let message: Message
    let isLive: Bool
    var isFullWindow: Bool = false
    var isLatest: Bool = false
    var onRetry: (() -> Void)? = nil
    var onRegenerate: (() -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    var onSelectVersion: ((Int) -> Void)? = nil
    @ObservedObject private var speaker = Speaker.shared
    @State private var hovering = false
    @State private var copied = false

    private var label: some View {
        HStack(spacing: 7) {
            SigilMark(color: Gotham.brass, active: isLive, size: 11)
            Text("Vigil")
                .font(.system(size: VType.caption, weight: .semibold))
                .foregroundColor(Gotham.muted)
            if Prefs.showMetricsBadge, let info = message.info, !isLive {
                Text("· \(info)")
                    .font(.system(size: VType.micro, design: .monospaced))
                    .foregroundColor(Gotham.muted.opacity(0.75))
            }
        }
    }

    private func chip(_ icon: String, _ title: String, tint: Color = Gotham.muted) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: VType.caption, weight: .medium))
        .foregroundColor(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    private var actionBar: some View {
        let isSpeaking = speaker.speakingID == message.id
        return HStack(spacing: 6) {
            Button {
                copyToClipboard(message.text)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
            } label: {
                chip(copied ? "checkmark" : "doc.on.doc",
                     copied ? "Copied" : "Copy",
                     tint: copied ? Gotham.brass : Gotham.muted)
            }
            .buttonStyle(PressableStyle())

            Button {
                speaker.toggle(message.text, id: message.id)
            } label: {
                chip(isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2",
                     isSpeaking ? "Stop" : "Read",
                     tint: isSpeaking ? Gotham.brass : Gotham.muted)
            }
            .buttonStyle(PressableStyle())

            if let onSelectVersion, let current = message.versionIndex,
               let total = message.versions?.count, total > 1 {
                versionSwitcher(current: current, total: total, select: onSelectVersion)
            }

            if let onRegenerate {
                Button(action: onRegenerate) {
                    chip("arrow.clockwise", "Regenerate")
                }
                .buttonStyle(PressableStyle())
            }
            Spacer(minLength: 0)
        }
        .opacity(hovering || copied || isSpeaking ? 1 : (isLatest ? 0.55 : 0))
        .animation(VMotion.hover, value: hovering)
    }

    private func versionSwitcher(current: Int, total: Int, select: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 4) {
            Button { select(current - 1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(PressableStyle())
                .disabled(current <= 0)
                .opacity(current <= 0 ? 0.35 : 1)
                .accessibilityLabel("Previous version")
            Text("\(current + 1)/\(total)")
                .monospacedDigit()
            Button { select(current + 1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(PressableStyle())
                .disabled(current >= total - 1)
                .opacity(current >= total - 1 ? 0.35 : 1)
                .accessibilityLabel("Next version")
        }
        .font(.system(size: VType.caption, weight: .medium))
        .foregroundColor(Gotham.muted)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    private func errorButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: VType.small, weight: .semibold))
            .foregroundColor(Gotham.text)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(PressableStyle())
    }

    private func errorCard(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Gotham.danger)
                Text(error)
                    .font(.system(size: isFullWindow ? VType.ui : VType.small))
                    .foregroundColor(Gotham.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if let onRetry {
                    errorButton("arrow.clockwise", "Retry", action: onRetry)
                }
                if let onOpenSettings, error.localizedCaseInsensitiveContains("settings") {
                    errorButton("gearshape", "Open Settings", action: onOpenSettings)
                }
            }
        }
        .padding(isFullWindow ? 14 : 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Gotham.danger.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Gotham.danger.opacity(0.35), lineWidth: 0.75)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isFullWindow ? 10 : 8) {
            if let error = message.error {
                errorCard(error)
            } else {
                label

                if message.text.isEmpty {
                    if isLive {
                        ThinkingDots()
                    } else {
                        Text("No response")
                            .font(.system(size: isFullWindow ? VType.ui : VType.small))
                            .foregroundColor(Gotham.muted)
                    }
                } else {
                    Markdown(message.text)
                        .markdownTheme(.vigil)
                        .markdownCodeSyntaxHighlighter(.vigil)
                        .textSelection(.enabled)
                    if isLive {
                        StreamCursor().padding(.top, 2)
                    }
                }

                if !isLive && !message.text.isEmpty {
                    actionBar
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, isFullWindow ? 0 : 4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

// MARK: - History drawer

struct ThreadSection: Identifiable {
    let title: String
    let items: [ChatThread]
    var id: String { title }
}

struct ThreadRow: View {
    let thread: ChatThread
    let isCurrent: Bool
    let locked: Bool
    var isStreaming: Bool = false
    var hasUnread: Bool = false
    let onOpen: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    var onRename: ((String) -> Void)? = nil
    @State private var hovering = false
    @State private var confirming = false
    @State private var renaming = false
    @State private var draft = ""
    @FocusState private var draftFocused: Bool

    private var countLabel: String {
        let n = thread.messages.filter { !isPlaceholder($0) && $0.error == nil && ($0.isUser || !$0.text.isEmpty) }.count
        return n == 1 ? "1 message" : "\(n) messages"
    }

    private var stamp: String {
        let d = thread.updatedAt
        return Calendar.current.isDateInToday(d)
            ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.month(.abbreviated).day())
    }

    private var canDelete: Bool { !(locked && isCurrent) }
    private var isPinned: Bool { thread.pinned ?? false }

    private func beginRename() {
        guard onRename != nil else { return }
        draft = thread.title
        renaming = true
        DispatchQueue.main.async { draftFocused = true }
    }

    private func commitRename() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = false
        guard !trimmed.isEmpty, trimmed != thread.title else { return }
        onRename?(trimmed)
    }

    /// Spinner while this thread is streaming; a glowing dot when it finished in the background.
    private var statusMark: some View {
        ZStack {
            if isStreaming {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            } else {
                Circle()
                    .fill(isCurrent || hasUnread ? Gotham.brass : (isPinned ? Gotham.brass.opacity(0.45) : Color.clear))
                    .frame(width: 5, height: 5)
                    .shadow(color: Gotham.brass.opacity(hasUnread && !isCurrent ? 0.9 : 0), radius: 3)
            }
        }
        .frame(width: 10, height: 10)
    }

    private var openButton: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                statusMark
                VStack(alignment: .leading, spacing: 3) {
                    Text(thread.title)
                        .font(.system(size: VType.ui, weight: hasUnread ? .semibold : .medium))
                        .foregroundColor(Gotham.text)
                        .lineLimit(1)
                    Text("\(countLabel) · \(stamp)")
                        .font(.system(size: VType.caption))
                        .foregroundColor(Gotham.muted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked && !isCurrent)
        .simultaneousGesture(TapGesture(count: 2).onEnded { beginRename() })
    }

    private var renameField: some View {
        HStack(spacing: 8) {
            statusMark
            TextField("Title", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: VType.ui, weight: .medium))
                .foregroundColor(Gotham.text)
                .focused($draftFocused)
                .onSubmit { commitRename() }
                .onExitCommand { renaming = false }
                .onChange(of: draftFocused) { _, focused in
                    if !focused && renaming { commitRename() }
                }
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            if renaming { renameField } else { openButton }

            if !renaming && (hovering || isPinned) {
                Button(action: onPin) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: VType.micro))
                        .foregroundColor(isPinned ? Gotham.brass : Gotham.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(PressableStyle())
                .help(isPinned ? "Unpin" : "Pin")
                .accessibilityLabel(isPinned ? "Unpin conversation" : "Pin conversation")
            }

            if !renaming && (hovering || confirming) && canDelete {
                Button {
                    if confirming { onDelete() } else { confirming = true }
                } label: {
                    if confirming {
                        Text("Delete?")
                            .font(.system(size: VType.caption, weight: .semibold))
                            .foregroundColor(Gotham.danger)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Gotham.danger.opacity(0.15)))
                    } else {
                        Image(systemName: "trash")
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.muted)
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(PressableStyle())
                .transition(.opacity)
                .accessibilityLabel(confirming ? "Confirm delete conversation" : "Delete conversation")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCurrent || renaming ? Color.white.opacity(0.09) : (hovering ? Color.white.opacity(0.05) : Color.clear)))
        .opacity(locked && !isCurrent ? 0.45 : 1)
        .contextMenu {
            if onRename != nil {
                Button("Rename") { beginRename() }
            }
            Button(isPinned ? "Unpin" : "Pin", action: onPin)
            if canDelete {
                Divider()
                Button("Delete…") { confirming = true }
            }
        }
        .onHover { inside in
            hovering = inside
            if !inside { confirming = false }
        }
        .animation(VMotion.hover, value: hovering)
        .animation(VMotion.hover, value: confirming)
    }
}

struct HistoryDrawer: View {
    let threads: [ChatThread]
    let currentID: UUID
    let isTemporary: Bool
    let locked: Bool
    let streamingIDs: Set<UUID>
    let unreadIDs: Set<UUID>
    let onNew: () -> Void
    let onOpen: (ChatThread) -> Void
    let onPin: (ChatThread) -> Void
    let onDelete: (ChatThread) -> Void
    let onRename: (ChatThread, String) -> Void
    let onExport: () -> Void
    let onClose: () -> Void
    @State private var searchText = ""

    private var filteredThreads: [ChatThread] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return threads }
        return threads.filter { t in
            t.title.lowercased().contains(q) ||
            t.messages.contains(where: { $0.text.lowercased().contains(q) })
        }
    }

    private var sections: [ThreadSection] {
        let cal = Calendar.current
        let sorted = filteredThreads.sorted { $0.updatedAt > $1.updatedAt }
        var pinned: [ChatThread] = []
        var today: [ChatThread] = []
        var yesterday: [ChatThread] = []
        var week: [ChatThread] = []
        var older: [ChatThread] = []
        for t in sorted {
            if t.pinned == true {
                pinned.append(t)
            } else if cal.isDateInToday(t.updatedAt) {
                today.append(t)
            } else if cal.isDateInYesterday(t.updatedAt) {
                yesterday.append(t)
            } else if let days = cal.dateComponents([.day], from: t.updatedAt, to: Date()).day, days < 7 {
                week.append(t)
            } else {
                older.append(t)
            }
        }
        return [
            ThreadSection(title: "Pinned", items: pinned),
            ThreadSection(title: "Today", items: today),
            ThreadSection(title: "Yesterday", items: yesterday),
            ThreadSection(title: "Previous 7 days", items: week),
            ThreadSection(title: "Earlier", items: older)
        ].filter { !$0.items.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("History")
                    .font(.system(size: VType.title - 1, weight: .semibold))
                    .foregroundColor(Gotham.text)
                Spacer()
                HoverIconButton(systemName: "square.and.arrow.up", help: "Copy current thread as Markdown", action: onExport)
                HoverIconButton(systemName: "xmark", help: "Close", action: onClose)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Rectangle().fill(Gotham.hairline).frame(height: 1)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.muted)
                TextField("Search conversations…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: VType.small))
                    .foregroundColor(Gotham.text)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
            .padding(.horizontal, 12)
            .padding(.top, 10)

            Button(action: onNew) {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: VType.caption, weight: .bold))
                    Text("New conversation")
                        .font(.system(size: VType.small, weight: .medium))
                    Spacer()
                }
                .foregroundColor(Gotham.brass)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Gotham.brass.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Gotham.brass.opacity(0.28), lineWidth: 0.75))
            }
            .buttonStyle(PressableStyle())
            .disabled(locked)
            .opacity(locked ? 0.45 : 1)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            if sections.isEmpty {
                Spacer()
                Text(searchText.isEmpty ? "No saved conversations yet." : "No matching threads.")
                    .font(.system(size: VType.small))
                    .foregroundColor(Gotham.muted)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(section.title)
                                    .font(.system(size: VType.caption, weight: .medium))
                                    .foregroundColor(Gotham.muted)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 4)
                                ForEach(section.items) { thread in
                                    ThreadRow(
                                        thread: thread,
                                        isCurrent: !isTemporary && thread.id == currentID,
                                        locked: locked,
                                        isStreaming: streamingIDs.contains(thread.id),
                                        hasUnread: unreadIDs.contains(thread.id),
                                        onOpen: { onOpen(thread) },
                                        onPin: { onPin(thread) },
                                        onDelete: { onDelete(thread) },
                                        onRename: { onRename(thread, $0) })
                                }
                            }
                        }
                    }
                    .padding(10)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(minWidth: 260, idealWidth: 290, maxWidth: 320)
        .frame(maxHeight: .infinity)
        .vigilGlass(cornerRadius: 22, tint: Gotham.bottom.opacity(0.55))
        .padding(10)
    }
}

// MARK: - Settings

/// One card per provider: key (Keychain), model ID with a picker, and a Test connection button.
private struct ProviderSettingsCard: View {
    enum TestState: Equatable {
        case idle
        case testing
        case ok(Int)
        case failed(String)
    }

    let provider: Provider
    @Binding var apiKey: String
    @Binding var model: String
    @AppStorage("ollamaHost") private var ollamaHost: String = Prefs.defaultOllamaHost
    @State private var models: [String] = []
    @State private var state: TestState = .idle

    @ViewBuilder
    private var statusLabel: some View {
        switch state {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundColor(Gotham.muted)
            }
        case .ok(let count):
            Label(count == 1 ? "Connected · 1 model available" : "Connected · \(count) models available",
                  systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundColor(Gotham.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(provider.rawValue)
                    .font(.system(size: VType.ui, weight: .semibold))
                    .foregroundColor(Gotham.text)
                Spacer()
                Button {
                    runTest()
                } label: {
                    Text(state == .testing ? "Testing…" : "Test connection")
                        .font(.system(size: VType.caption, weight: .semibold))
                        .foregroundColor(Gotham.brass)
                }
                .buttonStyle(.plain)
                .disabled(state == .testing)
            }

            if provider.needsKey {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: VType.micro))
                        .foregroundColor(apiKey.isEmpty ? Gotham.muted : Gotham.brass)
                        .frame(width: 14)
                    SecureField(provider.keyHint, text: $apiKey)
                        .textFieldStyle(.plain)
                        .font(.system(size: VType.small, design: .monospaced))
                        .foregroundColor(Gotham.text)
                        .onChange(of: apiKey) { _, newValue in
                            Keychain.set(newValue, account: provider.keychainAccount)
                            if state != .idle { state = .idle }
                        }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.30)))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(apiKey.isEmpty ? Gotham.hairline : Gotham.brass.opacity(0.35), lineWidth: 0.75)
                )
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "network")
                        .font(.system(size: VType.micro))
                        .foregroundColor(Gotham.muted)
                        .frame(width: 14)
                    TextField(Prefs.defaultOllamaHost, text: $ollamaHost)
                        .textFieldStyle(.plain)
                        .font(.system(size: VType.small, design: .monospaced))
                        .foregroundColor(Gotham.text)
                        .onChange(of: ollamaHost) { _, _ in
                            if state != .idle { state = .idle }
                        }
                    if ollamaHost != Prefs.defaultOllamaHost && !ollamaHost.isEmpty {
                        Button("Reset") { ollamaHost = Prefs.defaultOllamaHost }
                            .buttonStyle(.plain)
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.brass)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.30)))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Gotham.hairline, lineWidth: 0.75)
                )
            }

            HStack(spacing: 8) {
                TextField(provider.defaultModel, text: $model)
                    .textFieldStyle(.plain)
                    .font(.system(size: VType.small, design: .monospaced))
                    .foregroundColor(Gotham.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.30)))

                if !models.isEmpty {
                    Menu("Models") {
                        ForEach(models, id: \.self) { name in
                            Button(name) { model = name }
                        }
                    }
                    .fixedSize()
                }
            }

            if !models.isEmpty && !model.isEmpty && !models.contains(model) {
                Text("That model ID isn't in this account's list. Pick one from Models.")
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.brass)
            }

            statusLabel
                .font(.system(size: VType.caption, weight: .medium))

            if provider == .ollama {
                Text("Runs locally (or on a custom OpenAI-compatible port such as LM Studio). Default: http://localhost:11434.")
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .vigilSurface(radius: 12, fill: 0.04)
        .task {
            if provider == .ollama {
                let list = await LLMClient.ollamaModels()
                await MainActor.run {
                    models = list
                    ModelCatalog.shared.store(list, for: .ollama)
                }
            }
        }
    }

    private func runTest() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider.needsKey && key.isEmpty {
            state = .failed("Enter an API key first.")
            return
        }
        state = .testing
        Task {
            do {
                let list = try await LLMClient.listModels(provider: provider, apiKey: key)
                await MainActor.run {
                    models = list
                    ModelCatalog.shared.store(list, for: provider)
                    if provider == .ollama && list.isEmpty {
                        state = .failed("Ollama isn't running, or no models are installed yet.")
                    } else {
                        state = .ok(list.count)
                    }
                }
            } catch {
                await MainActor.run { state = .failed(error.localizedDescription) }
            }
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: VType.ui, weight: .medium))
                    .foregroundColor(Gotham.text)
                Text(subtitle)
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.vertical, 12)
    }
}

struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case general = "General"
        case appearance = "Appearance"
        case notifications = "Notifications"
        case voice = "Voice"
        case configuration = "Configuration"
        case personalization = "Personalization"
        case shortcuts = "Keyboard shortcuts"
        case data = "Data & Privacy"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "sun.max"
            case .notifications: return "bell"
            case .voice: return "mic"
            case .configuration: return "cpu"
            case .personalization: return "face.smiling"
            case .shortcuts: return "bolt.square"
            case .data: return "lock.shield"
            }
        }

        var subtitle: String {
            switch self {
            case .general: return "Startup, hotkey, and system permissions"
            case .appearance: return "Choose the colors and fonts you see in the app"
            case .notifications: return "Choose which notifications you get and how you get them"
            case .voice: return "Dictation and read-aloud preferences"
            case .configuration: return "Models, endpoints, and API keys"
            case .personalization: return "Persona, tone, and response behavior"
            case .shortcuts: return "Keyboard shortcuts across Vigil"
            case .data: return "Conversation storage, export, and reset"
            }
        }

        var keywords: [String] {
            switch self {
            case .general: return ["hotkey", "login", "startup", "accessibility", "clipboard", "metrics", "tokens", "setup", "welcome"]
            case .appearance: return ["theme", "accent", "background", "foreground", "hex", "font", "size", "color"]
            case .notifications: return ["desktop", "alerts", "sound", "dot", "badge", "completion", "unfocused"]
            case .voice: return ["speech", "mic", "dictation", "read aloud", "tts", "auto read"]
            case .configuration: return ["model", "groq", "openai", "anthropic", "ollama", "url", "port", "lm studio", "api", "key", "offline", "fallback", "test"]
            case .personalization: return ["persona", "coder", "editor", "translator", "concise", "prompt", "length", "temperature"]
            case .shortcuts: return ["keyboard", "shortcut", "command", "hotkey", "temporary", "history", "slash"]
            case .data: return ["export", "import", "backup", "restore", "json", "markdown", "clear", "history", "delete", "privacy", "keychain", "save"]
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var hotkeys = HotKeyManager.shared
    @State private var selectedSection: Section = .configuration
    @State private var searchQuery = ""
    @State private var confirmingClearAll = false
    @State private var exportedNotice = false
    @State private var backupStatus: (text: String, isError: Bool)? = nil

    // General
    @AppStorage("hotkey") private var hotkeyRaw: String = HotKeyPreset.optSpace.rawValue
    @AppStorage("showMetricsBadge") private var showMetricsBadge: Bool = true
    @AppStorage("clipboardFallback") private var clipboardFallback: Bool = true
    @AppStorage("onboardingDone") private var onboardingDone: Bool = false
    @State private var launchAtLogin: Bool = LaunchAtLogin.isEnabled

    // Appearance
    @AppStorage("themePreset") private var themePresetRaw: String = ThemePreset.obsidian.rawValue
    @AppStorage("accent") private var accentRaw: String = AccentChoice.brass.rawValue
    @AppStorage("backgroundHex") private var backgroundHex: String = "#0A0B0D"
    @AppStorage("foregroundHex") private var foregroundHex: String = "#E8E8EC"
    @AppStorage("uiFont") private var uiFontRaw: String = UIFontChoice.system.rawValue
    @AppStorage("textSize") private var textSize: Double = 13.5

    // Notifications
    @AppStorage("completionNotify") private var completionNotifyRaw: String = CompletionNotifyMode.unfocused.rawValue
    @AppStorage("dotNotifications") private var dotNotifications: Bool = true
    @AppStorage("notificationSound") private var notificationSoundRaw: String = NotificationSoundChoice.default.rawValue

    // Voice
    @AppStorage("autoReadReplies") private var autoReadReplies: Bool = false

    // Configuration (Models + Keys)
    @AppStorage("model.Groq") private var groqModel: String = Provider.groq.defaultModel
    @AppStorage("model.OpenAI") private var openaiModel: String = Provider.openai.defaultModel
    @AppStorage("model.Anthropic") private var anthropicModel: String = Provider.anthropic.defaultModel
    @AppStorage("model.Ollama") private var ollamaModel: String = Provider.ollama.defaultModel
    @AppStorage("fallbackLocal") private var fallbackLocal: Bool = false
    @State private var groqKey = Keychain.get(Provider.groq.keychainAccount) ?? ""
    @State private var openaiKey = Keychain.get(Provider.openai.keychainAccount) ?? ""
    @State private var anthropicKey = Keychain.get(Provider.anthropic.keychainAccount) ?? ""

    // Personalization
    @AppStorage("persona") private var personaRaw: String = Persona.standard.rawValue
    @AppStorage("length") private var lengthRaw: String = ResponseLength.balanced.rawValue
    @AppStorage("customPrompt") private var customPrompt: String = ""
    @AppStorage("customTemp") private var customTemp: Bool = false
    @AppStorage("temperature") private var temperature: Double = 0.7
    @AppStorage("maxTokens") private var maxTokens: Int = 0

    private var appSections: [Section] {
        [.general, .appearance, .notifications, .voice, .configuration, .personalization, .shortcuts]
    }

    private func matchesSearch(_ section: Section) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return section.rawValue.lowercased().contains(q) ||
               section.subtitle.lowercased().contains(q) ||
               section.keywords.contains(where: { $0.contains(q) })
    }

    var body: some View {
        ZStack {
            AmbientBackdrop()

            HStack(spacing: 0) {
                // Left sidebar
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        SigilMark(size: 16)
                        Text("Settings")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Gotham.text)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)

                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.muted)
                        TextField("Search", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: VType.small))
                            .foregroundColor(Gotham.text)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: VType.caption))
                                    .foregroundColor(Gotham.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Gotham.hairline, lineWidth: 1)
                    )

                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("App")
                                .font(.system(size: VType.caption, weight: .medium))
                                .foregroundColor(Gotham.muted)
                                .padding(.horizontal, 10)
                                .padding(.top, 4)
                                .padding(.bottom, 2)

                            ForEach(appSections.filter(matchesSearch)) { section in
                                sidebarItem(section)
                            }

                            if matchesSearch(.data) {
                                Text("Data & Privacy")
                                    .font(.system(size: VType.caption, weight: .medium))
                                    .foregroundColor(Gotham.muted)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 12)
                                    .padding(.bottom, 2)

                                sidebarItem(.data)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(14)
                .frame(width: 225)
                .background(Color.black.opacity(0.28))

                Rectangle().fill(Gotham.hairline).frame(width: 1)

                // Right detail pane
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(selectedSection.rawValue)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(Gotham.text)
                        Text(selectedSection.subtitle)
                            .font(.system(size: VType.small))
                            .foregroundColor(Gotham.muted)
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 22)
                    .padding(.bottom, 16)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            detailContent
                        }
                        .padding(.horizontal, 26)
                        .padding(.bottom, 24)
                    }

                    Rectangle().fill(Gotham.hairline).frame(height: 1)

                    HStack {
                        Text("Changes apply immediately")
                            .font(.system(size: VType.caption))
                            .foregroundColor(Gotham.muted)
                        Spacer()
                        Button {
                            dismiss()
                            WindowManager.shared.closeSettings()
                        } label: {
                            Text("Done")
                                .font(.system(size: VType.small, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 7)
                                .background(AccentBackground(shape: Capsule()))
                        }
                        .buttonStyle(PressableStyle())
                        .keyboardShortcut(.defaultAction)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }
        }
        .frame(width: 740, height: 530)
        .preferredColorScheme(.dark)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
            appState.refreshAccessibility()
        }
    }

    private func sidebarItem(_ section: Section) -> some View {
        let active = selectedSection == section
        return Button {
            selectedSection = section
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 13))
                    .foregroundColor(active ? Gotham.text : Gotham.muted)
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(.system(size: VType.ui, weight: active ? .medium : .regular))
                    .foregroundColor(active ? Gotham.text : Gotham.text.opacity(0.82))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Color.white.opacity(0.11) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .general:
            generalSection
        case .appearance:
            appearanceSection
        case .notifications:
            notificationsSection
        case .voice:
            voiceSection
        case .configuration:
            configurationSection
        case .personalization:
            personalizationSection
        case .shortcuts:
            shortcutsSection
        case .data:
            dataSection
        }
    }

    // MARK: Sections

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: "Global Hotkey", subtitle: "Toggle Vigil from anywhere on macOS") {
                Picker("", selection: $hotkeyRaw) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                .onChange(of: hotkeyRaw) { _, newValue in
                    if let preset = HotKeyPreset(rawValue: newValue) {
                        HotKeyManager.shared.register(preset)
                    }
                }
            }

            if let error = hotkeys.registrationError {
                Text(error)
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Launch at login", subtitle: "Start Vigil in the menu bar when you log in") {
                Toggle("", isOn: $launchAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: launchAtLogin) { _, on in
                        LaunchAtLogin.set(on)
                    }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Response telemetry", subtitle: "Show latency, token estimate, and provider under replies") {
                Toggle("", isOn: $showMetricsBadge)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Accessibility permission", subtitle: "Required to read highlighted text from other apps") {
                if appState.axTrusted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .font(.system(size: VType.small, weight: .medium))
                        .foregroundColor(.green)
                } else {
                    Button("Open System Settings") { requestAccessibility() }
                        .buttonStyle(.bordered)
                }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Copy fallback for selected text", subtitle: "When an app doesn't expose its selection, Vigil briefly presses ⌘C and then restores your clipboard") {
                Toggle("", isOn: $clipboardFallback)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Setup guide", subtitle: "Show the welcome screen again next time Vigil opens") {
                Button("Run Setup Again") { onboardingDone = false }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Visual style")
                .font(.system(size: VType.ui, weight: .semibold))
                .foregroundColor(Gotham.text)
                .padding(.bottom, 6)

            SettingsRow(title: "Theme", subtitle: "Start with a preset, then adjust its colors and fonts") {
                HStack(spacing: 8) {
                    Button {
                        themePresetRaw = ThemePreset.obsidian.rawValue
                        backgroundHex = ThemePreset.obsidian.bottomHex
                        foregroundHex = "#E8E8EC"
                        accentRaw = AccentChoice.brass.rawValue
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12))
                            .foregroundColor(Gotham.muted)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .help("Reset theme to Obsidian")
                    .accessibilityLabel("Reset theme to Obsidian")

                    Picker("", selection: $themePresetRaw) {
                        ForEach(ThemePreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 145)
                    .onChange(of: themePresetRaw) { _, newValue in
                        if let preset = ThemePreset(rawValue: newValue) {
                            backgroundHex = preset.bottomHex
                        }
                    }
                }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Accent", subtitle: "Set the color for highlights and selected controls") {
                Menu {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            accentRaw = choice.rawValue
                        } label: {
                            Label(choice.rawValue, systemImage: accentRaw == choice.rawValue ? "checkmark" : "circle.fill")
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(AccentChoice.current.color)
                            .frame(width: 10, height: 10)
                        Text(AccentChoice.current.rawValue)
                            .font(.system(size: VType.small, weight: .medium))
                            .foregroundColor(Gotham.text)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Gotham.muted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Gotham.brass, lineWidth: 1.2))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Background", subtitle: "Set the color behind app content") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(colorFromHex(backgroundHex) ?? Gotham.bottom)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    TextField("#0A0B0D", text: $backgroundHex)
                        .textFieldStyle(.plain)
                        .font(.system(size: VType.small, design: .monospaced))
                        .foregroundColor(Gotham.text)
                        .frame(width: 72)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(Gotham.hairline, lineWidth: 1))
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Foreground", subtitle: "Choose the main text color") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(colorFromHex(foregroundHex) ?? Gotham.text)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    TextField("#E8E8EC", text: $foregroundHex)
                        .textFieldStyle(.plain)
                        .font(.system(size: VType.small, design: .monospaced))
                        .foregroundColor(Gotham.text)
                        .frame(width: 72)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(Gotham.hairline, lineWidth: 1))
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Font", subtitle: "Set the font for menus and controls") {
                Picker("", selection: $uiFontRaw) {
                    ForEach(UIFontChoice.allCases) { font in
                        Text(font.rawValue).tag(font.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Message text size", subtitle: "Adjust reading size (\(Int(textSize)) pt)") {
                Slider(value: $textSize, in: 12...17, step: 0.5)
                    .tint(Gotham.brass)
                    .frame(width: 150)
            }
        }
    }

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Desktop notifications")
                .font(.system(size: VType.ui, weight: .semibold))
                .foregroundColor(Gotham.text)
                .padding(.bottom, 6)

            SettingsRow(title: "System notification permissions", subtitle: "Allow macOS banners and alerts for Vigil") {
                Button("Open System Settings") {
                    NotificationService.requestPermissionIfNeeded()
                    NotificationService.openSystemNotificationSettings()
                }
                .buttonStyle(.bordered)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Turn completion notifications", subtitle: "Set when Vigil alerts you that a reply is finished") {
                Picker("", selection: $completionNotifyRaw) {
                    ForEach(CompletionNotifyMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 185)
                .onChange(of: completionNotifyRaw) { _, newValue in
                    if newValue != CompletionNotifyMode.off.rawValue {
                        NotificationService.requestPermissionIfNeeded()
                    }
                }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Enable menu bar dot notifications", subtitle: "Highlight the Vigil menu bar icon when a reply finishes in the background") {
                Toggle("", isOn: $dotNotifications)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Notification sound", subtitle: "Sound played when a response completes") {
                Picker("", selection: $notificationSoundRaw) {
                    ForEach(NotificationSoundChoice.allCases) { sound in
                        Text(sound.rawValue).tag(sound.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 125)
            }
        }
    }

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: "Auto-read assistant replies", subtitle: "Automatically speak finished responses aloud") {
                Toggle("", isOn: $autoReadReplies)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Stop speech playback", subtitle: "Immediately silence active text-to-speech") {
                Button("Stop Speaking") {
                    Speaker.shared.stop()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var configurationSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Providers")
                .font(.system(size: VType.ui, weight: .semibold))
                .foregroundColor(Gotham.text)

            Text("API keys are stored in your Mac's Keychain. Use Test connection to verify a key and load the models it can use.")
                .font(.system(size: VType.caption))
                .foregroundColor(Gotham.muted)
                .fixedSize(horizontal: false, vertical: true)

            ProviderSettingsCard(provider: .groq, apiKey: $groqKey, model: $groqModel)
            ProviderSettingsCard(provider: .openai, apiKey: $openaiKey, model: $openaiModel)
            ProviderSettingsCard(provider: .anthropic, apiKey: $anthropicKey, model: $anthropicModel)
            ProviderSettingsCard(provider: .ollama, apiKey: .constant(""), model: $ollamaModel)

            Toggle("Auto-fallback to local Ollama when offline", isOn: $fallbackLocal)
                .font(.system(size: VType.small))
                .foregroundColor(Gotham.text)
                .padding(.top, 4)
        }
    }

    private var personalizationSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsRow(title: "Persona", subtitle: "Choose Vigil's default role and tone") {
                Picker("", selection: $personaRaw) {
                    ForEach(Persona.allCases) { p in
                        Text(p.rawValue).tag(p.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }

            if personaRaw == Persona.custom.rawValue {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Custom System Prompt")
                        .font(.system(size: VType.caption, weight: .medium))
                        .foregroundColor(Gotham.muted)
                    TextEditor(text: $customPrompt)
                        .font(.system(size: VType.small))
                        .frame(height: 80)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.30)))
                }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Response length", subtitle: "Control how concise or thorough answers are") {
                Picker("", selection: $lengthRaw) {
                    ForEach(ResponseLength.allCases) { l in
                        Text(l.rawValue).tag(l.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Custom temperature", subtitle: "Override model creativity (\(String(format: "%.1f", temperature)))") {
                HStack(spacing: 10) {
                    if customTemp {
                        Slider(value: $temperature, in: 0...1.5, step: 0.1)
                            .tint(Gotham.brass)
                            .frame(width: 110)
                    }
                    Toggle("", isOn: $customTemp)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Max tokens", subtitle: "0 lets the provider decide automatically") {
                TextField("0", value: $maxTokens, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 85)
            }
        }
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            shortcutRow("Toggle Vigil popover", Prefs.hotkey.rawValue)
            Divider().overlay(Gotham.hairline)
            shortcutRow("Open Vigil Studio (Full View)", "⌘ ⇧ W")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Open Settings", "⌘ ,")
            Divider().overlay(Gotham.hairline)
            shortcutRow("New conversation", "⌘ N")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Toggle Temporary Chat", "⌘ ⇧ T")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Toggle History drawer", "⌘ Y")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Focus message input", "⌘ L")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Previous / next prompt", "↑ / ↓ (empty)")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Slash commands", "/explain, /fix, /summarize…")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Copy latest reply", "⌘ ⇧ C")
            Divider().overlay(Gotham.hairline)
            shortcutRow("Send message / New line", "↩ / ⇧ ↩")
        }
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: VType.ui))
                .foregroundColor(Gotham.text)
            Spacer()
            Text(keys)
                .font(.system(size: VType.caption, weight: .semibold, design: .monospaced))
                .foregroundColor(Gotham.brass)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
        }
        .padding(.vertical, 11)
    }

    private func saveMarkdownFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Vigil conversation.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? appState.exportCurrentThreadMarkdown().write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func exportBackupFile() {
        guard let data = appState.exportBackupJSON() else {
            backupStatus = ("Couldn't encode backup JSON.", true)
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Vigil-Backup.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                backupStatus = ("Saved backup (\(appState.threads.count) threads).", false)
            } catch {
                backupStatus = (error.localizedDescription, true)
            }
        }
    }

    private func restoreBackupFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                switch appState.restoreBackupJSON(data) {
                case .success(let count):
                    backupStatus = (count == 1 ? "Restored 1 thread and settings." : "Restored \(count) threads and settings.", false)
                case .failure(let error):
                    backupStatus = (error.localizedDescription, true)
                }
            } catch {
                backupStatus = (error.localizedDescription, true)
            }
        }
    }

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: "Export current conversation", subtitle: "Copy the active thread to the clipboard as Markdown") {
                Button(exportedNotice ? "Copied!" : "Copy Markdown") {
                    copyToClipboard(appState.exportCurrentThreadMarkdown())
                    exportedNotice = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exportedNotice = false }
                }
                .buttonStyle(.bordered)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Save conversation as file", subtitle: "Write the active thread to a .md file") {
                Button("Save…") { saveMarkdownFile() }
                    .buttonStyle(.bordered)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "JSON backup & restore", subtitle: "Export or merge saved threads and preferences as JSON (excludes API keys and images)") {
                HStack(spacing: 8) {
                    Button("Backup JSON…") { exportBackupFile() }
                        .buttonStyle(.bordered)
                    Button("Restore JSON…") { restoreBackupFile() }
                        .buttonStyle(.bordered)
                        .disabled(appState.anyStreaming)
                }
            }

            if let backupStatus {
                Text(backupStatus.text)
                    .font(.system(size: VType.caption, weight: .medium))
                    .foregroundColor(backupStatus.isError ? Gotham.danger : .green)
                    .padding(.bottom, 10)
            }

            Divider().overlay(Gotham.hairline)

            SettingsRow(title: "Clear all saved threads", subtitle: "Permanently delete local conversation history (\(appState.threads.count) threads)") {
                if confirmingClearAll {
                    HStack(spacing: 8) {
                        Button("Cancel") { confirmingClearAll = false }
                            .buttonStyle(.bordered)
                        Button("Confirm Delete") {
                            appState.clearAllThreads()
                            confirmingClearAll = false
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Gotham.danger)
                    }
                } else {
                    Button("Clear All") { confirmingClearAll = true }
                        .buttonStyle(.bordered)
                        .disabled(appState.anyStreaming || appState.threads.isEmpty)
                }
            }

            Divider().overlay(Gotham.hairline)

            VStack(alignment: .leading, spacing: 6) {
                Text("How your data is handled")
                    .font(.system(size: VType.ui, weight: .medium))
                    .foregroundColor(Gotham.text)
                Text("Messages, attachment text and attached images are sent to the provider you select (Groq, OpenAI, Anthropic, or your local Ollama). Conversations are saved as plain JSON in ~/Library/Application Support/Vigil on this Mac, and attached images are kept in its images folder. API keys are stored in the macOS Keychain. Temporary Chat keeps a conversation out of your history.")
                    .font(.system(size: VType.caption))
                    .foregroundColor(Gotham.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Scroll tracking

private struct BottomMarkerKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ViewportHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ContextTrimDivider: View {
    let dropped: Int

    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Gotham.hairline).frame(height: 1)
            Text(dropped == 1 ? "1 earlier message not sent to the model"
                              : "\(dropped) earlier messages not sent to the model")
                .font(.system(size: VType.micro, weight: .medium))
                .foregroundColor(Gotham.muted)
                .fixedSize()
            Rectangle().fill(Gotham.hairline).frame(height: 1)
        }
        .help("This conversation is longer than fits in one request. Start a new thread to keep full context.")
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Main View

struct ContentView: View {
    var isFullWindow: Bool = false

    @StateObject private var appState = AppState.shared
    @StateObject private var dictation = Dictation()
    @ObservedObject private var catalog = ModelCatalog.shared
    @State private var inputText = ""
    @State private var dictationBase = ""
    @FocusState private var inputFocused: Bool
    @AppStorage("activeProvider") private var activeProvider: Provider = .groq
    @AppStorage("uiFont") private var uiFontRaw: String = UIFontChoice.system.rawValue
    @AppStorage("onboardingDone") private var onboardingDone: Bool = false

    @State private var hasAnyKey = true
    @State private var showHistory = false

    @State private var selectedContext: String? = nil
    @State private var attachedFile: (name: String, text: String)? = nil
    @State private var attachedImages: [PendingImage] = []
    @State private var pinnedToBottom = true
    @State private var viewportHeight: CGFloat = 0
    @State private var historyCursor: Int? = nil

    @State private var notice: String? = nil
    @State private var noticeToken = UUID()

    private var matchingSlashCommands: [SlashCommand] {
        guard !inputText.contains("\n") else { return [] }
        return SlashCommand.matching(query: inputText)
    }

    private var showJumpButton: Bool {
        !pinnedToBottom && !appState.visibleMessages.isEmpty
    }

    private var showOnboarding: Bool {
        !onboardingDone && !hasAnyKey
    }

    /// The provider and model this thread uses: its own pick, or the default for new threads.
    private var currentProvider: Provider { appState.threadProviderOverride ?? activeProvider }
    private var currentModel: String { appState.effectiveModel(for: currentProvider) }

    private var accent: Color {
        currentProvider == .ollama ? Gotham.frost : Gotham.brass
    }

    private var columnMaxWidth: CGFloat {
        isFullWindow ? 780 : .infinity
    }

    private var messageTransition: AnyTransition {
        .opacity.combined(with: .offset(y: 10))
    }

    private var activeFontDesign: Font.Design {
        (UIFontChoice(rawValue: uiFontRaw) ?? .system).fontDesign
    }

    var body: some View {
        ZStack {
            AmbientBackdrop()

            HStack(spacing: 0) {
                if isFullWindow {
                    leftNavRail
                    Rectangle().fill(Gotham.hairline).frame(width: 1)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: isFullWindow ? 26 : 20) {
                            if appState.visibleMessages.isEmpty {
                                WelcomeEmptyView(isFullWindow: isFullWindow, isTemporary: appState.isTemporaryChat) { seed in
                                    inputText = inputText.isEmpty ? seed : seed + "\n\n" + inputText
                                    inputFocused = true
                                }
                                .id(appState.currentID)
                            } else {
                                let cutoff = appState.contextCutoff(provider: currentProvider)
                                ForEach(appState.visibleMessages) { message in
                                    if let cutoff, cutoff.id == message.id {
                                        ContextTrimDivider(dropped: cutoff.dropped)
                                    }
                                    if message.isUser {
                                        UserMessageView(
                                            message: message,
                                            isFullWindow: isFullWindow,
                                            canEdit: !appState.isStreaming,
                                            onEdit: { newText in
                                                appState.editAndResend(messageID: message.id,
                                                                       newText: newText,
                                                                       provider: activeProvider)
                                            }
                                        )
                                        .transition(messageTransition)
                                    } else {
                                        let isLast = message.id == appState.visibleMessages.last?.id
                                        AssistantMessageView(
                                            message: message,
                                            isLive: appState.isStreaming && message.id == appState.messages.last?.id,
                                            isFullWindow: isFullWindow,
                                            isLatest: isLast,
                                            onRetry: message.error != nil ? {
                                                appState.retryLastMessage(provider: activeProvider)
                                            } : nil,
                                            onRegenerate: (isLast && !appState.isStreaming && message.error == nil) ? {
                                                appState.regenerateLastReply(provider: activeProvider)
                                            } : nil,
                                            onOpenSettings: message.error != nil ? {
                                                WindowManager.shared.showSettings()
                                            } : nil,
                                            onSelectVersion: (isLast && !appState.isStreaming && message.versionCount > 1) ? { index in
                                                appState.selectVersion(messageID: message.id, to: index)
                                            } : nil)
                                        .transition(messageTransition)
                                    }
                                }
                            }
                            Color.clear.frame(height: 1).id("bottom")
                                .background(
                                    GeometryReader { geo in
                                        Color.clear.preference(
                                            key: BottomMarkerKey.self,
                                            value: geo.frame(in: .named("chatScroll")).maxY)
                                    }
                                )
                        }
                        .animation(VMotion.spring, value: appState.visibleMessages.count)
                        .frame(maxWidth: .infinity, minHeight: isFullWindow ? 420 : 300, alignment: appState.visibleMessages.isEmpty ? .center : .top)
                        .padding(.horizontal, isFullWindow ? 24 : 16)
                        .padding(.vertical, isFullWindow ? 20 : 10)
                        .frame(maxWidth: columnMaxWidth)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                    .coordinateSpace(name: "chatScroll")
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: ViewportHeightKey.self, value: geo.size.height)
                        }
                    )
                    .onPreferenceChange(ViewportHeightKey.self) { viewportHeight = $0 }
                    .onPreferenceChange(BottomMarkerKey.self) { maxY in
                        let pinned = (maxY - viewportHeight) < 100
                        if pinned != pinnedToBottom { pinnedToBottom = pinned }
                    }
                    .safeAreaInset(edge: .top, spacing: 0) { topChrome }
                    .safeAreaInset(edge: .bottom, spacing: 0) { bottomChrome(proxy: proxy) }
                    .onChange(of: appState.messages.count) { _, _ in
                        pinnedToBottom = true
                        withAnimation(VMotion.spring) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: appState.messages.last?.text) { _, _ in
                        if pinnedToBottom && appState.isStreaming {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
            }
        }
        // Re-create the visual tree when an appearance setting changes so accent,
        // colors and text size apply immediately. State on ContentView itself is kept.
        .id(appState.themeVersion)
        .fontDesign(activeFontDesign)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .background(shortcutLayer)
        .background(PasteInterceptor { handlePaste() })
        .overlay {
            if showHistory {
                ZStack(alignment: isFullWindow ? .leading : .trailing) {
                    Color.black.opacity(0.45)
                        .contentShape(Rectangle())
                        .onTapGesture { showHistory = false }
                        .transition(.opacity)

                    HistoryDrawer(
                        threads: appState.threads,
                        currentID: appState.currentID,
                        isTemporary: appState.isTemporaryChat,
                        locked: !appState.canSwitchThreads,
                        streamingIDs: appState.streamingThreadIDs,
                        unreadIDs: appState.unreadThreadIDs,
                        onNew: {
                            appState.startNewThread()
                            showHistory = false
                            inputFocused = true
                        },
                        onOpen: { thread in
                            appState.openThread(thread)
                            showHistory = false
                            inputFocused = true
                        },
                        onPin: { thread in appState.togglePin(thread) },
                        onDelete: { thread in appState.deleteThread(thread) },
                        onRename: { thread, title in appState.renameThread(thread, to: title) },
                        onExport: {
                            copyToClipboard(appState.exportCurrentThreadMarkdown())
                        },
                        onClose: { showHistory = false })
                        .padding(.leading, isFullWindow ? 54 : 0)
                        .transition(.move(edge: isFullWindow ? .leading : .trailing).combined(with: .opacity))
                }
            }
        }
        .overlay {
            if showOnboarding {
                OnboardingView(isFullWindow: isFullWindow, activeProvider: $activeProvider) {
                    onboardingDone = true
                    refreshKeyState()
                    inputFocused = true
                }
                .transition(.opacity)
            }
        }
        .animation(VMotion.spring, value: showHistory)
        .animation(.easeOut(duration: 0.2), value: showOnboarding)
        .onExitCommand { showHistory = false }
        .frame(
            minWidth: isFullWindow ? 680 : 380,
            idealWidth: isFullWindow ? 940 : 380,
            maxWidth: isFullWindow ? .infinity : 380,
            minHeight: isFullWindow ? 500 : 500,
            idealHeight: isFullWindow ? 680 : 500,
            maxHeight: isFullWindow ? .infinity : 500
        )
        .preferredColorScheme(.dark)
        .onAppear {
            dictation.onText = { spoken in
                inputText = dictationBase.isEmpty ? spoken : dictationBase + " " + spoken
            }
            appState.initializeIfNeeded()
            catalog.refreshIfStale()
            refreshKeyState()
            adoptPendingSelection()
            inputFocused = true
        }
        .onChange(of: appState.pendingSelection) { _, _ in
            adoptPendingSelection()
        }
        .onChange(of: appState.popoverVisible) { _, visible in
            if visible {
                catalog.refreshIfStale()
                refreshKeyState()
                adoptPendingSelection()
                inputFocused = true
            }
        }
        .onChange(of: dictation.errorMessage) { _, message in
            if let message { showNotice(message) }
        }
    }

    // MARK: Left Rail (Full Window)

    private var leftNavRail: some View {
        VStack(spacing: 10) {
            HoverIconButton(
                systemName: "square.and.pencil",
                help: appState.canSwitchThreads ? "New Chat (⌘N)" : "Available when the reply finishes",
                isFullWindow: true,
                disabled: !appState.canSwitchThreads
            ) {
                appState.startNewThread()
                showHistory = false
                inputFocused = true
            }

            HoverIconButton(
                systemName: "clock.arrow.circlepath",
                help: "Chat History (⌘Y)",
                isFullWindow: true,
                isActive: showHistory
            ) {
                showHistory.toggle()
            }

            Spacer()

            HoverIconButton(
                systemName: "gearshape",
                help: "Settings",
                isFullWindow: true
            ) {
                WindowManager.shared.showSettings()
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 9)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.24))
    }

    // MARK: Chrome

    private var topChrome: some View {
        VStack(spacing: 8) {
            header

            if !appState.axTrusted {
                accessibilityNotice
                    .frame(maxWidth: columnMaxWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, isFullWindow ? 20 : 12)
            }
        }
        .padding(.bottom, 6)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(stops: [.init(color: .black, location: 0.0),
                                           .init(color: .black, location: 0.72),
                                           .init(color: .clear, location: 1.0)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .padding(.bottom, -14)
                .ignoresSafeArea(edges: .top)
        }
    }

    private func bottomChrome(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if let notice {
                noticeBanner(notice)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let undo = appState.editUndo, undo.threadID == appState.currentID {
                undoBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !matchingSlashCommands.isEmpty {
                SlashCommandPalette(commands: matchingSlashCommands) { cmd in
                    let parts = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                        .split(separator: " ", maxSplits: 1)
                    let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    inputText = rest.isEmpty ? "\(cmd.command) " : "\(cmd.prefix)\n\n\"\"\"\n\(rest)\n\"\"\""
                    inputFocused = true
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let file = attachedFile {
                attachmentChip(name: file.name) {
                    attachedFile = nil
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !attachedImages.isEmpty {
                PendingImageStrip(
                    images: attachedImages,
                    visionOK: LLMClient.supportsVision(provider: currentProvider, model: currentModel),
                    onRemove: { removePendingImage($0) }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let context = selectedContext {
                contextCard(context)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            GlassGroup(spacing: 16) {
                ZStack(alignment: .top) {
                    inputBar

                    if showJumpButton {
                        Button {
                            withAnimation(VMotion.spring) {
                                proxy.scrollTo("bottom", anchor: .bottom)
                            }
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: VType.caption, weight: .bold))
                                .foregroundColor(Gotham.text)
                                .frame(width: 30, height: 30)
                                .vigilGlass(cornerRadius: 15, interactive: true)
                        }
                        .buttonStyle(PressableStyle())
                        .help("Jump to latest")
                        .accessibilityLabel("Jump to latest message")
                        .offset(y: -42)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
        .frame(maxWidth: columnMaxWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, isFullWindow ? 20 : 12)
        .padding(.top, 8)
        .padding(.bottom, isFullWindow ? 16 : 12)
        .background {
            LinearGradient(colors: [Color.clear, Gotham.bottom.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -26)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
        .animation(VMotion.snappy, value: selectedContext)
        .animation(VMotion.snappy, value: attachedFile?.name)
        .animation(VMotion.snappy, value: attachedImages)
        .animation(VMotion.snappy, value: matchingSlashCommands)
        .animation(VMotion.snappy, value: showJumpButton)
        .animation(VMotion.snappy, value: notice)
        .animation(VMotion.snappy, value: appState.editUndo != nil)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: VType.small))
                .foregroundColor(Gotham.brass)
                .padding(.top, 2)
            Text(text)
                .font(.system(size: VType.small))
                .foregroundColor(Gotham.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HoverIconButton(systemName: "xmark", help: "Dismiss") {
                notice = nil
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .vigilSurface(radius: 14, fill: 0.08)
    }

    private var undoBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: VType.small))
                .foregroundColor(Gotham.brass)
            Text("Message edited. Later replies were replaced.")
                .font(.system(size: VType.small))
                .foregroundColor(Gotham.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                appState.undoEdit()
            } label: {
                Text("Undo")
                    .font(.system(size: VType.small, weight: .semibold))
                    .foregroundColor(Gotham.brass)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Gotham.brass.opacity(0.14)))
            }
            .buttonStyle(PressableStyle())
            HoverIconButton(systemName: "xmark", help: "Dismiss") {
                appState.dismissEditUndo()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .vigilSurface(radius: 14, fill: 0.08)
    }

    private func attachmentChip(name: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: VType.caption))
                .foregroundColor(Gotham.brass)
            Text(name)
                .font(.system(size: VType.small, weight: .medium))
                .foregroundColor(Gotham.text)
                .lineLimit(1)
            Spacer()
            HoverIconButton(systemName: "xmark", help: "Remove attachment", action: onRemove)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .vigilSurface(radius: 14, fill: 0.06)
    }

    private func contextCard(_ text: String) -> some View {
        let quickActions: [(label: String, prompt: String)] = [
            ("Explain", "Explain this clearly:"),
            ("Summarize", "Summarize this concisely:"),
            ("Rewrite", "Rewrite this more clearly:"),
            ("Translate", "Translate this to English:"),
            ("Fix grammar", "Fix grammar and spelling:")
        ]

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "text.quote")
                            .font(.system(size: VType.micro, weight: .semibold))
                        Text("Selected text")
                            .font(.system(size: VType.caption, weight: .medium))
                    }
                    .foregroundColor(Gotham.brass)

                    Text(text)
                        .font(.system(size: VType.small))
                        .foregroundColor(Gotham.text.opacity(0.78))
                        .lineLimit(isFullWindow ? 3 : 2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                HoverIconButton(systemName: "xmark", help: "Remove selected text") {
                    selectedContext = nil
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickActions, id: \.label) { item in
                        Button {
                            selectedContext = nil
                            appState.sendMessage(text: "\(item.prompt)\n\n\"\"\"\n\(text)\n\"\"\"",
                                                 provider: activeProvider)
                        } label: {
                            Text(item.label)
                                .font(.system(size: VType.caption, weight: .medium))
                                .foregroundColor(Gotham.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(appState.isStreaming)
                    }
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
        .vigilSurface(radius: 16, fill: 0.06)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(Gotham.brass)
                .frame(width: 2)
                .padding(.vertical, 10)
                .padding(.leading, 9)
        }
    }

    private var accessibilityNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: isFullWindow ? VType.small : VType.caption))
                .foregroundColor(Gotham.brass)
            Text("Enable Accessibility to read selected text.")
                .font(.system(size: isFullWindow ? VType.small : VType.caption))
                .foregroundColor(Gotham.muted)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Fix") { requestAccessibility() }
                .font(.system(size: isFullWindow ? VType.small : VType.caption, weight: .bold))
                .foregroundColor(Gotham.brass)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Gotham.brass.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Gotham.brass.opacity(0.22), lineWidth: 0.75)
        )
    }

    private var shortcutLayer: some View {
        Group {
            Button("") {
                if !appState.isStreaming {
                    appState.startNewThread()
                    inputFocused = true
                }
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("") {
                if !appState.isStreaming {
                    appState.toggleTemporaryChat()
                    inputFocused = true
                }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            Button("") { showHistory.toggle() }
                .keyboardShortcut("y", modifiers: .command)

            Button("") { inputFocused = true }
                .keyboardShortcut("l", modifiers: .command)

            Button("") {
                if let last = appState.visibleMessages.last(where: { !$0.isUser && !$0.text.isEmpty }) {
                    copyToClipboard(last.text)
                }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
    }

    // MARK: Header

    private var temporaryChatButton: some View {
        Button {
            appState.toggleTemporaryChat()
            inputFocused = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: appState.isTemporaryChat ? "bubble.left.and.exclamationmark.bubble.right.fill" : "bubble.left.and.exclamationmark.bubble.right")
                    .font(.system(size: VType.micro, weight: .semibold))
                if isFullWindow {
                    Text(appState.isTemporaryChat ? "Temporary On" : "Temporary")
                        .font(.system(size: VType.caption, weight: .medium))
                }
            }
            .foregroundColor(appState.isTemporaryChat ? Gotham.brass : Gotham.muted)
            .padding(.horizontal, isFullWindow ? 10 : 7)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(appState.isTemporaryChat ? Gotham.brass.opacity(0.14) : Color.white.opacity(0.06))
            )
            .overlay(
                Capsule()
                    .strokeBorder(appState.isTemporaryChat ? Gotham.brass.opacity(0.55) : Gotham.hairline,
                                  style: StrokeStyle(lineWidth: 1, dash: appState.isTemporaryChat ? [] : [3, 2]))
            )
        }
        .buttonStyle(PressableStyle())
        .disabled(!appState.canSwitchThreads)
        .help(appState.isTemporaryChat ? "Exit Temporary Chat (⌘⇧T)" : "Start Temporary Chat (⌘⇧T)")
        .accessibilityLabel(appState.isTemporaryChat ? "Exit temporary chat" : "Start temporary chat")
    }

    private var header: some View {
        HStack(spacing: 8) {
            SigilMark(color: accent,
                      active: appState.isStreaming,
                      size: isFullWindow ? 18 : 16)

            Text(isFullWindow ? "Vigil Studio" : "Vigil")
                .font(.system(size: isFullWindow ? VType.ui + 1 : VType.ui, weight: .semibold))
                .tracking(0.2)
                .foregroundColor(Gotham.text)

            Spacer()

            temporaryChatButton

            if !isFullWindow {
                HStack(spacing: 0) {
                    HoverIconButton(systemName: "clock.arrow.circlepath", help: "History (⌘Y)", isFullWindow: false) {
                        showHistory = true
                    }

                    HoverIconButton(systemName: "square.and.pencil",
                                    help: appState.canSwitchThreads ? "New thread (⌘N)" : "Available when the reply finishes",
                                    isFullWindow: false,
                                    disabled: !appState.canSwitchThreads) {
                        appState.startNewThread()
                        inputFocused = true
                    }

                    HoverIconButton(systemName: "arrow.up.left.and.arrow.down.right", help: "Open Full Window") {
                        WindowManager.shared.showFull()
                    }

                    HoverIconButton(systemName: "gearshape", help: "Settings", isFullWindow: false) {
                        WindowManager.shared.showSettings()
                    }
                }
            }
        }
        .padding(.horizontal, isFullWindow ? 20 : 10)
        .padding(.leading, isFullWindow ? 0 : 4)
        .padding(.top, 8)
    }

    // MARK: Composer

    private func shortModelName(_ model: String) -> String {
        model.split(separator: "/").last.map(String.init) ?? model
    }

    private func modelNames(for provider: Provider) -> [String] {
        var names = catalog.models(for: provider)
        if provider == currentProvider, !names.contains(currentModel) {
            names.append(currentModel)
        }
        return names
    }

    /// Pins this thread to the model, and makes it the default for new threads.
    private func selectModel(provider: Provider, model: String) {
        appState.setThreadModel(provider: provider, model: model)
        UserDefaults.standard.set(model, forKey: provider.modelKey)
        activeProvider = provider
    }

    private var hasThreadOverride: Bool {
        appState.threadPersonaOverride != nil || appState.threadTemperatureOverride != nil
    }

    private var threadOverrideMenu: some View {
        Menu {
            Section("Thread Persona") {
                Button {
                    appState.setThreadPersonaOverride(nil)
                } label: {
                    if appState.threadPersonaOverride == nil {
                        Label("Global default (\(Prefs.persona.rawValue))", systemImage: "checkmark")
                    } else {
                        Text("Global default (\(Prefs.persona.rawValue))")
                    }
                }
                ForEach(Persona.allCases) { p in
                    Button {
                        appState.setThreadPersonaOverride(p)
                    } label: {
                        if appState.threadPersonaOverride == p {
                            Label(p.rawValue, systemImage: "checkmark")
                        } else {
                            Text(p.rawValue)
                        }
                    }
                }
            }

            Divider()

            Section("Thread Creativity") {
                Button {
                    appState.setThreadTemperatureOverride(nil)
                } label: {
                    if appState.threadTemperatureOverride == nil {
                        Label("Global default", systemImage: "checkmark")
                    } else {
                        Text("Global default")
                    }
                }
                ForEach([(0.1, "Focused (0.1)"), (0.7, "Balanced (0.7)"), (1.1, "Creative (1.1)")], id: \.0) { value, label in
                    Button {
                        appState.setThreadTemperatureOverride(value)
                    } label: {
                        if let t = appState.threadTemperatureOverride, abs(t - value) < 0.05 {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: hasThreadOverride ? "slider.horizontal.3" : "face.smiling")
                .font(.system(size: isFullWindow ? 14 : 12, weight: hasThreadOverride ? .semibold : .regular))
                .foregroundColor(hasThreadOverride ? Gotham.brass : Gotham.muted)
                .frame(width: isFullWindow ? 34 : 28, height: isFullWindow ? 34 : 28)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(hasThreadOverride ? Gotham.brass.opacity(0.14) : Color.clear)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Thread persona & temperature override")
        .accessibilityLabel("Thread persona and temperature override")
    }

    private var providerMenu: some View {
        Menu {
            ForEach(Provider.allCases) { provider in
                Menu {
                    ForEach(modelNames(for: provider), id: \.self) { name in
                        Button {
                            selectModel(provider: provider, model: name)
                        } label: {
                            if provider == currentProvider && name == appState.effectiveModel(for: provider) {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                    Divider()
                    Button("Refresh model list") { catalog.refresh(provider) }
                } label: {
                    if provider == currentProvider {
                        Label(provider.rawValue, systemImage: "checkmark")
                    } else {
                        Text(provider.rawValue)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 5, height: 5)
                if isFullWindow {
                    Text(currentProvider.rawValue)
                        .font(.system(size: VType.caption, weight: .medium))
                        .foregroundColor(Gotham.text.opacity(0.88))
                    Text("· \(currentModel)")
                        .font(.system(size: VType.micro, design: .monospaced))
                        .foregroundColor(Gotham.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 240, alignment: .leading)
                } else {
                    Text(shortModelName(currentModel))
                        .font(.system(size: VType.caption, weight: .medium))
                        .foregroundColor(Gotham.text.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 120, alignment: .leading)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(Gotham.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.07)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(currentProvider.rawValue) · \(currentModel)")
        .accessibilityLabel("AI model: \(currentProvider.rawValue), \(currentModel)")
    }

    private var inputBar: some View {
        let fieldFontSize: CGFloat = isFullWindow ? max(Gotham.bodySize + 1, 14.5) : Gotham.bodySize
        let corner: CGFloat = 22
        let canSend = !inputText.isEmpty || selectedContext != nil || attachedFile != nil || !attachedImages.isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            TextField(selectedContext == nil ? (appState.isTemporaryChat ? "Ask anything (temporary)..." : "Ask anything...") : "Add an instruction, or just send...",
                      text: $inputText, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...(isFullWindow ? 10 : 6))
                .font(.system(size: fieldFontSize))
                .foregroundColor(Gotham.text)
                .focused($inputFocused)
                .onKeyPress(.upArrow) {
                    let prompts = appState.recentUserPrompts
                    guard !prompts.isEmpty, (inputText.isEmpty || historyCursor != nil) else { return .ignored }
                    let nextIndex = historyCursor.map { min($0 + 1, prompts.count - 1) } ?? 0
                    historyCursor = nextIndex
                    inputText = prompts[nextIndex]
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    guard let current = historyCursor else { return .ignored }
                    let prompts = appState.recentUserPrompts
                    if current > 0 && current - 1 < prompts.count {
                        historyCursor = current - 1
                        inputText = prompts[current - 1]
                    } else {
                        historyCursor = nil
                        inputText = ""
                    }
                    return .handled
                }
                .onSubmit {
                    if !appState.isStreaming && canSend { submitInput() }
                }

            HStack(spacing: 6) {
                providerMenu

                threadOverrideMenu

                HoverIconButton(systemName: "paperclip", help: "Attach file, PDF, or image") {
                    pickAttachmentFile()
                }

                HoverIconButton(
                    systemName: dictation.isListening ? "mic.fill" : "mic",
                    help: dictation.isListening ? "Stop dictation" : "Voice dictation",
                    tint: dictation.isListening ? Gotham.danger : nil
                ) {
                    if dictation.isListening {
                        dictation.stop()
                    } else {
                        // Keep whatever is already typed; dictation appends to it.
                        dictationBase = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                        dictation.start()
                    }
                }

                Spacer(minLength: 0)

                if isFullWindow {
                    Text("↩ send  ·  ⇧↩ newline")
                        .font(.system(size: VType.micro))
                        .foregroundColor(Gotham.muted.opacity(0.8))
                        .opacity(canSend && !appState.isStreaming ? 1 : 0)
                }

                Button {
                    if appState.isStreaming {
                        appState.stopStream()
                    } else {
                        submitInput()
                    }
                } label: {
                    Image(systemName: appState.isStreaming ? "stop.fill" : "arrow.up")
                        .font(.system(size: VType.small, weight: .bold))
                        .foregroundColor(appState.isStreaming ? .white : (canSend ? .black : Gotham.muted))
                        .frame(width: 28, height: 28)
                        .background {
                            if appState.isStreaming {
                                Circle().fill(Gotham.danger)
                            } else if canSend {
                                AccentBackground(shape: Circle(), color: Gotham.brass)
                            } else {
                                Circle().fill(Color.white.opacity(0.08))
                            }
                        }
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend && !appState.isStreaming)
                .animation(VMotion.snappy, value: canSend)
                .animation(VMotion.snappy, value: appState.isStreaming)
                .accessibilityLabel(appState.isStreaming ? "Stop generating" : "Send message")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 13)
        .padding(.bottom, 9)
        .vigilGlass(cornerRadius: corner)
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(inputFocused ? Gotham.brass.opacity(0.45) : Color.clear, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .animation(.easeOut(duration: 0.2), value: inputFocused)
    }

    // MARK: Actions

    private func showNotice(_ text: String) {
        let token = UUID()
        noticeToken = token
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            if noticeToken == token { notice = nil }
        }
    }

    private func refreshKeyState() {
        let any = Provider.allCases.contains {
            $0.needsKey && !(Keychain.get($0.keychainAccount) ?? "").isEmpty
        }
        hasAnyKey = any
        // Existing users who already have a key never see the welcome screen.
        if any && !onboardingDone { onboardingDone = true }
    }

    /// Text selected in another app, captured by the menu bar controller before Vigil took focus.
    /// Only the compact popover adopts it.
    private func adoptPendingSelection() {
        guard !isFullWindow, let selection = appState.consumePendingSelection() else { return }
        selectedContext = selection
        inputFocused = true
    }

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp"
    ]
    private static let maxImages = 4

    private func pickAttachmentFile() {
        // A transient popover closes when the file picker takes focus; keep it open meanwhile.
        AppDelegate.sharedMenuBar?.setPopoverPinned(true)
        defer { AppDelegate.sharedMenuBar?.setPopoverPinned(false) }

        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.text, .sourceCode, .pdf, .image, .json, .plainText]
        activateVigil()
        if panel.runModal() == .OK {
            for url in panel.urls { loadAttachment(url) }
        }
    }

    /// Images become real image attachments; everything else is read as text (PDF/OCR included).
    private func loadAttachment(_ url: URL) {
        if Self.imageExtensions.contains(url.pathExtension.lowercased()) {
            loadImage(from: url)
            return
        }
        // OCR and PDF parsing can be slow, so load off the main thread and report any failure.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AttachmentLoader.loadResult(url: url)
            DispatchQueue.main.async {
                switch result {
                case .success(let loaded):
                    self.attachedFile = loaded
                case .failure(let error):
                    self.showNotice(error.localizedDescription)
                }
            }
        }
    }

    private func loadImage(from url: URL) {
        guard attachedImages.count < Self.maxImages else {
            showNotice("You can attach up to \(Self.maxImages) images per message.")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let name = ImageStore.importImage(at: url) else {
                DispatchQueue.main.async { self.showNotice("Vigil couldn't read that image.") }
                return
            }
            let ocr = ImageStore.ocrText(for: name)
            DispatchQueue.main.async { self.addPendingImage(PendingImage(fileName: name, ocr: ocr)) }
        }
    }

    private func addPendingImage(_ image: PendingImage) {
        guard attachedImages.count < Self.maxImages else {
            ImageStore.delete([image.fileName])
            showNotice("You can attach up to \(Self.maxImages) images per message.")
            return
        }
        attachedImages.append(image)
        inputFocused = true
    }

    private func removePendingImage(_ image: PendingImage) {
        attachedImages.removeAll { $0.id == image.id }
        ImageStore.delete([image.fileName])
    }

    /// Runs on ⌘V. Returns true if the clipboard held files or an image (including screenshots
    /// that also expose a plain-text filename/metadata representation) that Vigil attached.
    private func handlePaste() -> Bool {
        let pasteboard = NSPasteboard.general

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            urls.forEach { loadAttachment($0) }
            return true
        }

        let imageData = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        let clipboardImage = imageData.flatMap { NSImage(data: $0) } ?? NSImage(pasteboard: pasteboard)
        guard let image = clipboardImage else { return false }

        guard attachedImages.count < Self.maxImages else {
            showNotice("You can attach up to \(Self.maxImages) images per message.")
            return true
        }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let name = ImageStore.importImage(image) else {
                DispatchQueue.main.async { self.showNotice("Vigil couldn't read the image on the clipboard.") }
                return
            }
            let ocr = ImageStore.ocrText(for: name)
            DispatchQueue.main.async { self.addPendingImage(PendingImage(fileName: name, ocr: ocr)) }
        }
        return true
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async { self.loadAttachment(url) }
            }
        }
        return true
    }

    private func submitInput() {
        if dictation.isListening { dictation.stop() }

        let expandedInput = SlashCommand.expandIfMatched(in: inputText)
        let outgoing: String
        if let context = selectedContext {
            outgoing = expandedInput.isEmpty
                ? context
                : "\(expandedInput)\n\n\"\"\"\n\(context)\n\"\"\""
        } else {
            outgoing = expandedInput
        }

        let file = attachedFile
        let images = attachedImages
        inputText = ""
        dictationBase = ""
        historyCursor = nil
        selectedContext = nil
        attachedFile = nil
        attachedImages = []

        appState.sendMessage(
            text: outgoing,
            provider: activeProvider,
            attachmentName: file?.name,
            attachmentText: file?.text,
            imageNames: images.map { $0.fileName },
            imageOCR: images.map { $0.ocr }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        )
    }
}

#Preview {
    ContentView()
}

