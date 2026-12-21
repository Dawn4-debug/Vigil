//
//  VigilPremium.swift
//  Vigil
//
//  Design-system layer for the "premium" pass:
//  type scale, motion, layered depth, film grain, living backdrop,
//  glass v2, accent fills, serif markdown theme, built-in syntax highlighting.
//
//  Depends only on your existing `Gotham` tokens (text, muted, brass, frost,
//  danger, hairline, top, bottom, bodySize) and MarkdownUI 2.x.
//
//  CHANGES IN THIS REVISION
//  - Theme.vigil is now computed, so text color, size and accent changes apply live
//    (it used to be a `static let` frozen at launch).
//  - Syntax highlighter: results are cached (streaming no longer re-runs every regex for
//    every finished code block on every update), and "//" or "#" inside a string
//    (URLs, hex colors) is no longer painted as a comment.
//  - AmbientBackdrop drifts at 4 fps instead of 12 (imperceptible difference, far less battery).
//  - Reduce Transparency is respected by the pre-macOS-26 glass fallback.
//

import SwiftUI
import AppKit
import CoreImage
import MarkdownUI

// MARK: - Type scale (replaces the 10.5 / 11 / 11.5 / 12 / 12.5 / 13 / 13.5 sprawl)

enum VType {
    static let micro: CGFloat   = 10.5
    static let caption: CGFloat = 11.5
    static let small: CGFloat   = 12.5
    static let ui: CGFloat      = 13
    static let title: CGFloat   = 15
}

// MARK: - Motion

enum VMotion {
    /// Panels, drawers, message arrival.
    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.86)
    /// Small controls, chips, the jump button.
    static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.9)
    /// Hover states stay linear-ish: springs on hover feel bouncy.
    static let hover  = Animation.easeOut(duration: 0.15)
}

// MARK: - Syntax palette (kept muted so accent stays the hero)

enum VTok {
    static var keyword: Color { Gotham.brass }
    static let string   = Color(red: 0.62, green: 0.81, blue: 0.64)
    static let number   = Color(red: 0.94, green: 0.66, blue: 0.46)
    static let type     = Color(red: 0.56, green: 0.78, blue: 0.91)
    static let function = Color(red: 0.86, green: 0.86, blue: 0.90)
    static let comment  = Color.white.opacity(0.38)
}

// MARK: - Depth

extension View {
    /// Two-layer shadow: a tight contact shadow plus a wide ambient one.
    func vigilShadow(_ on: Bool = true, lift: CGFloat = 1) -> some View {
        self
            .shadow(color: .black.opacity(on ? 0.32 : 0), radius: 1, x: 0, y: 1)
            .shadow(color: .black.opacity(on ? 0.22 * lift : 0), radius: 20 * lift, x: 0, y: 10 * lift)
    }

    /// Lit surface: faint fill, top-down sheen, top-lit hairline.
    func vigilSurface(radius: CGFloat = 16, fill: Double = 0.05, lift: Bool = false) -> some View {
        modifier(VigilSurface(radius: radius, fill: fill, lift: lift))
    }

    func vigilGlass(cornerRadius: CGFloat = 18,
                    tint: Color? = nil,
                    interactive: Bool = false,
                    shadow: Bool = true) -> some View {
        modifier(VigilGlass(cornerRadius: cornerRadius, tint: tint, interactive: interactive, shadow: shadow))
    }
}

struct VigilSurface: ViewModifier {
    var radius: CGFloat
    var fill: Double
    var lift: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(Color.white.opacity(fill))
                    shape.fill(
                        LinearGradient(colors: [Color.white.opacity(0.055), Color.white.opacity(0)],
                                       startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)))
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.17), Color.white.opacity(0.04)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
                .allowsHitTesting(false)
            )
            .vigilShadow(lift, lift: 0.6)
    }
}

/// Native Liquid Glass on macOS 26 (Xcode 26+), material fallback elsewhere.
/// On 26 the system supplies its own rim and lensing, so we no longer stack
/// a second hand-drawn rim on top; only the layered shadow is added.
struct VigilGlass: ViewModifier {
    var cornerRadius: CGFloat = 18
    var tint: Color? = nil
    var interactive: Bool = false
    var shadow: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(nativeGlass, in: shape)
                .vigilShadow(shadow)
        } else {
            legacy(content)
        }
        #else
        legacy(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var nativeGlass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
    #endif

    @ViewBuilder
    private func legacy(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    if reduceTransparency {
                        // System "Reduce transparency" is on: use a solid surface.
                        shape.fill(Gotham.bottom.opacity(0.97))
                        shape.fill(Color.white.opacity(0.06))
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Color.black.opacity(0.20))
                        if let tint { shape.fill(tint) }
                    }
                    shape.fill(
                        LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.0)],
                                       startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay(GlassRim(cornerRadius: cornerRadius).allowsHitTesting(false))
            .vigilShadow(shadow)
    }
}

/// Hairline specular edge for the pre-26 fallback only.
struct GlassRim: View {
    var cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.26), Color.white.opacity(0.05), Color.white.opacity(0.08)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75)
    }
}

/// Lets neighbouring glass shapes blend and morph on macOS 26; passthrough before that.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

// MARK: - Accent fill (gradient + inner highlight + soft coloured glow)

struct AccentBackground<S: InsettableShape>: View {
    var shape: S
    var color: Color = Gotham.brass

    var body: some View {
        shape
            .fill(LinearGradient(colors: [color, color.opacity(0.74)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.50), Color.white.opacity(0)],
                                   startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.6)),
                    lineWidth: 0.75)
            )
            .shadow(color: color.opacity(0.32), radius: 7, x: 0, y: 2)
    }
}

// MARK: - Film grain

/// 256pt tile of monochrome noise, generated once. Hides gradient banding
/// and gives the backdrop a physical texture.
enum NoiseTile {
    static let image: Image = {
        let rect = CGRect(x: 0, y: 0, width: 256, height: 256)
        guard let generator = CIFilter(name: "CIRandomGenerator")?.outputImage else {
            return Image(nsImage: NSImage(size: rect.size))
        }
        let mono = generator
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            .cropped(to: rect)
        let rep = NSCIImageRep(ciImage: mono)
        let ns = NSImage(size: rect.size)
        ns.addRepresentation(rep)
        return Image(nsImage: ns)
    }()
}

// MARK: - Backdrop v2

/// Vibrancy + depth gradient + one warm glow that drifts very slowly + grain.
struct AmbientBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        ZStack {
            VisualEffectBackground()

            LinearGradient(colors: [Gotham.top.opacity(0.78), Gotham.bottom.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)

            // The drift has a 50-70 second period, so 4 fps is visually identical to 12 fps
            // and keeps an always-running menu bar app cheap on battery.
            TimelineView(.animation(minimumInterval: 0.25,
                                    paused: reduceMotion || activeState == .inactive)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                let x = 0.5 + 0.20 * sin(t / 70 * 2 * .pi)
                let y = -0.04 + 0.06 * cos(t / 50 * 2 * .pi)
                RadialGradient(colors: [Gotham.brass.opacity(0.085), Color.clear],
                               center: UnitPoint(x: x, y: y),
                               startRadius: 0, endRadius: 360)
            }

            NoiseTile.image
                .resizable(resizingMode: .tile)
                .blendMode(.overlay)
                .opacity(0.07)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Markdown theme v2 (serif body, sans headings, styled tables/quotes/rules/markers)

extension Theme {
    /// Computed (not `static let`) so it re-reads Gotham.* each time the view re-renders.
    /// That is what makes text color, text size and accent changes apply immediately.
    static var vigil: Theme {
        Theme.gitHub
            .text {
                FontFamily(.system(.serif))
                ForegroundColor(Gotham.text.opacity(0.92))
                BackgroundColor(Color.clear)
                FontSize(Gotham.bodySize + 1)   // serif sets smaller optically
            }
            .strong {
                FontWeight(.semibold)
                ForegroundColor(Gotham.text)
            }
            .emphasis {
                FontStyle(.italic)
            }
            .code {
                FontFamily(.system(.monospaced))
                FontSize(.em(0.84))
                ForegroundColor(Gotham.brass)
                BackgroundColor(Color.white.opacity(0.08))
            }
            .link {
                ForegroundColor(Gotham.brass)
                UnderlineStyle(.single)
            }
            .paragraph { configuration in
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.34))
                    .markdownMargin(top: 0, bottom: 14)
            }
            .listItem { configuration in
                configuration.label.markdownMargin(top: .em(0.35))
            }
            .bulletedListMarker { _ in
                Circle()
                    .fill(Gotham.brass.opacity(0.8))
                    .frame(width: 4, height: 4)
                    .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
            }
            .numberedListMarker { configuration in
                Text("\(configuration.itemNumber).")
                    .monospacedDigit()
                    .foregroundColor(Gotham.muted)
                    .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
            }
            .heading1 { configuration in
                configuration.label
                    .markdownMargin(top: 22, bottom: 8)
                    .markdownTextStyle {
                        FontFamily(.system(.default))
                        FontWeight(.semibold)
                        FontSize(.em(1.40))
                        ForegroundColor(Gotham.text)
                    }
            }
            .heading2 { configuration in
                configuration.label
                    .markdownMargin(top: 20, bottom: 8)
                    .markdownTextStyle {
                        FontFamily(.system(.default))
                        FontWeight(.semibold)
                        FontSize(.em(1.2))
                        ForegroundColor(Gotham.text)
                    }
            }
            .heading3 { configuration in
                configuration.label
                    .markdownMargin(top: 16, bottom: 6)
                    .markdownTextStyle {
                        FontFamily(.system(.default))
                        FontWeight(.semibold)
                        FontSize(.em(1.05))
                        ForegroundColor(Gotham.text)
                    }
            }
            .blockquote { configuration in
                configuration.label
                    .padding(.leading, 14)
                    .markdownTextStyle {
                        ForegroundColor(Gotham.muted)
                        FontStyle(.italic)
                    }
                    .overlay(alignment: .leading) {
                        Capsule().fill(Gotham.brass.opacity(0.55)).frame(width: 2)
                    }
                    .markdownMargin(top: 4, bottom: 14)
            }
            .thematicBreak {
                Rectangle()
                    .fill(Gotham.hairline)
                    .frame(height: 1)
                    .markdownMargin(top: 18, bottom: 18)
            }
            .table { configuration in
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .markdownTableBorderStyle(.init(color: Gotham.hairline, strokeStyle: .init(lineWidth: 1)))
                    .markdownTableBackgroundStyle(.alternatingRows(Color.white.opacity(0.035), Color.clear))
                    .markdownMargin(top: 4, bottom: 16)
            }
            .tableCell { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontFamily(.system(.default))
                        FontSize(.em(0.92))
                        if configuration.row == 0 {
                            FontWeight(.semibold)
                        }
                        BackgroundColor(nil)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 12)
                    .relativeLineSpacing(.em(0.2))
            }
            .codeBlock { configuration in
                VigilCodeBlock(configuration: configuration)
            }
    }
}

// MARK: - Syntax highlighter (no dependencies)

/// Highlighted blocks are cached. While a reply streams, every finished code block above the
/// one being written is re-rendered on each update; the cache turns that into a dictionary hit.
private final class HighlightBox {
    let text: Text
    init(_ text: Text) { self.text = text }
}

private enum HighlightCache {
    static let storage: NSCache<NSString, HighlightBox> = {
        let cache = NSCache<NSString, HighlightBox>()
        cache.countLimit = 200
        return cache
    }()
}

struct VigilHighlighter: CodeSyntaxHighlighter {
    private static let keywordList = [
        "let","var","func","class","struct","enum","protocol","extension","import","return","if","else",
        "guard","switch","case","default","for","while","in","do","try","catch","throw","throws","async",
        "await","actor","init","self","Self","super","nil","null","undefined","true","false","static",
        "private","public","internal","fileprivate","protected","override","final","lazy","weak","where",
        "as","is","const","function","export","from","def","lambda","pass","with","yield","None","True",
        "False","elif","except","finally","raise","not","and","or","fn","mut","pub","impl","trait","use",
        "mod","match","loop","type","interface","namespace","new","void","package","go","chan","select",
        "defer","range","map","break","continue","this","extends","implements","typeof","instanceof",
        "SELECT","FROM","WHERE","JOIN","INSERT","UPDATE","DELETE","CREATE","TABLE"
    ]

    private static let hashLanguages: Set<String> = [
        "python","py","bash","sh","shell","zsh","yaml","yml","ruby","rb","toml","r","perl","dockerfile","makefile"
    ]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are static and known-valid.
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [])
    }

    private static let typeRx     = regex(#"\b[A-Z][A-Za-z0-9_]*\b"#)
    private static let functionRx = regex(#"\b[a-z_][A-Za-z0-9_]*(?=\()"#)
    private static let keywordRx  = regex(#"\b(?:"# + keywordList.joined(separator: "|") + #")\b"#)
    private static let numberRx   = regex(#"\b(?:0x[0-9A-Fa-f_]+|\d[\d_]*(?:\.\d+)?)\b"#)
    private static let stringRx   = regex(#""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`"#)
    private static let slashRx    = regex(#"//[^\n]*"#)
    private static let blockRx    = regex(#"/\*[\s\S]*?\*/"#)
    private static let hashRx     = regex(#"#[^\n]*"#)

    func highlightCode(_ code: String, language: String?) -> Text {
        // Keep very large blocks cheap while streaming.
        guard code.utf16.count < 20_000 else { return Text(code) }

        let lang = (language ?? "").lowercased()
        let cacheKey = "\(AccentChoice.current.rawValue)\u{1}\(lang)\u{1}\(code)" as NSString
        if let hit = HighlightCache.storage.object(forKey: cacheKey) { return hit.text }

        var out = AttributedString(code)
        let full = NSRange(code.startIndex..., in: code)

        func matches(_ rx: NSRegularExpression) -> [NSRange] {
            rx.matches(in: code, options: [], range: full).map { $0.range }
        }

        func paint(_ ranges: [NSRange], _ color: Color) {
            for nsRange in ranges {
                guard let r = Range(nsRange, in: code),
                      let ar = Range<AttributedString.Index>(r, in: out) else { continue }
                out[ar].foregroundColor = color
            }
        }

        let stringRanges = matches(Self.stringRx)

        // A "//" or "#" that begins inside a string (URLs, #fff colors) is not a comment.
        func notInsideString(_ range: NSRange) -> Bool {
            !stringRanges.contains { NSLocationInRange(range.location, $0) && range.location != $0.location }
        }

        // Later passes override earlier ones.
        paint(matches(Self.typeRx), VTok.type)
        paint(matches(Self.functionRx), VTok.function)
        paint(matches(Self.keywordRx), VTok.keyword)
        paint(matches(Self.numberRx), VTok.number)
        paint(stringRanges, VTok.string)
        paint(matches(Self.slashRx).filter(notInsideString), VTok.comment)
        paint(matches(Self.blockRx).filter(notInsideString), VTok.comment)
        if Self.hashLanguages.contains(lang) {
            paint(matches(Self.hashRx).filter(notInsideString), VTok.comment)
        }

        let result = Text(out)
        HighlightCache.storage.setObject(HighlightBox(result), forKey: cacheKey)
        return result
    }
}

extension CodeSyntaxHighlighter where Self == VigilHighlighter {
    static var vigil: VigilHighlighter { VigilHighlighter() }
}

