// themecore.swift — the Theme Studio engine: colour maths, palettes, themes.
//
//   omacosy-themecore color convert <hex> [--to rgb|hsl|oklab|oklch] [--json]
//   omacosy-themecore color contrast <colour-a> <colour-b> [--json]
//   omacosy-themecore color adjust <hex> [12 flags] [--json]
//   omacosy-themecore color darken <hex> <percent> [--json]
//   omacosy-themecore color lighten <hex> <percent> [--json]
//   omacosy-themecore color gradient <start> <end> [--steps N] [--json]
//   omacosy-themecore color from-color <hex> [--json]
//   omacosy-themecore color roundtrip <hex> [--json]     (test support)
//   omacosy-themecore curve lut --points "x,y;x,y" [--json]
//   omacosy-themecore presets [--json]
//   omacosy-themecore modes [--json]
//   omacosy-themecore template apps [--json]
//   omacosy-themecore template vars --colors CSV [extended flags] [--light]
//                                        [--overrides JSON] [--recompute] [--syntax]
//                                        [--syntax-variety ID] [--json]
//   omacosy-themecore template render --colors CSV (--file PATH|--text STRING)
//                                        [--out FILE] [extended flags] [--light]
//                                        [--overrides JSON] [--recompute]
//                                        [--syntax-variety ID] [--json]
//   omacosy-themecore theme list [--json]
//   omacosy-themecore theme show <id>
//   omacosy-themecore theme save [<file>|-] [--id ID] [--name NAME] [--replace]
//                                [--media-from FILE] [--edited]
//   omacosy-themecore theme delete <id>
//   omacosy-themecore theme rename <id> <new name>
//   omacosy-themecore theme duplicate <id> [--id ID] [--name NAME]
//   omacosy-themecore theme import <file> [--id ID] [--name NAME] [--format json|colors-toml|base16]
//                                        [--replace|--rename]
//   omacosy-themecore theme export <id> [--out PATH | --bundle DIR] [--templates DIR]
//   omacosy-themecore theme materialize <id|theme file> [--wallpaper IMAGE] [--json]
//   omacosy-themecore theme wallpaper <id|theme file> [--source] [--json]
//   omacosy-themecore wallpaper list [--dir DIR] [--json]
//   omacosy-themecore wallpaper info <path> [--json]
//   omacosy-themecore wallpaper rename <old> <new> [--json]
//   omacosy-themecore wallpaper trash <path> [--json]
//   omacosy-themecore palette extract <image> [--mode ID] [--light] [--no-cache] [--json]
//   omacosy-themecore palette generate --colors CSV [--counts CSV|--weights CSV]
//                                           [--mode ID] [--light] [--normalize] [--json]
//   omacosy-themecore palette magic <image> [--roles] [--no-cache] [--json]
//   omacosy-themecore palette roles --colors CSV [--accent HEX] [--json]
//   omacosy-themecore palette roles --image PATH [--mode ID] [--light] [--json]
//   omacosy-themecore palette operator --colors CSV [--json]
//   omacosy-themecore palette syntax --colors CSV [--variety ID] [--operator HEX] [--syntax-json JSON] [--json]
//   omacosy-themecore palette render --colors CSV [--accent HEX] [--cursor HEX]
//                                           [--selection-foreground HEX] [--selection-background HEX]
//                                           [12 adjustment flags] [--curve "x,y;x,y"] [--json]
//   omacosy-themecore palette suggest-mode <image> [--json]
//   omacosy-themecore palette quantize --pixels-file PATH [--count N] [--json]   (test support)
//   omacosy-themecore palette analyze <op> ...                                   (test support)
//   omacosy-themecore wallpaper scan [--dir DIR] [--json]                        (test support)
//   omacosy-themecore image info <path> [--json]
//   omacosy-themecore image histogram <path> [--json]
//   omacosy-themecore image render <path> [--filters JSON|@FILE] [--preset NAME]
//                                           [--out FILE] [--max N] [--quality Q] [--json]
//   omacosy-themecore image downscale <path> --out FILE [--max N] [--quality Q] [--json]
//   omacosy-themecore image auto levels|contrast|white-balance <path> [--json]
//   omacosy-themecore image presets [--json]
//   omacosy-themecore version [--json]
//
// Every verb takes --json and then prints one JSON value on stdout.
//
// A PURE CLI: no AppKit, no UI, no permissions. Everything the Theme Studio
// editors need that is not drawing lives here, so the dashboard only calls a
// process and reads its answer. Phases 1-3: colour maths, adjustments,
// presets, modes, theme records, the library, extraction and materialising.
//
// The library lives in ~/.config/omacosy/themes/<id>.toml (schema 1 wrote
// <id>.json; both are read and a save migrates); the test harness
// redirects it and the Omacosy state files with OMACOSY_CONFIG_DIR,
// OMACOSY_STATE_DIR, OMACOSY_DATA_DIR and OMACOSY_THEMES_DIR.
//
// Ported from Aether (https://github.com/omacom/aether)
// Copyright (c) Bjarne Overli — MIT License
import AppKit
import CoreImage
import CryptoKit
import Foundation
import ImageIO

struct RGB { var r, g, b: Double }
struct HSL { var h, s, l: Double }
struct OKLab { var l, a, b: Double }
struct OKLCH { var l, c, h: Double }

enum ColorMath {
    // MARK: sRGB transfer

    static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func linearToSrgb(_ c: Double) -> Double {
        c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1.0 / 2.4) - 0.055
    }

    // MARK: OKLab / OKLCH

    // Aether's own M1 matrix third row differs from the canonical Oklab
    // constants (and from term-palette.swift's); fixtures are recorded from
    // Aether, so the port keeps its numbers verbatim.
    static func oklab(fromSRGB rgb: RGB) -> OKLab {
        let r = srgbToLinear(rgb.r / 255.0)
        let g = srgbToLinear(rgb.g / 255.0)
        let b = srgbToLinear(rgb.b / 255.0)

        let l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let s = 0.0883024619 * r + 0.2164557844 * g + 0.6952417517 * b

        let l_ = cbrt(l), m_ = cbrt(m), s_ = cbrt(s)

        return OKLab(
            l: 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            a: 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            b: 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)
    }

    static func srgb(fromOKLab lab: OKLab) -> RGB {
        let l_ = lab.l + 0.3963377774 * lab.a + 0.2158037573 * lab.b
        let m_ = lab.l - 0.1055613458 * lab.a - 0.0638541728 * lab.b
        let s_ = lab.l - 0.0894841775 * lab.a - 1.2914855480 * lab.b

        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_

        let r = min(1, max(0, 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s))
        let g = min(1, max(0, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s))
        let b = min(1, max(0, -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))

        return RGB(r: (linearToSrgb(r) * 255).rounded(),
                   g: (linearToSrgb(g) * 255).rounded(),
                   b: (linearToSrgb(b) * 255).rounded())
    }

    static func oklch(fromOKLab lab: OKLab) -> OKLCH {
        let c = (lab.a * lab.a + lab.b * lab.b).squareRoot()
        var h = atan2(lab.b, lab.a) * 180.0 / .pi
        if h < 0 { h += 360 }
        return OKLCH(l: lab.l, c: c, h: h)
    }

    static func oklab(fromOKLCH lch: OKLCH) -> OKLab {
        let rad = lch.h * .pi / 180.0
        return OKLab(l: lch.l, a: lch.c * cos(rad), b: lch.c * sin(rad))
    }

    static func oklab(fromHex hex: String) -> OKLab { oklab(fromSRGB: rgb(fromHex: hex)) }
    static func oklch(fromHex hex: String) -> OKLCH { oklch(fromOKLab: oklab(fromHex: hex)) }
    static func hex(fromOKLab lab: OKLab) -> String { hex(fromRGB: srgb(fromOKLab: lab)) }
    static func hex(fromOKLCH lch: OKLCH) -> String { hex(fromOKLab: oklab(fromOKLCH: lch)) }

    static func oklabDistance(_ a: OKLab, _ b: OKLab) -> Double {
        let dl = a.l - b.l, da = a.a - b.a, db = a.b - b.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    // The operator colour: a syntax role that has to read as its own mark
    // beside the variable and number colours. Start from the palette's
    // bright-blue slot (what the exported themes used to hard-wire), keep it
    // when it is already clear of the variable foreground and the number
    // colour, and otherwise pick the hue that sits furthest from every syntax
    // role in OKLab while staying legible on the background. Omacosy's own
    // extension: Aether has no operator role, so this stays outside
    // BuildVariables/RecomputeDerived's byte-for-byte contract.
    static func syntaxOperator(colors: [String]) -> String {
        guard colors.count == 16 else { return "#000000" }
        let bg = colors[0]
        let seed = colors[12]
        let fg = colors[7]
        // `lightened(colors[1], 15)`, written out so this stays byte-identical
        // to term-palette.swift's version of the same rule.
        let red = rgb(fromHex: colors[1])
        func lift(_ v: Double) -> Double { (v + (255 - v) * 0.15).rounded() }
        let number = hex(fromRGB: RGB(r: lift(red.r), g: lift(red.g), b: lift(red.b)))
        func minDistance(_ hex: String, _ anchors: [String]) -> Double {
            anchors.map { operatorDistance(hex, $0) }.min() ?? 0
        }
        // The two roles operators sit between. Most themes should not move.
        if minDistance(seed, [fg, number]) >= 0.12 && contrastRatio(seed, bg) >= 4.5 {
            return seed
        }
        // It does not. Search the hue wheel at the seed's own chroma and a few
        // lightness steps, and choose the hue furthest from the whole syntax
        // set. Ties prefer the hue nearest the seed.
        let anchors = [fg, number, colors[2], colors[3], colors[4], colors[5], colors[6]]
        let o = operatorOKLCH(seed)
        var best = seed
        var bestScore = -1.0
        var bestGap = Double.greatestFiniteMagnitude
        let lightnesses = [o.L, o.L + 0.05, o.L - 0.05, o.L + 0.10, o.L - 0.10,
                           o.L + 0.15, o.L - 0.15]
        for lightness in lightnesses where lightness >= 0.25 && lightness <= 0.92 {
            for step in stride(from: 0.0, to: 360.0, by: 5.0) {
                let hue = (o.h + step).truncatingRemainder(dividingBy: 360)
                guard let hex = operatorFit(lightness, o.C, hue) else { continue }
                guard contrastRatio(hex, bg) >= 4.5 else { continue }
                let score = minDistance(hex, anchors)
                let gap = min(step, 360 - step)
                if score > bestScore + 0.0001
                    || (abs(score - bestScore) <= 0.0001 && gap < bestGap) {
                    best = hex
                    bestScore = score
                    bestGap = gap
                }
            }
        }
        return best
    }

    // The operator role uses the canonical OKLab constants, the same ones as
    // term-palette.swift, so the terminal and the editor exports agree. The
    // rest of ColorMath stays on Aether's M1 matrix for fixture parity.
    private static func operatorOKLCH(_ hex: String) -> (L: Double, C: Double, h: Double) {
        let c = rgb(fromHex: hex)
        let r = srgbToLinear(c.r / 255), g = srgbToLinear(c.g / 255), b = srgbToLinear(c.b / 255)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var h = atan2(B, A) * 180 / .pi
        if h < 0 { h += 360 }
        return (L, (A * A + B * B).squareRoot(), h)
    }

    private static func operatorDistance(_ a: String, _ b: String) -> Double {
        let x = operatorOKLCH(a), y = operatorOKLCH(b)
        let xa = x.C * cos(x.h * .pi / 180), xb = x.C * sin(x.h * .pi / 180)
        let ya = y.C * cos(y.h * .pi / 180), yb = y.C * sin(y.h * .pi / 180)
        let dl = x.L - y.L, da = xa - ya, db = xb - yb
        return (dl * dl + da * da + db * db).squareRoot()
    }

    private static func operatorHex(_ L: Double, _ C: Double, _ h: Double) -> String? {
        let A = C * cos(h * .pi / 180), B = C * sin(h * .pi / 180)
        let l_ = L + 0.3963377774 * A + 0.2158037573 * B
        let m_ = L - 0.1055613458 * A - 0.0638541728 * B
        let s_ = L - 0.0894841775 * A - 1.2914855480 * B
        let l = pow(l_, 3), m = pow(m_, 3), s = pow(s_, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        let e = 0.001
        guard r >= -e, r <= 1 + e, g >= -e, g <= 1 + e, b >= -e, b <= 1 + e else { return nil }
        func gam(_ v: Double) -> Double {
            v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        let R = clampByte(gam(min(1, max(0, r))) * 255)
        let G = clampByte(gam(min(1, max(0, g))) * 255)
        let Bb = clampByte(gam(min(1, max(0, b))) * 255)
        return String(format: "#%02x%02x%02x", R, G, Bb)
    }

    private static func operatorFit(_ L: Double, _ C: Double, _ h: Double) -> String? {
        var c = C
        while c > 0 {
            if let hex = operatorHex(L, c, h) { return hex }
            c -= 0.005
        }
        return operatorHex(L, 0, h)
    }

    // A syntax variant: a bounded hue/lightness/chroma shift from its family's
    // base colour, kept legible on the terminal background.
    static func variant(_ hex: String, hue: Double, light: Double,
                        chroma: Double, on bg: String, ratio: Double = 4.5) -> String {
        let o = operatorOKLCH(hex)
        let L = min(0.95, max(0.10, o.L + light))
        let C = max(0, o.C * chroma)
        var h = (o.h + hue).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        let shifted = operatorFit(L, C, h) ?? hex
        return ensureContrast(shifted, on: bg, ratio: ratio)
    }

    // Push a colour toward white or black until it reads on the background.
    static func ensureContrast(_ hex: String, on bg: String, ratio: Double) -> String {
        if contrastRatio(hex, bg) >= ratio { return hex }
        let o = operatorOKLCH(hex)
        let up = relativeLuminance(bg) < 0.45
        var L = o.L
        for _ in 0..<100 {
            L += up ? 0.01 : -0.01
            if L <= 0.02 || L >= 0.98 { break }
            if let c = operatorFit(L, o.C, o.h), contrastRatio(c, bg) >= ratio { return c }
        }
        return up ? "#ffffff" : "#000000"
    }

    // MARK: RGB / hex

    private static func isHexDigit(_ c: Character) -> Bool {
        guard let a = c.asciiValue else { return false }
        return (a >= 48 && a <= 57) || (a >= 97 && a <= 102) || (a >= 65 && a <= 70)
    }

    // Six hex digits with an optional "#" — what HexToRGB's pattern accepts.
    static func hexUInt32(_ value: String) -> UInt32? {
        var s = value.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 else { return nil }
        for c in s where !isHexDigit(c) { return nil }
        return UInt32(s, radix: 16)
    }

    // The full Aether predicate: "#abc" and "#aabbcc", nothing else.
    static func isHexColor(_ value: String) -> Bool {
        let chars = Array(value)
        guard chars.count == 4 || chars.count == 7, chars.first == "#" else { return false }
        return chars.dropFirst().allSatisfy(isHexDigit)
    }

    static func rgb(fromHex hex: String) -> RGB {
        guard let v = hexUInt32(hex) else { return RGB(r: 0, g: 0, b: 0) }
        return RGB(r: Double((v >> 16) & 0xff), g: Double((v >> 8) & 0xff), b: Double(v & 0xff))
    }

    static func clampByte(_ v: Double) -> Int {
        if v <= 0 { return 0 }
        if v >= 255 { return 255 }
        return Int(v.rounded())
    }

    static func hex(fromRGB rgb: RGB) -> String {
        String(format: "#%02x%02x%02x", clampByte(rgb.r), clampByte(rgb.g), clampByte(rgb.b))
    }

    // MARK: HSL

    static func hsl(fromRGB rgb: RGB) -> HSL {
        let r = rgb.r / 255, g = rgb.g / 255, b = rgb.b / 255
        let maxV = max(r, max(g, b)), minV = min(r, min(g, b))
        var h = 0.0, s = 0.0
        let l = (maxV + minV) / 2

        if maxV == minV {
            h = 0; s = 0
        } else {
            let d = maxV - minV
            s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
            if maxV == r {
                h = (g - b) / d
                if g < b { h += 6 }
                h /= 6
            } else if maxV == g {
                h = ((b - r) / d + 2) / 6
            } else {
                h = ((r - g) / d + 4) / 6
            }
        }
        return HSL(h: h * 360, s: s * 100, l: l * 100)
    }

    // `fma` in both slope branches because Go's compiler contracts the final
    // multiply-add on arm64; double-rounding here lands on the other side of
    // byte ties (found by the adjust fixtures).
    private static func hue2rgb(_ p: Double, _ q: Double, _ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6.0 { return fma((q - p) * 6, t, p) }
        if t < 1.0 / 2.0 { return q }
        if t < 2.0 / 3.0 { return fma((q - p) * (2.0 / 3.0 - t), 6, p) }
        return p
    }

    static func rgb(fromHSL hsl: HSL) -> RGB {
        var h = hsl.h / 360, s = hsl.s / 100
        let l = hsl.l / 100
        if h < 0 { h += 1 }
        if h > 1 { h -= 1 }

        var r = l, g = l, b = l
        if s != 0 {
            // Go's compiler contracts `l + s - l*s` into one fused
            // multiply-add on arm64; rounding it twice here lands a byte off
            // on ties (found by the adjust fixtures).
            let q = l < 0.5 ? l * (1 + s) : fma(-l, s, l + s)
            let p = 2 * l - q
            r = hue2rgb(p, q, h + 1.0 / 3.0)
            g = hue2rgb(p, q, h)
            b = hue2rgb(p, q, h - 1.0 / 3.0)
        }
        return RGB(r: r * 255, g: g * 255, b: b * 255)
    }

    static func hsl(fromHex hex: String) -> HSL { hsl(fromRGB: rgb(fromHex: hex)) }
    static func hex(fromHSL hsl: HSL) -> String { hex(fromRGB: rgb(fromHSL: hsl)) }

    // MARK: WCAG contrast

    static func relativeLuminance(_ hex: String) -> Double {
        let c = rgb(fromHex: hex)
        return 0.2126 * srgbToLinear(c.r / 255)
            + 0.7152 * srgbToLinear(c.g / 255)
            + 0.0722 * srgbToLinear(c.b / 255)
    }

    static func contrastRatio(_ a: String, _ b: String) -> Double {
        let l1 = relativeLuminance(a), l2 = relativeLuminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    // MARK: Darken / lighten

    static func darkened(_ hex: String, _ percent: Double) -> String {
        let c = rgb(fromHex: hex)
        return self.hex(fromRGB: RGB(r: (c.r * percent / 100).rounded(),
                                     g: (c.g * percent / 100).rounded(),
                                     b: (c.b * percent / 100).rounded()))
    }

    static func lightened(_ hex: String, _ percent: Double) -> String {
        let c = rgb(fromHex: hex)
        return self.hex(fromRGB: RGB(r: (c.r + (255 - c.r) * percent / 100).rounded(),
                                     g: (c.g + (255 - c.g) * percent / 100).rounded(),
                                     b: (c.b + (255 - c.b) * percent / 100).rounded()))
    }

    // MARK: Gradient / palette from one colour

    static func gradient(from start: String, to end: String, steps: Int = 16) -> [String] {
        let s = rgb(fromHex: start), e = rgb(fromHex: end)
        let n = max(2, steps)
        return (0..<n).map { i in
            let t = Double(i) / Double(n - 1)
            return hex(fromRGB: RGB(r: (s.r + (e.r - s.r) * t).rounded(),
                                    g: (s.g + (e.g - s.g) * t).rounded(),
                                    b: (s.b + (e.b - s.b) * t).rounded()))
        }
    }

    static func paletteFromColor(_ baseColor: String) -> [String] {
        let base = hsl(fromHex: baseColor)
        let hueRanges: [(min: Double, max: Double, slot: Int)] = [
            (345, 360, 1), (0, 45, 1), (45, 75, 3), (75, 165, 2),
            (165, 195, 6), (195, 285, 4), (285, 345, 5),
        ]
        var baseSlot = 1
        for r in hueRanges where base.h >= r.min && base.h < r.max {
            baseSlot = r.slot
            break
        }

        let ansiHues: [Double] = [0, 120, 60, 240, 300, 180]
        var colors1to6: [String] = []
        for (i, hue) in ansiHues.enumerated() {
            colors1to6.append(i + 1 == baseSlot ? baseColor : hex(fromHSL: HSL(h: hue, s: base.s, l: base.l)))
        }

        let brightLight = min(100, base.l + 10)
        let brightSat = min(100, base.s * 1.1)
        var colors9to14: [String] = []
        for (i, hue) in ansiHues.enumerated() {
            if i + 1 == baseSlot {
                colors9to14.append(hex(fromHSL: HSL(h: base.h, s: brightSat, l: brightLight)))
            } else {
                colors9to14.append(hex(fromHSL: HSL(h: hue, s: brightSat, l: brightLight)))
            }
        }

        var palette = Array(repeating: "", count: 16)
        palette[0] = hex(fromHSL: HSL(h: base.h, s: base.s * 0.4, l: max(3, base.l * 0.15)))
        for i in 0..<6 { palette[i + 1] = colors1to6[i] }
        palette[7] = hex(fromHSL: HSL(h: base.h, s: base.s * 0.15, l: 92))
        palette[8] = hex(fromHSL: HSL(h: base.h, s: base.s * 0.35, l: min(40, base.l)))
        for i in 0..<6 { palette[i + 9] = colors9to14[i] }
        palette[15] = hex(fromHSL: HSL(h: base.h, s: base.s * 0.1, l: 98))
        return palette
    }
}

// MARK: - Adjustments

struct Adjustments {
    var vibrance = 0.0
    var saturation = 0.0
    var contrast = 0.0
    var brightness = 0.0
    var shadows = 0.0
    var highlights = 0.0
    var hueShift = 0.0
    var temperature = 0.0
    var tint = 0.0
    var gamma = 1.0
    var blackPoint = 0.0
    var whitePoint = 0.0

    var isDefault: Bool {
        vibrance == 0 && saturation == 0 && contrast == 0 && brightness == 0 &&
        shadows == 0 && highlights == 0 && hueShift == 0 && temperature == 0 &&
        tint == 0 && gamma == 1 && blackPoint == 0 && whitePoint == 0
    }

    struct Limit { let min, max, step, def: Double }

    // UI ranges, from Aether's ADJUSTMENT_LIMITS. The pipeline itself never
    // clamps to them; the editors do.
    static let limits: [String: Limit] = [
        "vibrance":    Limit(min: -50, max: 50, step: 5, def: 0),
        "saturation":  Limit(min: -100, max: 100, step: 5, def: 0),
        "contrast":    Limit(min: -30, max: 30, step: 5, def: 0),
        "brightness":  Limit(min: -30, max: 30, step: 5, def: 0),
        "shadows":     Limit(min: -50, max: 50, step: 5, def: 0),
        "highlights":  Limit(min: -50, max: 50, step: 5, def: 0),
        "hueShift":    Limit(min: -180, max: 180, step: 10, def: 0),
        "temperature": Limit(min: -50, max: 50, step: 5, def: 0),
        "tint":        Limit(min: -50, max: 50, step: 5, def: 0),
        "blackPoint":  Limit(min: -30, max: 30, step: 5, def: 0),
        "whitePoint":  Limit(min: -30, max: 30, step: 5, def: 0),
        "gamma":       Limit(min: 0.5, max: 2.0, step: 0.1, def: 1.0),
    ]
}

// The 12-step order is a contract — Aether's own comment says it must match
// the JavaScript implementation exactly, so the steps below run in this order
// and nowhere else. Fixtures in notes/theme-studio-tests/ pin every one.
func adjustColor(_ hex: String, _ a: Adjustments) -> String {
    var hsl = ColorMath.hsl(fromHex: hex)
    hsl = hueShift(hsl, a.hueShift);      hsl = temperature(hsl, a.temperature)
    hsl = tint(hsl, a.tint);              hsl = vibrance(hsl, a.vibrance)
    hsl = saturation(hsl, a.saturation);  hsl = brightness(hsl, a.brightness)
    hsl = shadows(hsl, a.shadows);        hsl = highlights(hsl, a.highlights)
    hsl = blackPoint(hsl, a.blackPoint);  hsl = whitePoint(hsl, a.whitePoint)
    hsl = contrast(hsl, a.contrast)
    return a.gamma == 1.0 ? ColorMath.hex(fromHSL: hsl) : gammaApply(hsl, a.gamma)
}

private func clamp100(_ v: Double) -> Double { min(100, max(0, v)) }

private func hueShift(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    out.h = (hsl.h + amount + 360).truncatingRemainder(dividingBy: 360)
    return out
}

private func hueTarget(_ hsl: HSL, _ target: Double, _ amount: Double) -> HSL {
    let t = abs(amount) / 100
    let diff = ((target - hsl.h + 540).truncatingRemainder(dividingBy: 360)) - 180
    var out = hsl
    out.h = (hsl.h + diff * t * 0.3 + 360).truncatingRemainder(dividingBy: 360)
    return out
}

private func temperature(_ hsl: HSL, _ temp: Double) -> HSL {
    if temp == 0 { return hsl }
    return hueTarget(hsl, temp > 0 ? 30.0 : 210.0, temp)
}

private func tint(_ hsl: HSL, _ amount: Double) -> HSL {
    if amount == 0 { return hsl }
    return hueTarget(hsl, amount > 0 ? 300.0 : 120.0, amount)
}

private func vibrance(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    out.s = clamp100(hsl.s + amount)
    return out
}

private func saturation(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    if amount != 0 { out.s = clamp100(hsl.s * (100 + amount) / 100) }
    return out
}

private func brightness(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    out.l = clamp100(hsl.l + amount)
    return out
}

private func shadows(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    if amount != 0 && hsl.l < 30 {
        let strength = 1 - hsl.l / 30
        out.l = clamp100(hsl.l + amount * strength)
    }
    return out
}

private func highlights(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    if amount != 0 && hsl.l > 70 {
        let strength = (hsl.l - 70) / 30
        out.l = clamp100(hsl.l + amount * strength)
    }
    return out
}

private func blackPoint(_ hsl: HSL, _ bp: Double) -> HSL {
    if bp == 0 { return hsl }
    var out = hsl
    let minL = max(0, bp)
    let adjustedMinL = max(0, -bp)
    out.l = adjustedMinL + (hsl.l * (100 - adjustedMinL - minL)) / 100 + minL
    out.l = clamp100(out.l)
    return out
}

private func whitePoint(_ hsl: HSL, _ wp: Double) -> HSL {
    if wp == 0 { return hsl }
    var out = hsl
    if wp > 0 {
        out.l = min(100 - wp, hsl.l)
    } else {
        out.l = clamp100(hsl.l - wp * (1 - hsl.l / 100))
    }
    out.l = clamp100(out.l)
    return out
}

private func contrast(_ hsl: HSL, _ amount: Double) -> HSL {
    var out = hsl
    let factor = amount / 100
    let deviation = hsl.l - 50
    out.l = clamp100(50 + deviation * (1 + factor))
    return out
}

private func gammaApply(_ hsl: HSL, _ gamma: Double) -> String {
    let c = ColorMath.rgb(fromHSL: hsl)
    let inv = 1 / gamma
    return ColorMath.hex(fromRGB: RGB(
        r: min(255, max(0, pow(c.r / 255, inv) * 255)),
        g: min(255, max(0, pow(c.g / 255, inv) * 255)),
        b: min(255, max(0, pow(c.b / 255, inv) * 255))))
}

// MARK: - Tone curve

// Ported from Aether (https://github.com/omacom/aether)
// Copyright (c) Bjarne Overli — MIT License
//
// The monotone-cubic (Fritsch-Carlson) 256-entry LUT and its HSL-lightness
// application, from frontend/src/lib/utils/canvas-filters.ts. Endpoints
// (0,0) and (1,1) are implicit; an empty point list means "no curve".
// notes/theme-studio-tests/record-curve-fixtures.sh pins the output against
// Aether byte for byte.
enum ToneCurve {
    static let identity: [UInt8] = (0...255).map { UInt8($0) }

    // 256-entry lightness LUT from user control points; nil when empty.
    static func lut(_ points: [[Double]]) -> [UInt8]? {
        guard !points.isEmpty else { return nil }

        // JS Array.sort is stable; the original index breaks x ties the same way.
        var tagged: [(i: Int, x: Double, y: Double)] = [(0, 0, 0)]
        for (i, p) in points.enumerated() { tagged.append((i + 1, p[0], p[1])) }
        tagged.append((points.count + 1, 1, 1))
        tagged.sort { $0.x == $1.x ? $0.i < $1.i : $0.x < $1.x }
        let pts = tagged.map { (x: $0.x, y: $0.y) }
        let n = pts.count

        var m: [Double] = []
        for i in 0..<(n - 1) {
            let dx = pts[i + 1].x - pts[i].x
            let dy = pts[i + 1].y - pts[i].y
            m.append(dx == 0 ? 0 : dy / dx)
        }

        var tangents = [Double](repeating: 0, count: n)
        tangents[0] = m[0]
        tangents[n - 1] = m[n - 2]
        for i in 1..<(n - 1) {
            if m[i - 1] * m[i] <= 0 {
                tangents[i] = 0
            } else {
                tangents[i] = (m[i - 1] + m[i]) / 2
            }
        }

        // Fritsch-Carlson monotonicity correction
        for i in 0..<(n - 1) {
            if m[i] == 0 {
                tangents[i] = 0
                tangents[i + 1] = 0
            } else {
                let a = tangents[i] / m[i]
                let b = tangents[i + 1] / m[i]
                let s = a * a + b * b
                if s > 9 {
                    let t = 3 / s.squareRoot()
                    tangents[i] = t * a * m[i]
                    tangents[i + 1] = t * b * m[i]
                }
            }
        }

        var lut = [UInt8](repeating: 0, count: 256)
        var seg = 0
        for i in 0..<256 {
            let x = Double(i) / 255
            while seg < n - 2 && x > pts[seg + 1].x { seg += 1 }
            let p0 = pts[seg], p1 = pts[seg + 1]
            let h = p1.x - p0.x
            if h == 0 {
                lut[i] = UInt8(max(0, min(255, (p0.y * 255).rounded())))
                continue
            }
            let t = (x - p0.x) / h
            let t2 = t * t, t3 = t2 * t
            let h00 = 2 * t3 - 3 * t2 + 1
            let h10 = t3 - 2 * t2 + t
            let h01 = -2 * t3 + 3 * t2
            let h11 = t3 - t2
            let val = h00 * p0.y + h10 * h * tangents[seg]
                + h01 * p1.y + h11 * h * tangents[seg + 1]
            lut[i] = UInt8(max(0, min(255, (val * 255).rounded())))
        }
        return lut
    }

    // Aether's applyCurveToColors: the curve moves the HSL lightness only.
    // The 0..1 HSL helpers mirror the JS exactly; ColorMath's degrees/percent
    // round-trip would move a byte on the ties.
    static func apply(_ hex: String, lut: [UInt8]) -> String {
        guard lut.count == 256, hex.count >= 7 else { return hex }
        let rgb = ColorMath.rgb(fromHex: hex)
        let hsl = hsl01(rgb)
        let index = min(255, max(0, Int((hsl.l * 255).rounded())))
        let newL = Double(lut[index]) / 255
        let out = rgb01(h: hsl.h, s: hsl.s, l: newL)
        return ColorMath.hex(fromRGB: RGB(r: out.0 * 255, g: out.1 * 255, b: out.2 * 255))
    }

    private static func hsl01(_ rgb: RGB) -> (h: Double, s: Double, l: Double) {
        let r = rgb.r / 255, g = rgb.g / 255, b = rgb.b / 255
        let maxV = max(r, max(g, b)), minV = min(r, min(g, b))
        let l = (maxV + minV) / 2
        var h = 0.0, s = 0.0
        if maxV != minV {
            let d = maxV - minV
            s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
            if maxV == r {
                h = ((g - b) / d + (g < b ? 6.0 : 0.0)) / 6
            } else if maxV == g {
                h = ((b - r) / d + 2) / 6
            } else {
                h = ((r - g) / d + 4) / 6
            }
        }
        return (h, s, l)
    }

    private static func rgb01(h: Double, s: Double, l: Double) -> (Double, Double, Double) {
        if s == 0 { return (l, l, l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        return (hue2rgb(p, q, h + 1.0 / 3.0), hue2rgb(p, q, h), hue2rgb(p, q, h - 1.0 / 3.0))
    }

    private static func hue2rgb(_ p: Double, _ q: Double, _ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
        if t < 1.0 / 2.0 { return q }
        if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
        return p
    }
}

extension Adjustments {
    // True when the recipe changes nothing: materialise and the editor then
    // keep the base colours byte for byte.
    var isIdentity: Bool {
        vibrance == 0 && saturation == 0 && contrast == 0 && brightness == 0
            && shadows == 0 && highlights == 0 && hueShift == 0 && temperature == 0
            && tint == 0 && blackPoint == 0 && whitePoint == 0 && gamma == 1.0
    }
}

extension Palette16 {
    // The final palette the desktop shows: the stored base colours with the
    // 12 adjustments and then the tone curve applied (Aether's order). The
    // extended four go through the same chain, so the bar accent and the
    // cursor colour stay in step with the 16.
    func rendered() -> (colors: [String], extended: Extended) {
        let a = adjustments
        let lut = ToneCurve.lut(curve)
        func one(_ hex: String) -> String {
            let adjusted = a.isIdentity ? hex : adjustColor(hex, a)
            return lut.map { ToneCurve.apply(adjusted, lut: $0) } ?? adjusted
        }
        return (colors.map(one),
                Extended(accent: one(extended.accent),
                         cursor: one(extended.cursor),
                         selectionForeground: one(extended.selectionForeground),
                         selectionBackground: one(extended.selectionBackground),
                         ui: extended.ui,
                         operatorPin: extended.operatorPin,
                         syntax: extended.syntax))
    }
}

// MARK: - Presets

// 40 named palettes, ported verbatim from Aether's PRESET_THEMES
// (frontend/src/lib/constants/colors.ts); names, order and colours kept
// exactly. `mode` is ours: WCAG luminance of colors[0], light above 0.5.
struct Preset {
    let name: String
    let colors: [String]

    var mode: String { ColorMath.relativeLuminance(colors[0]) > 0.5 ? "light" : "dark" }
}

enum Presets {
    static let all: [Preset] = [
        Preset(name: "Aether", colors: [
            "#141114", "#ff637e", "#b4e173", "#ffd568", "#ff9b66", "#c09ef5", "#76ecdb", "#ffffff",
            "#766974", "#ff637e", "#b4e173", "#ffd568", "#ff9b66", "#c09ef5", "#76ecdb", "#ffffff",
        ]),
        Preset(name: "Pina", colors: [
            "#171a18", "#7db085", "#b8c082", "#e0d480", "#7dd2b8", "#b5c9a4", "#c5e8c5", "#d4d5d5",
            "#6b8071", "#8cc098", "#cdd590", "#f2e590", "#92e2c8", "#c8dab8", "#d8f5d8", "#e2e3e3",
        ]),
        Preset(name: "Sakura", colors: [
            "#0d0509", "#E85F6F", "#F29B9A", "#D4A882", "#D9A56C", "#D1B399", "#E8C099", "#f0eaed",
            "#4a3c45", "#FF7A8A", "#FFB5B4", "#E6BA94", "#EBB97E", "#E3C5AB", "#FBD2AB", "#ffffff",
        ]),
        Preset(name: "Fireside", colors: [
            "#0a1220", "#e06b58", "#889889", "#b8b5a2", "#b8b8b6", "#e48b7a", "#d0cac7", "#f0f2f5",
            "#555c65", "#e06b58", "#9eaca1", "#c8c3b8", "#cdcbc9", "#f0a19a", "#e3ddda", "#f0f2f5",
        ]),
        Preset(name: "Frost", colors: [
            "#0a0f1c", "#869AAC", "#95A8B8", "#9FADB8", "#9BB0C2", "#A8B9C6", "#B8C7D0", "#d4d5d9",
            "#5f6374", "#869AAC", "#95A8B8", "#9FADB8", "#9BB0C2", "#A8B9C6", "#B8C7D0", "#d4d5d9",
        ]),
        Preset(name: "Dracula", colors: [
            "#282a36", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#f8f8f2",
            "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#d6acff", "#ff92df", "#a4ffff", "#ffffff",
        ]),
        Preset(name: "Nord", colors: [
            "#2e3440", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#88c0d0", "#e5e9f0",
            "#4c566a", "#d08770", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#8fbcbb", "#eceff4",
        ]),
        Preset(name: "Gruvbox Dark", colors: [
            "#282828", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#ebdbb2",
            "#928374", "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c", "#fbf1c7",
        ]),
        Preset(name: "Gruvbox Material", colors: [
            "#1d2021", "#ea6962", "#a9b665", "#d8a657", "#7daea3", "#d3869b", "#89b482", "#d4be98",
            "#32302f", "#ea6962", "#a9b665", "#d8a657", "#7daea3", "#d3869b", "#89b482", "#ddc7a1",
        ]),
        Preset(name: "Solarized Dark", colors: [
            "#002b36", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#839496",
            "#073642", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3",
        ]),
        Preset(name: "Tokyo Night", colors: [
            "#1a1b26", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
            "#414868", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#c0caf5",
        ]),
        Preset(name: "Catppuccin Mocha", colors: [
            "#1e1e2e", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#cba6f7", "#94e2d5", "#cdd6f4",
            "#45475a", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#cba6f7", "#94e2d5", "#bac2de",
        ]),
        Preset(name: "One Dark", colors: [
            "#282c34", "#e06c75", "#98c379", "#e5c07b", "#61afef", "#c678dd", "#56b6c2", "#abb2bf",
            "#5c6370", "#e06c75", "#98c379", "#e5c07b", "#61afef", "#c678dd", "#56b6c2", "#ffffff",
        ]),
        Preset(name: "Monokai Pro", colors: [
            "#2d2a2e", "#ff6188", "#a9dc76", "#ffd866", "#fc9867", "#ab9df2", "#78dce8", "#fcfcfa",
            "#727072", "#ff6188", "#a9dc76", "#ffd866", "#fc9867", "#ab9df2", "#78dce8", "#fcfcfa",
        ]),
        Preset(name: "Palenight", colors: [
            "#292d3e", "#f07178", "#c3e88d", "#ffcb6b", "#82aaff", "#c792ea", "#89ddff", "#bfc7d5",
            "#676e95", "#f07178", "#c3e88d", "#ffcb6b", "#82aaff", "#c792ea", "#89ddff", "#ffffff",
        ]),
        Preset(name: "Rose Pine", colors: [
            "#191724", "#eb6f92", "#9ccfd8", "#f6c177", "#31748f", "#c4a7e7", "#ebbcba", "#e0def4",
            "#26233a", "#eb6f92", "#9ccfd8", "#f6c177", "#31748f", "#c4a7e7", "#ebbcba", "#e0def4",
        ]),
        Preset(name: "Everforest", colors: [
            "#2d353b", "#e67e80", "#a7c080", "#dbbc7f", "#7fbbb3", "#d699b6", "#83c092", "#d3c6aa",
            "#475258", "#e67e80", "#a7c080", "#dbbc7f", "#7fbbb3", "#d699b6", "#83c092", "#d3c6aa",
        ]),
        Preset(name: "Matte Black", colors: [
            "#121212", "#D35F5F", "#FFC107", "#b91c1c", "#e68e0d", "#D35F5F", "#bebebe", "#bebebe",
            "#8a8a8d", "#B91C1C", "#FFC107", "#b90a0a", "#f59e0b", "#B91C1C", "#eaeaea", "#ffffff",
        ]),
        Preset(name: "Osaka Jade", colors: [
            "#111c18", "#FF5345", "#549e6a", "#459451", "#509475", "#D2689C", "#2DD5B7", "#C1C497",
            "#53685B", "#db9f9c", "#63b07a", "#E5C736", "#ACD4CF", "#75bbb3", "#8CD3CB", "#9eebb3",
        ]),
        Preset(name: "Ristretto", colors: [
            "#2c2525", "#fd6883", "#adda78", "#f9cc6c", "#f38d70", "#a8a9eb", "#85dacc", "#e6d9db",
            "#948a8b", "#ff8297", "#c8e292", "#fcd675", "#f8a788", "#bebffd", "#9bf1e1", "#f1e5e7",
        ]),
        Preset(name: "Kanagawa", colors: [
            "#1f1f28", "#c34043", "#76946a", "#c0a36e", "#7e9cd8", "#957fb8", "#6a9589", "#dcd7ba",
            "#363646", "#e82424", "#98bb6c", "#e6c384", "#7fb4ca", "#938aa9", "#7aa89f", "#c8c093",
        ]),
        Preset(name: "Nightfox", colors: [
            "#192330", "#c94f6d", "#81b29a", "#dbc074", "#719cd6", "#9d79d6", "#63cdcf", "#cdcecf",
            "#526176", "#c94f6d", "#81b29a", "#dbc074", "#719cd6", "#9d79d6", "#63cdcf", "#cdcecf",
        ]),
        Preset(name: "Ayu Mirage", colors: [
            "#1f2430", "#f28779", "#d5ff80", "#ffd173", "#73d0ff", "#dfbfff", "#95e6cb", "#cbccc6",
            "#707a8c", "#f28779", "#d5ff80", "#ffd173", "#73d0ff", "#dfbfff", "#95e6cb", "#cbccc6",
        ]),
        Preset(name: "Oceanic Next", colors: [
            "#1b2b34", "#ec5f67", "#99c794", "#fac863", "#6699cc", "#c594c5", "#5fb3b3", "#d8dee9",
            "#65737e", "#ec5f67", "#99c794", "#fac863", "#6699cc", "#c594c5", "#5fb3b3", "#d8dee9",
        ]),
        Preset(name: "Horizon", colors: [
            "#1c1e26", "#e95678", "#29d398", "#fab795", "#26bbd9", "#ee64ac", "#59e3e3", "#fadad1",
            "#6c6f93", "#ec6a88", "#3fdaa4", "#fbc3a7", "#3fc4de", "#f075b5", "#6be4e6", "#fadad1",
        ]),
        Preset(name: "Andromeda", colors: [
            "#23262e", "#ee5d43", "#96e072", "#ffe66d", "#00a9f9", "#f92aad", "#4dd9d7", "#d5ced9",
            "#666b81", "#ee5d43", "#96e072", "#ffe66d", "#00a9f9", "#f92aad", "#4dd9d7", "#d5ced9",
        ]),
        Preset(name: "Synthwave 84", colors: [
            "#241b2f", "#fe4450", "#72f1b8", "#fede5d", "#03edf9", "#ff7edb", "#36f9f6", "#f7f7f7",
            "#495495", "#fe4450", "#72f1b8", "#fede5d", "#03edf9", "#ff7edb", "#36f9f6", "#ffffff",
        ]),
        Preset(name: "Solarized Light", colors: [
            "#fdf6e3", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#657b83",
            "#eee8d5", "#cb4b16", "#93a1a1", "#839496", "#657b83", "#6c71c4", "#586e75", "#073642",
        ]),
        Preset(name: "Gruvbox Light", colors: [
            "#fbf1c7", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#3c3836",
            "#ebdbb2", "#9d0006", "#79740e", "#b57614", "#076678", "#8f3f71", "#427b58", "#282828",
        ]),
        Preset(name: "Catppuccin Latte", colors: [
            "#eff1f5", "#d20f39", "#40a02b", "#df8e1d", "#1e66f5", "#ea76cb", "#179299", "#4c4f69",
            "#ccd0da", "#d20f39", "#40a02b", "#df8e1d", "#1e66f5", "#ea76cb", "#179299", "#5c5f77",
        ]),
        Preset(name: "One Light", colors: [
            "#fafafa", "#e45649", "#50a14f", "#c18401", "#4078f2", "#a626a4", "#0184bc", "#383a42",
            "#e5e5e6", "#e45649", "#50a14f", "#c18401", "#4078f2", "#a626a4", "#0184bc", "#090a0b",
        ]),
        Preset(name: "Rose Pine Dawn", colors: [
            "#faf4ed", "#b4637a", "#56949f", "#ea9d34", "#286983", "#907aa9", "#d7827e", "#575279",
            "#fffaf3", "#b4637a", "#56949f", "#ea9d34", "#286983", "#907aa9", "#d7827e", "#575279",
        ]),
        Preset(name: "Everforest Light", colors: [
            "#fdf6e3", "#f85552", "#8da101", "#dfa000", "#3a94c5", "#df69ba", "#35a77c", "#5c6a72",
            "#f0f0f0", "#f85552", "#8da101", "#dfa000", "#3a94c5", "#df69ba", "#35a77c", "#5c6a72",
        ]),
        Preset(name: "Tokyo Night Day", colors: [
            "#d5d6db", "#f52a65", "#587539", "#8c6c3e", "#2e7de9", "#9854f1", "#007197", "#3760bf",
            "#9699a3", "#f52a65", "#587539", "#8c6c3e", "#2e7de9", "#9854f1", "#007197", "#3760bf",
        ]),
        Preset(name: "GitHub Dark", colors: [
            "#0d1117", "#ff7b72", "#3fb950", "#d29922", "#58a6ff", "#bc8cff", "#39c5cf", "#b1bac4",
            "#484f58", "#ffa198", "#56d364", "#e3b341", "#79c0ff", "#d2a8ff", "#56d4dd", "#f0f6fc",
        ]),
        Preset(name: "GitHub Light", colors: [
            "#ffffff", "#cf222e", "#116329", "#4d2d00", "#0969da", "#8250df", "#1b7c83", "#24292f",
            "#f6f8fa", "#a40e26", "#1a7f37", "#633c01", "#0550ae", "#8250df", "#1b7c83", "#1f2328",
        ]),
        Preset(name: "Monochrome Dark", colors: [
            "#000000", "#7c7c7c", "#8b8b8b", "#a0a0a0", "#686868", "#747474", "#868686", "#b9b9b9",
            "#525252", "#7c7c7c", "#8b8b8b", "#a0a0a0", "#686868", "#747474", "#868686", "#ffffff",
        ]),
        Preset(name: "Monochrome Light", colors: [
            "#ffffff", "#5a5a5a", "#6e6e6e", "#808080", "#4a4a4a", "#5e5e5e", "#707070", "#1a1a1a",
            "#d4d4d4", "#5a5a5a", "#6e6e6e", "#808080", "#4a4a4a", "#5e5e5e", "#707070", "#000000",
        ]),
        Preset(name: "Oxocarbon Dark", colors: [
            "#161616", "#3ddbd9", "#33b1ff", "#ee5396", "#42be65", "#be95ff", "#ff7eb6", "#f2f4f8",
            "#525252", "#3ddbd9", "#33b1ff", "#ee5396", "#42be65", "#be95ff", "#ff7eb6", "#08bdba",
        ]),
        Preset(name: "Oxocarbon Light", colors: [
            "#f2f4f8", "#ff7eb6", "#0f62fe", "#ff6f00", "#42be65", "#be95ff", "#673ab7", "#393939",
            "#161616", "#ff7eb6", "#0f62fe", "#ff6f00", "#42be65", "#be95ff", "#673ab7", "#08bdba",
        ]),
    ]
}

// MARK: - Extraction modes

// The 23 extraction methods and their five groups, ported verbatim from
// Aether's EXTRACTION_MODES / EXTRACTION_MODE_GROUPS; `normal`'s label is
// True Colors per the plan. `magic` is Omacosy's own bridge, added in
// Phase 2, and is the default method -- it is not one of the 23.
struct ExtractionMode {
    let value: String
    let label: String
    let group: String
    let description: String
}

struct ExtractionGroup {
    let id: String
    let label: String
    let defaultOpen: Bool
}

enum Modes {
    static let defaultMode = "magic"

    static let groups: [ExtractionGroup] = [
        ExtractionGroup(id: "auto", label: "Auto", defaultOpen: true),
        ExtractionGroup(id: "style", label: "Style", defaultOpen: true),
        ExtractionGroup(id: "theory", label: "Color Theory", defaultOpen: false),
        ExtractionGroup(id: "mood", label: "Mood", defaultOpen: false),
        ExtractionGroup(id: "practical", label: "Practical", defaultOpen: false),
    ]

    static let all: [ExtractionMode] = [
        ExtractionMode(value: "normal",
                       label: "True Colors",
                       group: "auto",
                       description: "Picks monochrome or chromatic based on image analysis"),
        ExtractionMode(value: "monochromatic",
                       label: "Monochromatic",
                       group: "theory",
                       description: "Single hue across all slots, varying lightness"),
        ExtractionMode(value: "analogous",
                       label: "Analogous",
                       group: "theory",
                       description: "Hues within ±30° of the dominant color"),
        ExtractionMode(value: "complementary",
                       label: "Complementary",
                       group: "theory",
                       description: "Base hue alternating with its 180° opposite"),
        ExtractionMode(value: "triadic",
                       label: "Triadic",
                       group: "theory",
                       description: "Three hues evenly spaced at 120°"),
        ExtractionMode(value: "split-complementary",
                       label: "Split-Complementary",
                       group: "theory",
                       description: "Base hue plus 150° and 210° (softer complement)"),
        ExtractionMode(value: "tetradic",
                       label: "Tetradic",
                       group: "theory",
                       description: "Four hues at 90° on the color wheel"),
        ExtractionMode(value: "pastel",
                       label: "Pastel",
                       group: "style",
                       description: "Soft, low chroma, high lightness"),
        ExtractionMode(value: "muted",
                       label: "Muted",
                       group: "style",
                       description: "Subdued, low chroma, lightness-staggered"),
        ExtractionMode(value: "bright",
                       label: "Bright",
                       group: "style",
                       description: "High lightness with healthy chroma"),
        ExtractionMode(value: "colorful",
                       label: "Colorful",
                       group: "style",
                       description: "Vivid, high chroma, mid lightness"),
        ExtractionMode(value: "material",
                       label: "Material",
                       group: "style",
                       description: "Material Design-inspired with fixed bg/fg"),
        ExtractionMode(value: "fire",
                       label: "Fire",
                       group: "mood",
                       description: "Bonfire warmth — deep dark, warm ANSI"),
        ExtractionMode(value: "ocean",
                       label: "Ocean",
                       group: "mood",
                       description: "Deep blue-black, cool-shifted ANSI"),
        ExtractionMode(value: "forest",
                       label: "Forest",
                       group: "mood",
                       description: "Dark green-black, sage-shifted ANSI"),
        ExtractionMode(value: "earthtone",
                       label: "Earthtone",
                       group: "mood",
                       description: "Warm browns and beiges, very low chroma"),
        ExtractionMode(value: "neon",
                       label: "Neon",
                       group: "mood",
                       description: "Cyberpunk: very dark bg, max chroma"),
        ExtractionMode(value: "sunset",
                       label: "Sunset",
                       group: "mood",
                       description: "Warm dark with magenta cast, peach fg"),
        ExtractionMode(value: "vaporwave",
                       label: "Vaporwave",
                       group: "mood",
                       description: "Pinks, purples, cyans on a soft dark"),
        ExtractionMode(value: "midnight",
                       label: "Midnight",
                       group: "mood",
                       description: "Peaceful deep indigo, subdued silver"),
        ExtractionMode(value: "aurora",
                       label: "Aurora",
                       group: "mood",
                       description: "Shimmery green-cyan glow on deep blue-night"),
        ExtractionMode(value: "high-contrast",
                       label: "High Contrast",
                       group: "practical",
                       description: "WCAG AAA (7:1) for maximum readability"),
        ExtractionMode(value: "duotone",
                       label: "Duotone",
                       group: "practical",
                       description: "Two hues only at varying lightness"),
    ]
}

// MARK: - Extraction (Phase 2)

// Ported from Aether (https://github.com/omacom/aether)
// Copyright (c) Bjarne Overli — MIT License
//
// The extraction pipeline: sample an image's pixels in sRGB, quantize them
// in OKLab with median cut, and generate the 16-colour palette. The
// constants and the arithmetic are ported line for line, because the
// recorded fixtures are Aether's own output. All 23 Aether generators are
// here; Magic, the Omacosy bridge, is ported from derive.swift and
// term-palette.swift below.

enum Extract {
    static let ansiPaletteSize = 16
    static let imageScaleSize = 400
    static let minPixelsToSample = 1000
    static let maxPixelsToSample = 50000
    static let dominantColorsToExtract = 48

    // Vivid pixels get duplicated in the median-cut pool so a small saturated
    // accent is not drowned out by a large muted background.
    static let chromaBoostThreshold = 0.04
    static let chromaBoostMaxExtra = 3
    static let chromaBoostRampChroma = 0.16

    static let backgroundDominanceWeight = 0.6

    static let monochromeChromaThreshold = 0.04
    static let monochromeImageThreshold = 0.6
    static let hueClusterMagnitudeThreshold = 0.85
    static let monoChromaticCoverageFloor = 0.06

    static let autoMonoArcDeg = 46.0
    static let explicitMonoArcDeg = 28.0
    static let monoChromaFactorFloor = 0.4
    static let monoAccentMinLStep = 0.072

    static let accentChromaFloor = 0.05
    static let accentChromaCeil = 0.16
    static let nearAchromaticChroma = 0.03
    static let accentMinDeltaE = 0.05
    static let accentSupportChroma = 0.04
    static let hueSupportTol = 30.0
    static let minAccentHueSupport = 0.025

    static let minMeaningfulTintChroma = 0.008

    static let minChromaForAnsiMatch = 0.035
    static let lowChromaThreshold = 0.05
    static let idealChromaMin = 0.06
    static let idealChromaMax = 0.20
    static let tooDarkLightness = 0.25
    static let tooBrightLightness = 0.87

    static let minContrastRatio = 4.5
    static let minHighContrastRatio = 7.0
    static let minCommentContrast = 3.0
    static let minFgBgContrast = 7.0

    static let brightColorLightnessBoost = 0.12
    static let brightColorSaturationBoost = 1.1

    static let darkColorThreshold = 0.50

    static let oklchAnsiHues: [Double] = [29.2, 139.1, 111.3, 266.7, 326.4, 194.8]
    static let canonicalLightnessOrder: [Int] = [3, 0, 4, 1, 5, 2]

    // Aether's DecodeImage guard, kept so extraction refuses the same inputs.
    static let maxImageDimension = 16384
    static let maxImagePixels = 40_000_000
}

func clampF(_ v: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, v)) }

// MARK: Median cut in OKLab

struct OKLabBucket {
    var colors: [OKLab]
    var ranges: [[Double]]

    init(_ colors: [OKLab]) {
        self.colors = colors
        self.ranges = [[0, 0], [0, 0], [0, 0]]
        computeRanges()
    }

    mutating func computeRanges() {
        guard let first = colors.first else {
            ranges = [[0, 0], [0, 0], [0, 0]]
            return
        }
        ranges = [[first.l, first.l], [first.a, first.a], [first.b, first.b]]
        for c in colors {
            let vals = [c.l, c.a, c.b]
            for ch in 0..<3 {
                if vals[ch] < ranges[ch][0] { ranges[ch][0] = vals[ch] }
                if vals[ch] > ranges[ch][1] { ranges[ch][1] = vals[ch] }
            }
        }
    }

    func axisRange(_ axis: Int) -> Double { ranges[axis][1] - ranges[axis][0] }

    // Lightness is weighted slightly higher: it is the most perceptible axis.
    func longestAxis() -> Int {
        let lRange = axisRange(0) * 1.2
        let aRange = axisRange(1)
        let bRange = axisRange(2)
        if lRange >= aRange && lRange >= bRange { return 0 }
        if aRange >= bRange { return 1 }
        return 2
    }

    func split() -> (OKLabBucket, OKLabBucket) {
        let axis = longestAxis()
        let sorted = colors.sorted { oklabAxisValue($0, axis) < oklabAxisValue($1, axis) }
        let mid = sorted.count / 2
        return (OKLabBucket(Array(sorted[0..<mid])), OKLabBucket(Array(sorted[mid...])))
    }

    func averageColor() -> (OKLab, Int) {
        let count = colors.count
        if count == 0 { return (OKLab(l: 0, a: 0, b: 0), 0) }
        var lSum = 0.0, aSum = 0.0, bSum = 0.0
        for c in colors {
            lSum += c.l
            aSum += c.a
            bSum += c.b
        }
        let n = Double(count)
        return (OKLab(l: lSum / n, a: aSum / n, b: bSum / n), count)
    }

    func volume() -> Double { axisRange(0) * axisRange(1) * axisRange(2) * Double(colors.count) }
}

func oklabAxisValue(_ c: OKLab, _ axis: Int) -> Double {
    switch axis {
    case 0: return c.l
    case 1: return c.a
    default: return c.b
    }
}

struct ColorEntry { var hex: String; var count: Int }

// Median-cut quantization in OKLab. Returns hex colours with their pixel
// counts; callers sort by count descending.
func medianCut(_ colors: [OKLab], count numColors: Int) -> [ColorEntry] {
    if colors.isEmpty { return [] }
    if colors.count <= numColors { return deduplicateOKLabColors(colors) }

    var buckets: [OKLabBucket] = [OKLabBucket(colors)]
    while buckets.count < numColors {
        let splitIdx = findLargestSplittableOKLabBucket(buckets)
        if splitIdx == -1 { break }
        let (left, right) = buckets[splitIdx].split()
        buckets.remove(at: splitIdx)
        buckets.insert(contentsOf: [left, right], at: splitIdx)
    }

    var result: [ColorEntry] = []
    for bucket in buckets {
        let (avg, count) = bucket.averageColor()
        if count > 0 {
            result.append(ColorEntry(hex: ColorMath.hex(fromOKLab: avg), count: count))
        }
    }
    return result
}

func boostChromaticPixels(_ pixels: [OKLab]) -> [OKLab] {
    var result: [OKLab] = []
    result.reserveCapacity(pixels.count * 2)
    for px in pixels {
        result.append(px)
        let chroma = (px.a * px.a + px.b * px.b).squareRoot()
        if chroma <= Extract.chromaBoostThreshold { continue }
        let t = (chroma - Extract.chromaBoostThreshold) / Extract.chromaBoostRampChroma
        let extra = max(1, min(Int((t * Double(Extract.chromaBoostMaxExtra)).rounded()), Extract.chromaBoostMaxExtra))
        for _ in 0..<extra { result.append(px) }
    }
    return result
}

func deduplicateOKLabColors(_ colors: [OKLab]) -> [ColorEntry] {
    var unique: [ColorEntry] = []
    let threshold = 0.01
    for c in colors {
        var isDuplicate = false
        for u in unique {
            let uLab = ColorMath.oklab(fromHex: u.hex)
            if ColorMath.oklabDistance(c, uLab) < threshold {
                isDuplicate = true
                break
            }
        }
        if !isDuplicate {
            unique.append(ColorEntry(hex: ColorMath.hex(fromOKLab: c), count: 1))
        }
    }
    return unique
}

func findLargestSplittableOKLabBucket(_ buckets: [OKLabBucket]) -> Int {
    var maxVolume = 0.0
    var maxIndex = -1
    for (i, bucket) in buckets.enumerated() {
        if bucket.colors.count > 1 {
            let volume = bucket.volume()
            if volume > maxVolume {
                maxVolume = volume
                maxIndex = i
            }
        }
    }
    return maxIndex
}

// MARK: Dominant colours

func extractDominantColorsFromPixels(_ pixels: [RGB], count: Int) throws -> (colors: [String], counts: [Int]) {
    if pixels.count < Extract.minPixelsToSample / 10 {
        throw ThemeError(message: "not enough pixels to extract colors")
    }
    let labs = pixels.map { ColorMath.oklab(fromSRGB: $0) }
    let boosted = boostChromaticPixels(labs)
    let quantized = medianCut(boosted, count: count)
    if quantized.isEmpty {
        throw ThemeError(message: "no colors extracted from image")
    }
    let sorted = quantized.sorted { $0.count > $1.count }
    return (sorted.map { $0.hex.uppercased() }, sorted.map { $0.count })
}

func extractDominantColors(url: URL, count: Int) throws -> (colors: [String], counts: [Int]) {
    let sample = try sampleImage(url: url)
    return try extractDominantColorsFromPixels(sample.pixels, count: count)
}

// MARK: Analysis

func isDarkColor(_ hex: String) -> Bool {
    ColorMath.oklab(fromHex: hex).l < Extract.darkColorThreshold
}

func hueDistance(_ hue1: Double, _ hue2: Double) -> Double {
    var diff = abs(hue1 - hue2)
    if diff > 180 { diff = 360 - diff }
    return diff
}

func isMonochromeImage(_ colors: [String]) -> Bool {
    if colors.isEmpty { return false }

    var lowChromaCount = 0
    var sinSum = 0.0, cosSum = 0.0
    var chromaticCount = 0

    for c in colors {
        let lch = ColorMath.oklch(fromHex: c)
        if lch.c < Extract.monochromeChromaThreshold {
            lowChromaCount += 1
            continue
        }
        let rad = lch.h * .pi / 180
        sinSum += sin(rad)
        cosSum += cos(rad)
        chromaticCount += 1
    }

    if Double(lowChromaCount) / Double(colors.count) > Extract.monochromeImageThreshold {
        return true
    }

    if chromaticCount >= 4 {
        let mag = (sinSum * sinSum + cosSum * cosSum).squareRoot() / Double(chromaticCount)
        if mag > Extract.hueClusterMagnitudeThreshold { return true }
    }
    return false
}

func isMonochromeWeighted(_ colors: [String], _ weights: [Double]?) -> Bool {
    if colors.isEmpty { return false }
    guard let weights else { return isMonochromeImage(colors) }

    var achroW = 0.0, chromaW = 0.0, sinSum = 0.0, cosSum = 0.0
    for (i, c) in colors.enumerated() {
        let w = i < weights.count ? weights[i] : 0.0
        let lch = ColorMath.oklch(fromHex: c)
        if lch.c < Extract.monochromeChromaThreshold {
            achroW += w
            continue
        }
        chromaW += w
        let rad = lch.h * .pi / 180
        sinSum += sin(rad) * w
        cosSum += cos(rad) * w
    }

    let total = achroW + chromaW
    if total == 0 { return false }
    if chromaW / total < Extract.monoChromaticCoverageFloor { return true }
    let mag = (sinSum * sinSum + cosSum * cosSum).squareRoot() / chromaW
    return mag > Extract.hueClusterMagnitudeThreshold
}

func findColorByPerceptualLightness(_ colors: [String], _ weights: [Double]?, _ findLightest: Bool,
                                    _ excludeIndices: Set<Int>?) -> (String, Int) {
    var bestIndex = 0
    var bestScore = -Double.infinity

    for i in 0..<colors.count {
        if let excludeIndices, excludeIndices.contains(i) { continue }

        let lab = ColorMath.oklab(fromHex: colors[i])
        var score = lab.l
        if !findLightest { score = 1 - lab.l }
        if let weights, i < weights.count {
            score += Extract.backgroundDominanceWeight * weights[i]
        }

        if score > bestScore {
            bestScore = score
            bestIndex = i
        }
    }
    return (colors[bestIndex], bestIndex)
}

func findBackgroundColor(_ colors: [String], _ weights: [Double]?, _ lightMode: Bool) -> (String, Int) {
    findColorByPerceptualLightness(colors, weights, lightMode, nil)
}

func findForegroundColor(_ colors: [String], _ weights: [Double]?, _ lightMode: Bool,
                         _ bgColor: String, _ usedIndices: Set<Int>) -> (String, Int) {
    let (fgColor, fgIndex) = findColorByPerceptualLightness(colors, weights, !lightMode, usedIndices)

    let contrast = ColorMath.contrastRatio(bgColor, fgColor)
    if contrast >= Extract.minFgBgContrast { return (fgColor, fgIndex) }

    var candidates: [(index: Int, contrast: Double)] = []
    for (i, c) in colors.enumerated() {
        if usedIndices.contains(i) { continue }
        let cr = ColorMath.contrastRatio(bgColor, c)
        if cr > contrast { candidates.append((i, cr)) }
    }
    candidates.sort { $0.contrast > $1.contrast }

    if let best = candidates.first, best.contrast >= Extract.minContrastRatio {
        return (colors[best.index], best.index)
    }

    // Synthesize at the contrast extreme; -1 means "not a pool colour".
    var fgLab = ColorMath.oklab(fromHex: fgColor)
    let bgLab = ColorMath.oklab(fromHex: bgColor)
    fgLab.l = bgLab.l < 0.5 ? 0.97 : 0.05
    return (ColorMath.hex(fromOKLab: fgLab), -1)
}

func calculateColorScore(_ lch: OKLCH, _ targetHue: Double, _ lightMode: Bool) -> Double {
    let hueScore = hueDistance(lch.h, targetHue) * 2.0

    var chromaScore: Double
    if lch.c < Extract.minChromaForAnsiMatch {
        chromaScore = 80
    } else if lch.c < Extract.lowChromaThreshold {
        chromaScore = 40
    } else if lch.c < Extract.idealChromaMin {
        chromaScore = 15
    } else if lch.c <= Extract.idealChromaMax {
        chromaScore = 0
    } else {
        chromaScore = (lch.c - Extract.idealChromaMax) * 50
    }

    let idealL = lightMode ? 0.45 : 0.60

    var lightnessScore: Double
    if lch.l < Extract.tooDarkLightness {
        lightnessScore = (Extract.tooDarkLightness - lch.l) * 200
    } else if lch.l > Extract.tooBrightLightness {
        lightnessScore = (lch.l - Extract.tooBrightLightness) * 150
    } else {
        lightnessScore = abs(lch.l - idealL) * 20
    }

    return hueScore + chromaScore + lightnessScore
}

func findBestColorMatch(_ targetHue: Double, _ colorPool: [String], _ usedIndices: Set<Int>, _ lightMode: Bool) -> Int {
    var bestIndex = -1
    var bestScore = Double.infinity

    for i in 0..<colorPool.count {
        if usedIndices.contains(i) { continue }
        let lch = ColorMath.oklch(fromHex: colorPool[i])
        let score = calculateColorScore(lch, targetHue, lightMode)
        if score < bestScore {
            bestScore = score
            bestIndex = i
        }
    }

    if bestIndex != -1 { return bestIndex }
    return 0
}

func generateBrightVersion(_ hex: String) -> String {
    let lab = ColorMath.oklab(fromHex: hex)
    let lch = ColorMath.oklch(fromOKLab: lab)

    if lab.l >= 0.78 {
        let newL = min(0.94, lab.l + 0.04)
        let newC = min(0.32, max(lch.c + 0.04, lch.c * 1.3))
        return ColorMath.hex(fromOKLCH: OKLCH(l: newL, c: newC, h: lch.h))
    }

    let headroom = 0.92 - lab.l
    let boost = max(0.04, min(Extract.brightColorLightnessBoost, headroom * 0.6))
    let newL = min(0.92, lab.l + boost)
    let newC = min(0.30, lch.c * Extract.brightColorSaturationBoost)

    return ColorMath.hex(fromOKLCH: OKLCH(l: newL, c: newC, h: lch.h))
}

struct ColorLightnessInfo {
    var color: String
    var lightness: Double
    var hue: Double
}

func sortColorsByLightness(_ colors: [String]) -> [ColorLightnessInfo] {
    colors.map { c in
        let lch = ColorMath.oklch(fromHex: c)
        return ColorLightnessInfo(color: c, lightness: lch.l, hue: lch.h)
    }.sorted { $0.lightness < $1.lightness }
}

struct AnsiAssignment {
    var poolIndex: Int
    var score: Double
}

// Global greedy matching: at each step the best (ANSI slot, colour) pair is
// taken, so earlier slots cannot steal a later slot's best match.
func findOptimalAnsiAssignment(_ colorPool: [String], _ usedIndices: Set<Int>, _ lightMode: Bool) -> [AnsiAssignment?] {
    var allScores: [[(poolIndex: Int, score: Double)]] = []
    for a in 0..<6 {
        let targetHue = Extract.oklchAnsiHues[a]
        var candidates: [(poolIndex: Int, score: Double)] = []
        for (i, c) in colorPool.enumerated() {
            if usedIndices.contains(i) {
                candidates.append((i, .infinity))
            } else {
                let lch = ColorMath.oklch(fromHex: c)
                candidates.append((i, calculateColorScore(lch, targetHue, lightMode)))
            }
        }
        candidates.sort { $0.score < $1.score }
        allScores.append(candidates)
    }

    var assignments: [AnsiAssignment?] = Array(repeating: nil, count: 6)
    var assignedPoolIndices = usedIndices

    for _ in 0..<6 {
        var bestAnsi = -1
        var bestPoolIndex = -1
        var bestScore = Double.infinity

        for a in 0..<6 {
            if assignments[a] != nil { continue }
            for cand in allScores[a] {
                if assignedPoolIndices.contains(cand.poolIndex) { continue }
                if cand.score < bestScore {
                    bestScore = cand.score
                    bestAnsi = a
                    bestPoolIndex = cand.poolIndex
                }
                break // the list is sorted: the first unassigned is the best
            }
        }

        if bestAnsi == -1 { break }
        assignments[bestAnsi] = AnsiAssignment(poolIndex: bestPoolIndex, score: bestScore)
        assignedPoolIndices.insert(bestPoolIndex)
    }

    return assignments
}

// MARK: Chromatic palette

func extractChromaticHues(_ dominantColors: [String], _ weights: [Double]?, _ lightMode: Bool) -> [String] {
    let topCount = min(12, dominantColors.count)
    let topColors = Array(dominantColors[0..<topCount])
    let topWeights: [Double]? = weights.map { Array($0.prefix(topCount)) }

    var (bgColor, bgIndex) = findBackgroundColor(topColors, topWeights, lightMode)
    bgColor = synthesizeBgIfTooMid(bgColor, lightMode)
    var usedIndices: Set<Int> = [bgIndex]

    let (fgColor, fgIndex) = findForegroundColor(dominantColors, weights, lightMode, bgColor, usedIndices)
    if fgIndex >= 0 { usedIndices.insert(fgIndex) }

    var palette = Array(repeating: "", count: 16)
    palette[0] = bgColor
    palette[7] = fgColor

    // Callers guarantee at least 8 dominant colours and at most 2 pre-claimed,
    // so all six ANSI slots are filled; a direct caller with fewer gets a clear
    // error instead of a crash.
    let assignments = findOptimalAnsiAssignment(dominantColors, usedIndices, lightMode)
    for i in 0..<6 {
        guard let assignment = assignments[i] else {
            fail("the chromatic generator needs at least 8 dominant colours")
        }
        palette[i + 1] = dominantColors[assignment.poolIndex]
        usedIndices.insert(assignment.poolIndex)
    }

    return palette
}

func synthesizeBgIfTooMid(_ bgColor: String, _ lightMode: Bool) -> String {
    let lch = ColorMath.oklch(fromHex: bgColor)
    if lightMode {
        if lch.l >= 0.85 { return bgColor }
        return ColorMath.hex(fromOKLCH: OKLCH(l: 0.94, c: min(lch.c, 0.04), h: lch.h))
    }
    if lch.l <= 0.20 { return bgColor }
    return ColorMath.hex(fromOKLCH: OKLCH(l: 0.12, c: min(lch.c, 0.05), h: lch.h))
}

struct HueCluster {
    var hue: Double
    var coverage: Double
}

// A coverage-weighted hue histogram: the hue bands real chromatic pixels
// actually occupy, at least MinAccentHueSupport of the frame each. Accents
// are only allowed to use these hues.
func supportedHueClusters(_ dominantColors: [String], _ weights: [Double]?) -> [HueCluster] {
    let bins = 12 // 30-degree bands
    var binW = Array(repeating: 0.0, count: bins)
    var binSin = Array(repeating: 0.0, count: bins)
    var binCos = Array(repeating: 0.0, count: bins)

    for (k, c) in dominantColors.enumerated() {
        let lch = ColorMath.oklch(fromHex: c)
        if lch.c < Extract.accentSupportChroma { continue }
        var w = 1.0 / Double(dominantColors.count)
        if let weights, k < weights.count { w = weights[k] }
        var b = Int(lch.h / 30) % bins
        if b < 0 { b += bins }
        let rad = lch.h * .pi / 180
        binW[b] += w
        binSin[b] += sin(rad) * w
        binCos[b] += cos(rad) * w
    }

    var out: [HueCluster] = []
    for b in 0..<bins where binW[b] >= Extract.minAccentHueSupport {
        let raw = atan2(binSin[b], binCos[b]) * 180 / .pi + 360
        out.append(HueCluster(hue: raw.truncatingRemainder(dividingBy: 360), coverage: binW[b]))
    }
    return out
}

func nearestClusterHue(_ target: Double, _ clusters: [HueCluster]) -> (Double, Bool) {
    var best = Double.infinity
    var bestHue = 0.0
    for c in clusters {
        let d = hueDistance(target, c.hue)
        if d < best {
            best = d
            bestHue = c.hue
        }
    }
    return (bestHue, !clusters.isEmpty)
}

func normalizeChromaticAccents(_ p: inout [String], _ dominantColors: [String], _ weights: [Double]?, _ lightMode: Bool) {
    let target = clampF(salientChroma(dominantColors) * 0.85, Extract.accentChromaFloor, Extract.accentChromaCeil)
    let clusters = supportedHueClusters(dominantColors, weights)

    for i in 1...6 {
        var lch = ColorMath.oklch(fromHex: p[i])
        let grayPick = lch.c < Extract.nearAchromaticChroma
        var supported = false
        for cl in clusters {
            if hueDistance(lch.h, cl.hue) <= Extract.hueSupportTol {
                supported = true
                break
            }
        }
        if grayPick || !supported {
            let (h, ok) = nearestClusterHue(Extract.oklchAnsiHues[i - 1], clusters)
            if ok {
                lch.h = h
            } else if grayPick {
                lch.c = 0
            }
        }
        if lch.c > 0 && lch.c < target { lch.c = target }
        p[i] = ColorMath.hex(fromOKLCH: lch)
    }

    // Lightness-only distinctness pass.
    for i in 1...6 {
        for j in stride(from: i + 1, through: 6, by: 1) {
            if ColorMath.oklabDistance(ColorMath.oklab(fromHex: p[i]), ColorMath.oklab(fromHex: p[j])) < Extract.accentMinDeltaE {
                var lch = ColorMath.oklch(fromHex: p[j])
                if lightMode {
                    lch.l = clampF(lch.l - 0.10, 0.20, 0.85)
                } else {
                    lch.l = clampF(lch.l + 0.10, 0.30, 0.92)
                }
                p[j] = ColorMath.hex(fromOKLCH: lch)
            }
        }
    }
}

func generateCommentColor(_ bgColor: String) -> String {
    let bgLab = ColorMath.oklab(fromHex: bgColor)
    let bgLch = ColorMath.oklch(fromOKLab: bgLab)

    var targetL: Double
    if bgLab.l < 0.5 {
        targetL = min(1.0, bgLab.l + 0.30)
    } else {
        targetL = max(0.0, bgLab.l - 0.30)
    }

    let commentChroma = 0.01
    var commentColor = ColorMath.hex(fromOKLCH: OKLCH(l: targetL, c: commentChroma, h: bgLch.h))

    var contrast = ColorMath.contrastRatio(bgColor, commentColor)
    if contrast < Extract.minCommentContrast {
        let step = 0.05
        if bgLab.l < 0.5 {
            while targetL < 0.95 && contrast < Extract.minCommentContrast {
                targetL += step
                commentColor = ColorMath.hex(fromOKLCH: OKLCH(l: targetL, c: commentChroma, h: bgLch.h))
                contrast = ColorMath.contrastRatio(bgColor, commentColor)
            }
        } else {
            while targetL > 0.05 && contrast < Extract.minCommentContrast {
                targetL -= step
                commentColor = ColorMath.hex(fromOKLCH: OKLCH(l: targetL, c: commentChroma, h: bgLch.h))
                contrast = ColorMath.contrastRatio(bgColor, commentColor)
            }
        }
    }

    return commentColor
}

func boostContrastAgainstBg(_ hex: String, _ bgColor: String, _ targetRatio: Double) -> String {
    let lab = ColorMath.oklab(fromHex: hex)
    var lch = ColorMath.oklch(fromOKLab: lab)
    let bgLab = ColorMath.oklab(fromHex: bgColor)

    let step = 0.03
    if bgLab.l < 0.5 {
        while lch.l < 0.95 {
            lch.l += step
            let candidate = ColorMath.hex(fromOKLCH: lch)
            if ColorMath.contrastRatio(bgColor, candidate) >= targetRatio { return candidate }
        }
    } else {
        while lch.l > 0.05 {
            lch.l -= step
            let candidate = ColorMath.hex(fromOKLCH: lch)
            if ColorMath.contrastRatio(bgColor, candidate) >= targetRatio { return candidate }
        }
    }

    return ColorMath.hex(fromOKLCH: lch)
}

func generateChromaticPalette(_ dominantColors: [String], _ weights: [Double]?, _ lightMode: Bool) -> [String] {
    var palette = extractChromaticHues(dominantColors, weights, lightMode)
    normalizeChromaticAccents(&palette, dominantColors, weights, lightMode)
    finalizePalette(&palette)
    return palette
}

// MARK: Monochrome / monochromatic palettes

func synthesizeMonoBgIfMuddy(_ bgColor: String, _ lightMode: Bool) -> String {
    let lch = ColorMath.oklch(fromHex: bgColor)
    if lightMode {
        if lch.l >= 0.75 { return bgColor }
        return ColorMath.hex(fromOKLCH: OKLCH(l: 0.94, c: min(lch.c, 0.04), h: lch.h))
    }
    if lch.l <= 0.35 { return bgColor }
    return ColorMath.hex(fromOKLCH: OKLCH(l: 0.14, c: min(lch.c, 0.06), h: lch.h))
}

func detectMonochromeTint(_ colors: [String]) -> (hue: Double, hasTint: Bool, tintStrength: Double) {
    if colors.isEmpty { return (0, false, 0) }
    var sinSum = 0.0, cosSum = 0.0, chromaSum = 0.0

    for c in colors {
        let lch = ColorMath.oklch(fromHex: c)
        if lch.c > 0.005 {
            let weight = lch.c
            let rad = lch.h * .pi / 180
            sinSum += sin(rad) * weight
            cosSum += cos(rad) * weight
            chromaSum += weight
        }
    }

    let avgChroma = chromaSum / Double(colors.count)
    if avgChroma < Extract.minMeaningfulTintChroma { return (0, false, 0) }

    let meanSin = sinSum / chromaSum
    let meanCos = cosSum / chromaSum
    let raw = atan2(meanSin, meanCos) * 180 / .pi + 360
    let avgHue = raw.truncatingRemainder(dividingBy: 360)
    let concentration = (meanSin * meanSin + meanCos * meanCos).squareRoot()
    return (avgHue, true, concentration * avgChroma)
}

func salientChroma(_ colors: [String]) -> Double {
    if colors.isEmpty { return 0 }
    var chromas = colors.map { ColorMath.oklch(fromHex: $0).c }
    chromas.sort()
    let idx = Int((0.9 * Double(chromas.count - 1)).rounded())
    return chromas[idx]
}

func mean6(_ v: [Double]) -> Double { v.reduce(0, +) / 6 }

func monoChromaFactor(_ dominantColors: [String], _ refMean: Double) -> Double {
    clampF(salientChroma(dominantColors) / refMean, Extract.monoChromaFactorFloor, 1.0)
}

func foldHueIntoArc(_ canonicalHue: Double, _ baseHue: Double, _ arcDeg: Double) -> Double {
    let d = (canonicalHue - baseHue + 540).truncatingRemainder(dividingBy: 360) - 180
    return (baseHue + (d / 180.0) * arcDeg + 360).truncatingRemainder(dividingBy: 360)
}

func monoAccentRamp(_ bg: String, _ lightMode: Bool) -> [Double] {
    var start: Double, step: Double
    if lightMode {
        let hi = neutralReadableL(bg, true, Extract.minContrastRatio) - 0.02
        start = hi
        step = -max(Extract.monoAccentMinLStep, (hi - 0.16) / 5.0)
    } else {
        let lo = neutralReadableL(bg, false, Extract.minContrastRatio) + 0.02
        start = lo
        step = max(Extract.monoAccentMinLStep, (0.92 - lo) / 5.0)
    }

    var slotL = Array(repeating: 0.0, count: 6)
    for (pos, slot) in Extract.canonicalLightnessOrder.enumerated() {
        slotL[slot] = clampF(start + step * Double(pos), 0.06, 0.97)
    }
    return slotL
}

func ensureMonoHeadroom(_ bg: String, _ lightMode: Bool) -> String {
    let lch = ColorMath.oklch(fromHex: bg)
    if lightMode {
        if neutralReadableL(bg, true, Extract.minContrastRatio) < 0.42 {
            return ColorMath.hex(fromOKLCH: OKLCH(l: 0.95, c: min(lch.c, 0.04), h: lch.h))
        }
        return bg
    }
    if neutralReadableL(bg, false, Extract.minContrastRatio) > 0.60 {
        return ColorMath.hex(fromOKLCH: OKLCH(l: 0.13, c: min(lch.c, 0.06), h: lch.h))
    }
    return bg
}

func generateMonochromePalette(_ grayColors: [String], _ lightMode: Bool) -> [String] {
    let (tintHue, hasTint, _) = detectMonochromeTint(grayColors)
    if !hasTint {
        return generateGrayscaleMonochromaticPalette(grayColors, lightMode)
    }
    return generateTintedMonochromaticPalette(grayColors, lightMode, tintHue, Extract.autoMonoArcDeg)
}

func generateMonochromaticPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let (tintHue, hasTint, _) = detectMonochromeTint(dominantColors)
    if !hasTint {
        return generateGrayscaleMonochromaticPalette(dominantColors, lightMode)
    }
    return generateTintedMonochromaticPalette(dominantColors, lightMode, tintHue, Extract.explicitMonoArcDeg)
}

func neutralReadableL(_ bg: String, _ lightMode: Bool, _ ratio: Double) -> Double {
    func gray(_ l: Double) -> String { ColorMath.hex(fromOKLCH: OKLCH(l: l, c: 0, h: 0)) }
    if !lightMode {
        var l = 0.20
        while l <= 0.95 {
            if ColorMath.contrastRatio(bg, gray(l)) >= ratio { return l }
            l += 0.01
        }
        return 0.55
    }
    var l = 0.80
    while l >= 0.05 {
        if ColorMath.contrastRatio(bg, gray(l)) >= ratio { return l }
        l -= 0.01
    }
    return 0.45
}

func generateGrayscaleMonochromaticPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let sortedByLightness = sortColorsByLightness(dominantColors)
    let darkest = sortedByLightness[0]
    let lightest = sortedByLightness[sortedByLightness.count - 1]

    var palette = Array(repeating: "", count: 16)

    if lightMode {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: max(0.94, lightest.lightness), c: 0, h: 0))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: min(0.22, darkest.lightness), c: 0, h: 0))
    } else {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: min(0.14, darkest.lightness), c: 0, h: 0))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: max(0.88, lightest.lightness), c: 0, h: 0))
    }

    palette[0] = ensureMonoHeadroom(palette[0], lightMode)
    let slotL = monoAccentRamp(palette[0], lightMode)
    for i in 0..<6 {
        palette[i + 1] = ColorMath.hex(fromOKLCH: OKLCH(l: slotL[i], c: 0, h: 0))
    }

    palette[8] = generateCommentColor(palette[0])

    let bump = lightMode ? -0.06 : 0.06
    for i in 0..<6 {
        let l = max(0.05, min(0.97, slotL[i] + bump))
        palette[i + 9] = ColorMath.hex(fromOKLCH: OKLCH(l: l, c: 0, h: 0))
    }

    palette[15] = lightMode
        ? ColorMath.hex(fromOKLCH: OKLCH(l: 0.04, c: 0, h: 0))
        : ColorMath.hex(fromOKLCH: OKLCH(l: 0.99, c: 0, h: 0))

    return palette
}

func generateTintedMonochromaticPalette(_ dominantColors: [String], _ lightMode: Bool,
                                        _ baseHue: Double, _ arcDeg: Double) -> [String] {
    let sortedByLightness = sortColorsByLightness(dominantColors)
    let darkest = sortedByLightness[0]
    let lightest = sortedByLightness[sortedByLightness.count - 1]

    var palette = Array(repeating: "", count: 16)

    if lightMode {
        palette[0] = synthesizeMonoBgIfMuddy(lightest.color, lightMode)
        palette[7] = darkest.color
    } else {
        palette[0] = synthesizeMonoBgIfMuddy(darkest.color, lightMode)
        palette[7] = lightest.color
    }
    palette[0] = ensureMonoHeadroom(palette[0], lightMode)

    if ColorMath.contrastRatio(palette[0], palette[7]) < Extract.minFgBgContrast {
        let bgLab = ColorMath.oklab(fromHex: palette[0])
        var fgLab = ColorMath.oklab(fromHex: palette[7])
        fgLab.l = bgLab.l < 0.5 ? 0.97 : 0.05
        palette[7] = ColorMath.hex(fromOKLab: fgLab)
    }

    let chromaLevels: [Double] = [0.09, 0.11, 0.13, 0.10, 0.12, 0.14]
    let brightChromaLevels: [Double] = [0.11, 0.14, 0.16, 0.12, 0.15, 0.17]
    let chromaFactor = monoChromaFactor(dominantColors, mean6(chromaLevels))

    let slotL = monoAccentRamp(palette[0], lightMode)

    for i in 0..<6 {
        let hue = foldHueIntoArc(Extract.oklchAnsiHues[i], baseHue, arcDeg)
        palette[i + 1] = ColorMath.hex(fromOKLCH: OKLCH(l: slotL[i], c: chromaLevels[i] * chromaFactor, h: hue))
    }

    palette[8] = generateCommentColor(palette[0])

    let brightAdj = lightMode ? -0.07 : 0.07
    for i in 0..<6 {
        let hue = foldHueIntoArc(Extract.oklchAnsiHues[i], baseHue, arcDeg)
        let l = clampF(slotL[i] + brightAdj, 0.18, 0.96)
        palette[i + 9] = ColorMath.hex(fromOKLCH: OKLCH(l: l, c: brightChromaLevels[i] * chromaFactor, h: hue))
    }

    palette[15] = lightMode
        ? ColorMath.hex(fromOKLCH: OKLCH(l: 0.08, c: 0.03, h: baseHue))
        : ColorMath.hex(fromOKLCH: OKLCH(l: 0.97, c: 0.015, h: baseHue))

    return palette
}

// MARK: Style, scheme, mood and practical generators (Phase 2b)

// `oklchRule` shapes an OKLCH colour into a mode-specific output, one rule
// per ladder. Ported from Aether's palette_modes.go.
struct OklchRule {
    let light: (OKLCH) -> OKLCH
    let dark: (OKLCH) -> OKLCH

    func apply(_ lch: OKLCH, _ lightMode: Bool) -> OKLCH {
        lightMode ? light(lch) : dark(lch)
    }
}

// pullHueToward shifts a hue toward target by strength along the shorter arc.
func pullHueToward(_ hue: Double, _ target: Double, _ strength: Double) -> Double {
    let diff = (target - hue + 540).truncatingRemainder(dividingBy: 360) - 180
    return (hue + diff * strength + 360).truncatingRemainder(dividingBy: 360)
}

// The hue of the image's most chromatic dominant colour: the colour identity
// the schemes and moods pivot on. Achromatic images report 0 (red).
func extractDominantHue(_ dominantColors: [String]) -> Double {
    var hue = 0.0
    var bestChroma = 0.0
    for c in dominantColors {
        let lch = ColorMath.oklch(fromHex: c)
        if lch.c > bestChroma {
            bestChroma = lch.c
            hue = lch.h
        }
    }
    return hue
}

// transformChromaticPalette extracts image-derived hues and rebuilds the
// palette in OKLCH through the three rules, then derives slots 8/9-15 and
// enforces AA contrast against the transformed background.
func transformChromaticPalette(_ dominantColors: [String], _ lightMode: Bool,
                               _ bgRule: OklchRule, _ fgRule: OklchRule, _ ansiRule: OklchRule,
                               _ ansiLightnessOffsets: [Double]) -> [String] {
    let base = extractChromaticHues(dominantColors, nil, lightMode)

    var result = Array(repeating: "", count: 16)
    result[0] = ColorMath.hex(fromOKLCH: bgRule.apply(ColorMath.oklch(fromHex: base[0]), lightMode))
    result[7] = ColorMath.hex(fromOKLCH: fgRule.apply(ColorMath.oklch(fromHex: base[7]), lightMode))

    for i in 0..<6 {
        var shaped = ansiRule.apply(ColorMath.oklch(fromHex: base[i + 1]), lightMode)
        shaped.l = clampF(shaped.l + ansiLightnessOffsets[i], 0.05, 0.95)
        result[i + 1] = ColorMath.hex(fromOKLCH: shaped)
    }

    finalizePalette(&result)
    return result
}

func generatePastelPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let bgRule = OklchRule(
        light: { OKLCH(l: 0.96, c: 0.012, h: $0.h) },
        dark: { OKLCH(l: 0.20, c: 0.022, h: $0.h) })
    let fgRule = OklchRule(
        light: { OKLCH(l: 0.32, c: 0.05, h: $0.h) },
        dark: { OKLCH(l: 0.85, c: 0.04, h: $0.h) })
    let ansiRule = OklchRule(
        light: { OKLCH(l: 0.55, c: clampF($0.c, 0.045, 0.07), h: $0.h) },
        dark: { OKLCH(l: 0.78, c: clampF($0.c, 0.05, 0.075), h: $0.h) })
    let stagger: [Double] = [-0.04, +0.02, +0.05, -0.03, -0.01, +0.03]
    return transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, stagger)
}

func generateColorfulPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let bgRule = OklchRule(
        light: { OKLCH(l: 0.97, c: 0.012, h: $0.h) },
        dark: { OKLCH(l: 0.10, c: 0.022, h: $0.h) })
    let fgRule = OklchRule(
        light: { OKLCH(l: 0.18, c: 0.04, h: $0.h) },
        dark: { OKLCH(l: 0.92, c: 0.03, h: $0.h) })
    let ansiRule = OklchRule(
        light: { OKLCH(l: 0.50, c: clampF(max($0.c, 0.14), 0.14, 0.20), h: $0.h) },
        dark: { OKLCH(l: 0.65, c: clampF(max($0.c, 0.14), 0.14, 0.20), h: $0.h) })
    let stagger: [Double] = [-0.05, +0.02, +0.06, -0.03, -0.02, +0.04]
    return transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, stagger)
}

// Muted: low chroma, subdued, with a widened lightness stagger because the
// slots cannot lean on chroma differences for distinguishability.
func generateMutedPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let bgRule = OklchRule(
        light: { OKLCH(l: 0.94, c: 0.010, h: $0.h) },
        dark: { OKLCH(l: 0.16, c: 0.018, h: $0.h) })
    let fgRule = OklchRule(
        light: { OKLCH(l: 0.28, c: 0.045, h: $0.h) },
        dark: { OKLCH(l: 0.84, c: 0.035, h: $0.h) })
    let ansiRule = OklchRule(
        light: { OKLCH(l: 0.48, c: clampF($0.c * 0.5, 0.035, 0.065), h: $0.h) },
        dark: { OKLCH(l: 0.62, c: clampF($0.c * 0.5, 0.035, 0.065), h: $0.h) })
    let stagger: [Double] = [-0.10, -0.04, +0.04, +0.10, -0.07, +0.07]
    return transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, stagger)
}

func generateBrightPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let bgRule = OklchRule(
        light: { OKLCH(l: 0.98, c: 0.010, h: $0.h) },
        dark: { OKLCH(l: 0.10, c: 0.020, h: $0.h) })
    let fgRule = OklchRule(
        light: { OKLCH(l: 0.15, c: 0.04, h: $0.h) },
        dark: { OKLCH(l: 0.92, c: 0.025, h: $0.h) })
    let ansiRule = OklchRule(
        light: { OKLCH(l: 0.42, c: clampF(max($0.c, 0.10), 0.10, 0.18), h: $0.h) },
        dark: { OKLCH(l: 0.78, c: clampF(max($0.c, 0.10), 0.10, 0.18), h: $0.h) })
    let stagger: [Double] = [-0.04, +0.01, +0.06, -0.03, -0.02, +0.03]
    return transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, stagger)
}

// Material Design-inspired, HSL rather than OKLCH like the other modes: the
// spec fixes the neutral bg/fg and an HSL accent contract, so porting this
// to OKLCH would drift from the spec.
func generateMaterialPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    var palette = Array(repeating: "", count: 16)
    var usedIndices = Set<Int>()

    palette[0] = lightMode ? "#fafafa" : "#121212"
    palette[7] = lightMode ? "#212121" : "#ffffff"

    for i in 0..<Extract.oklchAnsiHues.count {
        let matchIndex = findBestColorMatch(Extract.oklchAnsiHues[i], dominantColors, usedIndices, lightMode)
        let matchedColor = dominantColors[matchIndex]
        let hsl = ColorMath.hsl(fromHex: matchedColor)

        let refinedSaturation = max(hsl.s, 35)
        let refinedLightness = lightMode ? max(35, min(60, hsl.l)) : max(45, min(70, hsl.l))

        palette[i + 1] = ColorMath.hex(fromHSL: HSL(h: hsl.h, s: refinedSaturation, l: refinedLightness))
        usedIndices.insert(matchIndex)
    }

    palette[8] = lightMode ? "#757575" : "#9e9e9e"

    for i in 1...6 {
        let hsl = ColorMath.hsl(fromHex: palette[i])
        let brightSaturation = min(100, hsl.s + 8)
        let brightLightness = lightMode ? max(30, hsl.l - 8) : min(75, hsl.l + 8)
        palette[i + 8] = ColorMath.hex(fromHSL: HSL(h: hsl.h, s: brightSaturation, l: brightLightness))
    }

    palette[15] = lightMode ? "#000000" : "#ffffff"
    return palette
}

// Analogous: ±30° around the dominant hue, lightness alternating between
// dim and bright slots so six close hues stay distinguishable.
func generateAnalogousPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let sortedByLightness = sortColorsByLightness(dominantColors)
    let darkest = sortedByLightness[0]
    let lightest = sortedByLightness[sortedByLightness.count - 1]

    var palette = Array(repeating: "", count: 16)

    if lightMode {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: max(0.92, lightest.lightness), c: 0.02, h: baseHue))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: min(0.28, darkest.lightness + 0.05), c: 0.04, h: baseHue))
    } else {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: min(0.16, darkest.lightness), c: 0.03, h: baseHue))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: max(0.88, lightest.lightness - 0.05), c: 0.025, h: baseHue))
    }

    let analogousOffsets: [Double] = [-30, -18, -6, 6, 18, 30]
    let chromaLevels: [Double] = [0.10, 0.13, 0.09, 0.14, 0.10, 0.12]
    let lightnessStagger: [Double] = [-0.06, +0.04, -0.04, +0.06, -0.05, +0.05]
    let lightnessBase = lightMode ? 0.50 : 0.62

    for i in 0..<6 {
        let hue = (baseHue + analogousOffsets[i] + 360).truncatingRemainder(dividingBy: 360)
        let lightness = clampF(lightnessBase + lightnessStagger[i], 0.30, 0.85)
        palette[i + 1] = ColorMath.hex(fromOKLCH: OKLCH(l: lightness, c: chromaLevels[i], h: hue))
    }

    palette[8] = generateCommentColor(palette[0])

    for i in 0..<6 {
        let hue = (baseHue + analogousOffsets[i] + 360).truncatingRemainder(dividingBy: 360)
        var brightL = clampF(lightnessBase + lightnessStagger[i] + 0.10, 0.30, 0.92)
        if lightMode { brightL = clampF(lightnessBase + lightnessStagger[i] - 0.10, 0.20, 0.70) }
        palette[i + 9] = ColorMath.hex(fromOKLCH: OKLCH(l: brightL, c: chromaLevels[i] + 0.02, h: hue))
    }

    palette[15] = lightMode
        ? ColorMath.hex(fromOKLCH: OKLCH(l: 0.10, c: 0.04, h: baseHue))
        : ColorMath.hex(fromOKLCH: OKLCH(l: 0.97, c: 0.015, h: baseHue))

    return palette
}

// MARK: Colour-theory schemes

// schemeBackground synthesizes near-extreme bg/fg with a subtle hue tint, so
// the structural hue relationships do the visual work.
func schemeBackground(_ baseHue: Double, _ lightMode: Bool) -> (String, String) {
    if lightMode {
        return (ColorMath.hex(fromOKLCH: OKLCH(l: 0.96, c: 0.012, h: baseHue)),
                ColorMath.hex(fromOKLCH: OKLCH(l: 0.22, c: 0.04, h: baseHue)))
    }
    return (ColorMath.hex(fromOKLCH: OKLCH(l: 0.13, c: 0.022, h: baseHue)),
            ColorMath.hex(fromOKLCH: OKLCH(l: 0.88, c: 0.025, h: baseHue)))
}

func buildSchemePalette(_ baseHue: Double, _ lightMode: Bool,
                        _ hues: [Double], _ chromas: [Double], _ lightnessOffsets: [Double]) -> [String] {
    let lightnessBase = lightMode ? 0.48 : 0.65

    var palette = Array(repeating: "", count: 16)
    (palette[0], palette[7]) = schemeBackground(baseHue, lightMode)

    for i in 0..<6 {
        let l = clampF(lightnessBase + lightnessOffsets[i], 0.30, 0.85)
        palette[i + 1] = ColorMath.hex(fromOKLCH: OKLCH(l: l, c: chromas[i],
                                                        h: (hues[i] + 360).truncatingRemainder(dividingBy: 360)))
    }

    finalizePalette(&palette)
    return palette
}

func generateComplementaryPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let compHue = (baseHue + 180).truncatingRemainder(dividingBy: 360)

    let hues: [Double] = [baseHue - 8, compHue - 8, baseHue, compHue, baseHue + 8, compHue + 8]
    let chromas: [Double] = [0.14, 0.14, 0.11, 0.11, 0.16, 0.16]
    let offsets: [Double] = [-0.06, -0.04, +0.04, +0.02, +0.08, +0.06]
    return buildSchemePalette(baseHue, lightMode, hues, chromas, offsets)
}

func generateTriadicPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let h2 = (baseHue + 120).truncatingRemainder(dividingBy: 360)
    let h3 = (baseHue + 240).truncatingRemainder(dividingBy: 360)

    let hues: [Double] = [baseHue, h2, h3, baseHue, h2, h3]
    let chromas: [Double] = [0.13, 0.13, 0.13, 0.16, 0.16, 0.16]
    let offsets: [Double] = [+0.05, +0.05, +0.05, -0.07, -0.07, -0.07]
    return buildSchemePalette(baseHue, lightMode, hues, chromas, offsets)
}

func generateSplitComplementaryPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let h2 = (baseHue + 150).truncatingRemainder(dividingBy: 360)
    let h3 = (baseHue + 210).truncatingRemainder(dividingBy: 360)

    let hues: [Double] = [baseHue, h2, h3, baseHue, h2, h3]
    let chromas: [Double] = [0.14, 0.13, 0.13, 0.17, 0.16, 0.16]
    let offsets: [Double] = [+0.05, +0.05, +0.05, -0.06, -0.06, -0.06]
    return buildSchemePalette(baseHue, lightMode, hues, chromas, offsets)
}

func generateTetradicPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let h2 = (baseHue + 90).truncatingRemainder(dividingBy: 360)
    let h3 = (baseHue + 180).truncatingRemainder(dividingBy: 360)
    let h4 = (baseHue + 270).truncatingRemainder(dividingBy: 360)

    let hues: [Double] = [baseHue, h2, h3, h4, baseHue, h3]
    let chromas: [Double] = [0.12, 0.12, 0.12, 0.12, 0.15, 0.15]
    let offsets: [Double] = [+0.04, -0.02, +0.04, -0.02, +0.10, +0.10]
    return buildSchemePalette(baseHue, lightMode, hues, chromas, offsets)
}

// MARK: Mood palettes

typealias MoodSpec = (
    bgDark: OKLCH, bgLight: OKLCH, fgDark: OKLCH, fgLight: OKLCH,
    ansiHueAnchor: Double, ansiTintStrength: Double,
    ansiChromaMin: Double, ansiChromaMax: Double,
    ansiLightnessDark: Double, ansiLightnessLight: Double,
    stagger: [Double]
)

// moodPalette pulls each ANSI hue toward the mood anchor by tintStrength
// (0 keeps the image hue, 1 replaces it), clamps chroma into the mood's band
// and sets lightness at the mood's target plus the per-slot stagger.
func moodPalette(_ dominantColors: [String], _ lightMode: Bool, _ spec: MoodSpec) -> [String] {
    let bgRule = OklchRule(light: { _ in spec.bgLight }, dark: { _ in spec.bgDark })
    let fgRule = OklchRule(light: { _ in spec.fgLight }, dark: { _ in spec.fgDark })
    let ansiRule = OklchRule(
        light: { lch in
            let h = pullHueToward(lch.h, spec.ansiHueAnchor, spec.ansiTintStrength)
            return OKLCH(l: spec.ansiLightnessLight, c: clampF(lch.c, spec.ansiChromaMin, spec.ansiChromaMax), h: h)
        },
        dark: { lch in
            let h = pullHueToward(lch.h, spec.ansiHueAnchor, spec.ansiTintStrength)
            return OKLCH(l: spec.ansiLightnessDark, c: clampF(lch.c, spec.ansiChromaMin, spec.ansiChromaMax), h: h)
        })
    return transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, spec.stagger)
}

func generateFirePalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.09, c: 0.045, h: 28),
        bgLight: OKLCH(l: 0.95, c: 0.030, h: 45),
        fgDark: OKLCH(l: 0.90, c: 0.040, h: 55),
        fgLight: OKLCH(l: 0.22, c: 0.060, h: 20),
        ansiHueAnchor: 30, ansiTintStrength: 0.28,
        ansiChromaMin: 0.07, ansiChromaMax: 0.12,
        ansiLightnessDark: 0.62, ansiLightnessLight: 0.46,
        stagger: [-0.05, +0.01, +0.07, -0.04, -0.02, +0.03]))
}

func generateOceanPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.10, c: 0.050, h: 240),
        bgLight: OKLCH(l: 0.96, c: 0.030, h: 215),
        fgDark: OKLCH(l: 0.90, c: 0.035, h: 205),
        fgLight: OKLCH(l: 0.20, c: 0.055, h: 230),
        ansiHueAnchor: 220, ansiTintStrength: 0.28,
        ansiChromaMin: 0.09, ansiChromaMax: 0.14,
        ansiLightnessDark: 0.60, ansiLightnessLight: 0.44,
        stagger: [-0.05, +0.02, +0.06, -0.03, -0.01, +0.03]))
}

func generateForestPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.13, c: 0.040, h: 145),
        bgLight: OKLCH(l: 0.95, c: 0.025, h: 130),
        fgDark: OKLCH(l: 0.88, c: 0.035, h: 125),
        fgLight: OKLCH(l: 0.24, c: 0.050, h: 140),
        ansiHueAnchor: 145, ansiTintStrength: 0.25,
        ansiChromaMin: 0.06, ansiChromaMax: 0.10,
        ansiLightnessDark: 0.66, ansiLightnessLight: 0.48,
        stagger: [-0.05, +0.02, +0.07, -0.03, -0.01, +0.04]))
}

func generateEarthtonePalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.18, c: 0.040, h: 40),
        bgLight: OKLCH(l: 0.93, c: 0.025, h: 60),
        fgDark: OKLCH(l: 0.84, c: 0.050, h: 50),
        fgLight: OKLCH(l: 0.26, c: 0.055, h: 35),
        ansiHueAnchor: 45, ansiTintStrength: 0.40,
        ansiChromaMin: 0.05, ansiChromaMax: 0.09,
        ansiLightnessDark: 0.58, ansiLightnessLight: 0.44,
        stagger: [-0.10, -0.04, +0.04, +0.10, -0.07, +0.07]))
}

func generateNeonPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.05, c: 0.030, h: 280),
        bgLight: OKLCH(l: 0.97, c: 0.015, h: 280),
        fgDark: OKLCH(l: 0.92, c: 0.045, h: 175),
        fgLight: OKLCH(l: 0.18, c: 0.060, h: 290),
        ansiHueAnchor: 0, ansiTintStrength: 0,
        ansiChromaMin: 0.20, ansiChromaMax: 0.26,
        ansiLightnessDark: 0.72, ansiLightnessLight: 0.50,
        stagger: [-0.03, +0.01, +0.04, -0.02, -0.01, +0.02]))
}

func generateSunsetPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.12, c: 0.060, h: 350),
        bgLight: OKLCH(l: 0.96, c: 0.030, h: 30),
        fgDark: OKLCH(l: 0.90, c: 0.050, h: 30),
        fgLight: OKLCH(l: 0.24, c: 0.060, h: 350),
        ansiHueAnchor: 20, ansiTintStrength: 0.32,
        ansiChromaMin: 0.12, ansiChromaMax: 0.18,
        ansiLightnessDark: 0.70, ansiLightnessLight: 0.50,
        stagger: [-0.05, +0.02, +0.07, -0.04, -0.02, +0.04]))
}

func generateVaporwavePalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.15, c: 0.060, h: 315),
        bgLight: OKLCH(l: 0.96, c: 0.025, h: 320),
        fgDark: OKLCH(l: 0.90, c: 0.060, h: 190),
        fgLight: OKLCH(l: 0.26, c: 0.060, h: 310),
        ansiHueAnchor: 320, ansiTintStrength: 0.28,
        ansiChromaMin: 0.10, ansiChromaMax: 0.16,
        ansiLightnessDark: 0.74, ansiLightnessLight: 0.52,
        stagger: [-0.04, +0.02, +0.06, -0.03, -0.01, +0.04]))
}

func generateMidnightPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.07, c: 0.035, h: 250),
        bgLight: OKLCH(l: 0.95, c: 0.020, h: 240),
        fgDark: OKLCH(l: 0.88, c: 0.020, h: 220),
        fgLight: OKLCH(l: 0.22, c: 0.045, h: 250),
        ansiHueAnchor: 250, ansiTintStrength: 0.20,
        ansiChromaMin: 0.07, ansiChromaMax: 0.12,
        ansiLightnessDark: 0.62, ansiLightnessLight: 0.42,
        stagger: [-0.04, +0.01, +0.05, -0.03, -0.02, +0.03]))
}

func generateAuroraPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    return moodPalette(dominantColors, lightMode, (
        bgDark: OKLCH(l: 0.08, c: 0.045, h: 240),
        bgLight: OKLCH(l: 0.96, c: 0.025, h: 220),
        fgDark: OKLCH(l: 0.92, c: 0.040, h: 175),
        fgLight: OKLCH(l: 0.20, c: 0.055, h: 240),
        ansiHueAnchor: 160, ansiTintStrength: 0.42,
        ansiChromaMin: 0.12, ansiChromaMax: 0.18,
        ansiLightnessDark: 0.70, ansiLightnessLight: 0.50,
        stagger: [-0.05, +0.02, +0.06, -0.03, -0.01, +0.04]))
}

// MARK: Practical palettes

// High Contrast: image-aware hues on a hard-extreme background, every ANSI
// slot at WCAG AAA (7:1).
func generateHighContrastPalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let bgRule = OklchRule(
        light: { OKLCH(l: 0.99, c: 0.005, h: $0.h) },
        dark: { OKLCH(l: 0.05, c: 0.010, h: $0.h) })
    let fgRule = OklchRule(
        light: { OKLCH(l: 0.10, c: 0.020, h: $0.h) },
        dark: { OKLCH(l: 0.95, c: 0.015, h: $0.h) })
    let ansiRule = OklchRule(
        light: { OKLCH(l: 0.32, c: clampF($0.c, 0.10, 0.18), h: $0.h) },
        dark: { OKLCH(l: 0.82, c: clampF($0.c, 0.10, 0.18), h: $0.h) })
    let stagger: [Double] = [-0.03, +0.01, +0.04, -0.02, -0.01, +0.02]

    var palette = transformChromaticPalette(dominantColors, lightMode, bgRule, fgRule, ansiRule, stagger)
    for i in 1...6 {
        if ColorMath.contrastRatio(palette[0], palette[i]) >= Extract.minHighContrastRatio { continue }
        palette[i] = boostContrastAgainstBg(palette[i], palette[0], Extract.minHighContrastRatio)
        palette[i + 8] = generateBrightVersion(palette[i])
    }
    return palette
}

// Duotone: two hues only, alternating at three lightness levels; structure
// comes entirely from lightness.
func generateDuotonePalette(_ dominantColors: [String], _ lightMode: Bool) -> [String] {
    let baseHue = extractDominantHue(dominantColors)
    let compHue = (baseHue + 180).truncatingRemainder(dividingBy: 360)

    var palette = Array(repeating: "", count: 16)
    if lightMode {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: 0.97, c: 0.008, h: baseHue))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: 0.20, c: 0.025, h: baseHue))
    } else {
        palette[0] = ColorMath.hex(fromOKLCH: OKLCH(l: 0.12, c: 0.018, h: baseHue))
        palette[7] = ColorMath.hex(fromOKLCH: OKLCH(l: 0.90, c: 0.020, h: baseHue))
    }

    let lightnessLevels: [Double] = [-0.10, -0.10, +0.04, +0.04, +0.14, +0.14]
    let hues: [Double] = [baseHue, compHue, baseHue, compHue, baseHue, compHue]
    let chroma = 0.09
    let lightnessBase = lightMode ? 0.50 : 0.62

    for i in 0..<6 {
        let l = clampF(lightnessBase + lightnessLevels[i], 0.30, 0.85)
        palette[i + 1] = ColorMath.hex(fromOKLCH: OKLCH(l: l, c: chroma, h: hues[i]))
    }

    finalizePalette(&palette)
    return palette
}

// MARK: Finalize and dispatch

// Slots 0, 7 and 1-6 must be set; 8, 9-14 and 15 are derived here, and AA
// contrast is enforced for the ANSI colours.
func finalizePalette(_ p: inout [String]) {
    p[8] = generateCommentColor(p[0])
    for i in 1...6 {
        p[i + 8] = generateBrightVersion(p[i])
    }
    p[15] = generateBrightVersion(p[7])

    for i in 1...6 {
        if ColorMath.contrastRatio(p[0], p[i]) < Extract.minContrastRatio {
            p[i] = boostContrastAgainstBg(p[i], p[0], Extract.minContrastRatio)
            p[i + 8] = generateBrightVersion(p[i])
        }
    }
}

func normalizeBrightness(_ palette: [String]) -> [String] {
    var palette = palette
    for i in 1...6 {
        if ColorMath.contrastRatio(palette[0], palette[i]) < Extract.minContrastRatio {
            palette[i] = boostContrastAgainstBg(palette[i], palette[0], Extract.minContrastRatio)
            palette[i + 8] = generateBrightVersion(palette[i])
        }
    }
    return palette
}

func normalizeCounts(_ counts: [Int]) -> [Double]? {
    let total = counts.reduce(0, +)
    if total == 0 { return nil }
    return counts.map { Double($0) / Double(total) }
}

// generatorName maps a generator the fixtures and the editor reach directly:
// `chromatic` and `monochrome` are Aether's two auto-routed generators, not
// entries of the 23-mode list.
func generatePaletteByMode(_ dominantColors: [String], _ weights: [Double]?, _ lightMode: Bool, _ mode: String) -> [String] {
    switch mode {
    case "magic":
        fail("magic is generated from an image; use palette magic or palette extract --mode magic")
    case "monochromatic":
        return generateMonochromaticPalette(dominantColors, lightMode)
    case "analogous":
        return generateAnalogousPalette(dominantColors, lightMode)
    case "complementary":
        return generateComplementaryPalette(dominantColors, lightMode)
    case "triadic":
        return generateTriadicPalette(dominantColors, lightMode)
    case "split-complementary":
        return generateSplitComplementaryPalette(dominantColors, lightMode)
    case "tetradic":
        return generateTetradicPalette(dominantColors, lightMode)
    case "pastel":
        return generatePastelPalette(dominantColors, lightMode)
    case "colorful":
        return generateColorfulPalette(dominantColors, lightMode)
    case "muted":
        return generateMutedPalette(dominantColors, lightMode)
    case "bright":
        return generateBrightPalette(dominantColors, lightMode)
    case "material":
        return generateMaterialPalette(dominantColors, lightMode)
    case "fire":
        return generateFirePalette(dominantColors, lightMode)
    case "ocean":
        return generateOceanPalette(dominantColors, lightMode)
    case "forest":
        return generateForestPalette(dominantColors, lightMode)
    case "earthtone":
        return generateEarthtonePalette(dominantColors, lightMode)
    case "neon":
        return generateNeonPalette(dominantColors, lightMode)
    case "sunset":
        return generateSunsetPalette(dominantColors, lightMode)
    case "vaporwave":
        return generateVaporwavePalette(dominantColors, lightMode)
    case "midnight":
        return generateMidnightPalette(dominantColors, lightMode)
    case "aurora":
        return generateAuroraPalette(dominantColors, lightMode)
    case "high-contrast":
        return generateHighContrastPalette(dominantColors, lightMode)
    case "duotone":
        return generateDuotonePalette(dominantColors, lightMode)
    case "chromatic":
        return generateChromaticPalette(dominantColors, weights, lightMode)
    case "monochrome":
        return generateMonochromePalette(dominantColors, lightMode)
    case "normal":
        if isMonochromeWeighted(dominantColors, weights) {
            return generateMonochromePalette(dominantColors, lightMode)
        }
        return generateChromaticPalette(dominantColors, weights, lightMode)
    default:
        fail("unknown extraction mode \"\(mode)\"")
    }
}

func extractionModeExists(_ mode: String) -> Bool {
    mode == "magic" || mode == "chromatic" || mode == "monochrome" || Modes.all.contains { $0.value == mode }
}

// Extraction results are cached under ~/.local/state/omacosy/studio/palettes,
// keyed by resolved path + mtime (milliseconds) + ladder + mode, so a repeat
// ask answers in tens of milliseconds. Versioned; bump when a generator's
// output changes meaningfully.
enum ExtractCache {
    // Bump when the cached palette's meaning changes. v2: a Magic palette's
    // slot 0 is the theme's background (OMACOSY_BG), not ANSI black.
    static let version = 2
    // The Magic roles are one six-pass image analysis. `magicUntouched` asks
    // for them on every new theme revision, so they get their own cache beside
    // the palette. Version them separately: the palette's output is stable
    // while the role contract can grow.
    static let rolesVersion = 1

    static var dir: String { "\(Wallpapers.stateDir)/studio/palettes" }

    static func key(path: String, light: Bool, mode: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date else { return nil }
        let millis = Int64((mtime.timeIntervalSince1970 * 1000).rounded())
        let seed = "\(path)-\(millis)-\(light ? "light" : "dark")"
        let digest = Insecure.MD5.hash(data: Data(seed.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return "\(digest)_\(mode)_v\(version)"
    }

    static func rolesKey(path: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date else { return nil }
        let millis = Int64((mtime.timeIntervalSince1970 * 1000).rounded())
        let seed = "\(path)-\(millis)-magic-roles"
        let digest = Insecure.MD5.hash(data: Data(seed.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return "\(digest)_magic-roles_v\(rolesVersion)"
    }

    static func load(_ key: String) -> [String]? {
        guard let data = FileManager.default.contents(atPath: "\(dir)/\(key).json"),
              let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              JSONField.int(top["version"]) == version,
              let colors = top["palette"] as? [String], colors.count == 16,
              colors.allSatisfy({ $0.hasPrefix("#") && $0.count == 7 })
        else { return nil }
        return colors
    }

    static func save(_ key: String, _ palette: [String]) {
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let object: [String: Any] = ["version": version, "saved": isoNow(), "palette": palette]
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: "\(dir)/\(key).json"), options: .atomic)
        } catch {
            warn("could not write the palette cache: \(error.localizedDescription)")
        }
    }

    static func loadRoles(_ key: String) -> MagicRoles? {
        guard let data = FileManager.default.contents(atPath: "\(dir)/\(key).json"),
              let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              JSONField.int(top["version"]) == rolesVersion,
              let bar = top["bar"] as? String, let pill = top["pill"] as? String,
              let muted = top["muted"] as? String, let label = top["label"] as? String,
              let accent = top["accent"] as? String, let ring = top["ring"] as? String,
              let surface = top["surface"] as? String
        else { return nil }
        return MagicRoles(bar: DerivePort.RGB(hex: bar),
                          pill: DerivePort.RGB(hex: pill),
                          muted: DerivePort.RGB(hex: muted),
                          label: DerivePort.RGB(hex: label),
                          accent: DerivePort.RGB(hex: accent),
                          ring: DerivePort.RGB(hex: ring),
                          surface: DerivePort.RGB(hex: surface),
                          isLight: top["isLight"] as? Bool ?? false,
                          isLowChroma: top["isLowChroma"] as? Bool ?? false)
    }

    static func saveRoles(_ key: String, _ roles: MagicRoles) {
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let object: [String: Any] = [
                "version": rolesVersion, "saved": isoNow(),
                "bar": roles.bar.hex, "pill": roles.pill.hex, "muted": roles.muted.hex,
                "label": roles.label.hex, "accent": roles.accent.hex,
                "ring": roles.ring.hex, "surface": roles.surface.hex,
                "isLight": roles.isLight, "isLowChroma": roles.isLowChroma,
            ]
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: "\(dir)/\(key).json"), options: .atomic)
        } catch {
            warn("could not write the magic-roles cache: \(error.localizedDescription)")
        }
    }

    // The edition's own media is a byte-for-byte copy of the source, so the
    // analysis is identical. Copying its two cache entries means a freshly
    // saved theme applies without re-reading the picture.
    static func copyCaches(fromPath source: String, toPath dest: String) {
        guard source != dest else { return }
        let fm = FileManager.default
        func copy(_ sourceKey: String?, _ destKey: String?) {
            guard let sourceKey, let destKey,
                  sourceKey != destKey else { return }
            let from = "\(dir)/\(sourceKey).json", to = "\(dir)/\(destKey).json"
            guard fm.fileExists(atPath: from), !fm.fileExists(atPath: to) else { return }
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? fm.copyItem(atPath: from, toPath: to)
        }
        copy(key(path: source, light: false, mode: "magic"),
             key(path: dest, light: false, mode: "magic"))
        copy(rolesKey(path: source), rolesKey(path: dest))
    }
}

func extractColors(url: URL, light: Bool, mode: String, useCache: Bool = true,
                   canonicalOrder: Bool = false) throws -> [String] {
    if mode == "magic" { return try magicPalette(url: url, useCache: useCache) }

    var cacheKey: String? = nil
    if useCache && !canonicalOrder,
       let key = ExtractCache.key(path: url.path, light: light, mode: mode) {
        if let cached = ExtractCache.load(key) { return cached }
        cacheKey = key
    }

    var dominant = try extractDominantColors(url: url, count: Extract.dominantColorsToExtract)
    if dominant.colors.count < 8 {
        throw ThemeError(message: "not enough colors extracted from image")
    }
    // Median-cut ties have no inherent order (Aether's final sort is
    // unstable); --canonical fixes them to count-desc, hex-asc so recorded
    // corpus palettes compare byte for byte. Test support only.
    if canonicalOrder {
        let pairs = zip(dominant.colors, dominant.counts).sorted {
            $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0
        }
        dominant = (pairs.map { $0.0 }, pairs.map { $0.1 })
    }
    let weights = normalizeCounts(dominant.counts)
    let palette = normalizeBrightness(generatePaletteByMode(dominant.colors, weights, light, mode))

    if let cacheKey { ExtractCache.save(cacheKey, palette) }
    return palette
}

// Every mode's strip for the editor's Method picker, from ONE image sample.
// Calling `palette extract` per mode decodes the picture and repeats the
// median cut each time, so a cold 23-row picker was 23 full extractions and
// could still be running when the dropdown opened. One dominant list feeds
// all 23 Aether generators here; each palette is the same value the
// per-mode command produces, and every mode that was not cached is saved so
// later single-mode asks stay fast.
func extractModePalettes(url: URL, light: Bool, useCache: Bool = true) throws -> [(mode: String, colors: [String])] {
    var dominant: (colors: [String], counts: [Int])?
    var result: [(String, [String])] = []

    // Decode and median-cut once, on the first mode that is not cached.
    func sharedDominant() throws -> (colors: [String], counts: [Int]) {
        if let dominant { return dominant }
        let extracted = try extractDominantColors(url: url, count: Extract.dominantColorsToExtract)
        guard extracted.colors.count >= 8 else {
            throw ThemeError(message: "not enough colors extracted from image")
        }
        dominant = extracted
        return extracted
    }

    for mode in Modes.all.map({ $0.value }) {
        let cacheKey = useCache ? ExtractCache.key(path: url.path, light: light, mode: mode) : nil
        if let cacheKey, let cached = ExtractCache.load(cacheKey) {
            result.append((mode, cached))
            continue
        }
        let shared = try sharedDominant()
        let palette = normalizeBrightness(
            generatePaletteByMode(shared.colors, normalizeCounts(shared.counts), light, mode))
        if let cacheKey { ExtractCache.save(cacheKey, palette) }
        result.append((mode, palette))
    }
    return result
}

// MARK: - Magic: the Omacosy bridge (Phase 2b)

// Ported verbatim from helper/derive.swift — the engine that paints the bar,
// the auto-theme and the focus ring. Magic must reproduce, byte for byte,
// the colours omacosy-derive writes for the same image, so this is a
// deliberate copy: a one-file helper cannot be imported, and the harness
// diffs the copy against the original across the 30-image corpus. The
// comments and the reasoning live in derive.swift; only the code is here.
enum DerivePort {
    // derive.swift's RGB: 0...1 components, quantised to 8 bits by q8().
    struct RGB {
        var r: Double, g: Double, b: Double

        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

        init(hex: String) {
            let v = ColorMath.hexUInt32(hex) ?? 0
            self.init(r: Double((v >> 16) & 0xff) / 255,
                      g: Double((v >> 8) & 0xff) / 255,
                      b: Double(v & 0xff) / 255)
        }

        var lum: Double { 0.299 * r + 0.587 * g + 0.114 * b }

        var hex: String {
            func q(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
            return String(format: "%02x%02x%02x", q(r), q(g), q(b))
        }
    }

    // Fixed so the output is reproducible on any display, exactly as
    // derive.swift fixes it.
    static let frameW: Double = 1440
    static let frameH: Double = 900
    static let barHeight: Double = 34
    static let menuBarSaturation = 1.3
    static let menuBarDarken = 0.923

    static let white = RGB(r: 1, g: 1, b: 1)
    static let black = RGB(r: 0, g: 0, b: 0)

    static func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

    static func toHSV(_ c: RGB) -> (h: Double, s: Double, v: Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = (c.g - c.b) / d }
            else if mx == c.g { h = 2 + (c.b - c.r) / d }
            else { h = 4 + (c.r - c.g) / d }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    static func fromHSV(_ h: Double, _ s: Double, _ v: Double) -> RGB {
        let hh = h.truncatingRemainder(dividingBy: 360) < 0
            ? h.truncatingRemainder(dividingBy: 360) + 360
            : h.truncatingRemainder(dividingBy: 360)
        let S = clamp01(s), V = clamp01(v)
        if S == 0 { return RGB(r: V, g: V, b: V) }
        let i = Int(hh / 60) % 6
        let f = hh / 60 - Double(Int(hh / 60))
        let p = V * (1 - S), q = V * (1 - S * f), t = V * (1 - S * (1 - f))
        switch i {
        case 0: return RGB(r: V, g: t, b: p)
        case 1: return RGB(r: q, g: V, b: p)
        case 2: return RGB(r: p, g: V, b: t)
        case 3: return RGB(r: p, g: q, b: V)
        case 4: return RGB(r: t, g: p, b: V)
        default: return RGB(r: V, g: p, b: q)
        }
    }

    static func blend(_ c: RGB, toward t: RGB, _ k: Double) -> RGB {
        RGB(r: c.r * (1 - k) + t.r * k,
            g: c.g * (1 - k) + t.g * k,
            b: c.b * (1 - k) + t.b * k)
    }

    // Snap to the 8 bits per channel that actually get written; the contrast
    // loops compare quantised values.
    static func q8(_ c: RGB) -> RGB {
        func q(_ v: Double) -> Double { (clamp01(v) * 255).rounded() / 255 }
        return RGB(r: q(c.r), g: q(c.g), b: q(c.b))
    }

    // MARK: image analysis

    // The mean of the band the bar covers, in the centred fill-crop for
    // 1440x900. baseColour is this mean through the fitted menu-bar transform.
    static func fillCropMean(of url: URL) -> RGB? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        guard bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { return nil }

        let sx = frameW / Double(bitmap.pixelsWide)
        let sy = frameH / Double(bitmap.pixelsHigh)
        let scale = max(sx, sy)
        let band = max(1, Int(barHeight / scale))
        let visibleW = Int(frameW / scale)
        let x0 = max(0, (bitmap.pixelsWide - visibleW) / 2)

        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        for x in stride(from: x0, to: min(x0 + visibleW, bitmap.pixelsWide),
                        by: max(1, visibleW / 64)) {
            for y in stride(from: 0, to: band, by: max(1, band / 4)) {
                // usingColorSpace(.sRGB) is NOT optional: an embedded profile
                // read raw lands up to 22/255 away.
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
                else { continue }
                r += Double(c.redComponent)
                g += Double(c.greenComponent)
                b += Double(c.blueComponent)
                n += 1
            }
        }
        guard n > 0 else { return nil }
        return RGB(r: r / n, g: g / n, b: b / n)
    }

    static func baseColour(of url: URL) -> RGB? {
        guard let mean = fillCropMean(of: url) else { return nil }
        let luma = 0.299 * mean.r + 0.587 * mean.g + 0.114 * mean.b
        func menuBarLike(_ v: Double) -> Double {
            clamp01((luma + menuBarSaturation * (v - luma)) * menuBarDarken)
        }
        return RGB(r: menuBarLike(mean.r), g: menuBarLike(mean.g), b: menuBarLike(mean.b))
    }

    static func bitmap(of url: URL) -> NSBitmapImageRep? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let bm = NSBitmapImageRep(cgImage: cg)
        guard bm.pixelsWide > 0, bm.pixelsHigh > 0 else { return nil }
        return bm
    }

    // The wallpaper behind the bar in 8 slices across the screen, raw pixels.
    static func stripSlices(of url: URL) -> [RGB] {
        guard let bm = bitmap(of: url) else { return [] }
        let scale = max(frameW / Double(bm.pixelsWide), frameH / Double(bm.pixelsHigh))
        let band = max(1, Int(barHeight / scale)), visW = Int(frameW / scale)
        let x0 = max(0, (bm.pixelsWide - visW) / 2)
        var out: [RGB] = []
        for i in 0..<8 {
            let xs = x0 + i * visW / 8, xe = min(bm.pixelsWide, x0 + (i + 1) * visW / 8)
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for x in stride(from: xs, to: xe, by: max(1, (xe - xs) / 32)) {
                for y in stride(from: 0, to: band, by: max(1, band / 6)) {
                    guard let c = bm.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    r += Double(c.redComponent); g += Double(c.greenComponent); b += Double(c.blueComponent); n += 1
                }
            }
            if n > 0 { out.append(RGB(r: r / n, g: g / n, b: b / n)) }
        }
        return out
    }

    // The 90th percentile of OKLCH chroma over the picture: how colourful it
    // is, where HSV saturation misleads.
    static func pictureChroma(of url: URL) -> Double? {
        guard let bm = bitmap(of: url) else { return nil }
        var cs: [Double] = []
        for x in stride(from: 0, to: bm.pixelsWide, by: max(1, bm.pixelsWide / 150)) {
            for y in stride(from: 0, to: bm.pixelsHigh, by: max(1, bm.pixelsHigh / 150)) {
                guard let c = bm.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                cs.append(toOKLCH(RGB(r: Double(c.redComponent), g: Double(c.greenComponent),
                                      b: Double(c.blueComponent))).C)
            }
        }
        guard !cs.isEmpty else { return nil }
        cs.sort()
        return cs[Int(Double(cs.count - 1) * 0.9)]
    }

    // The picture's warm light: OKLCH hue 40-120 with chroma >= 0.03,
    // circular mean weighted by chroma.
    static func warmToneColour(of url: URL) -> (hue: Double, share: Double)? {
        guard let bm = bitmap(of: url) else { return nil }
        var hx = 0.0, hy = 0.0, n = 0.0, all = 0.0
        for x in stride(from: 0, to: bm.pixelsWide, by: max(1, bm.pixelsWide / 200)) {
            for y in stride(from: 0, to: bm.pixelsHigh, by: max(1, bm.pixelsHigh / 200)) {
                guard let c = bm.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let o = toOKLCH(RGB(r: Double(c.redComponent), g: Double(c.greenComponent),
                                    b: Double(c.blueComponent)))
                all += 1
                guard o.h >= 40, o.h <= 120, o.C >= 0.03 else { continue }
                let a = o.h * .pi / 180
                hx += cos(a) * o.C; hy += sin(a) * o.C; n += 1
            }
        }
        guard all > 0, n / all >= 0.001 else { return nil }
        var h = atan2(hy, hx) * 180 / .pi
        if h < 0 { h += 360 }
        return (h, n / all)
    }

    // The hue the picture READS as, weighted by saturation x value cubed and
    // smoothed over 36 buckets; nil for a greyscale photograph.
    static func pictureColour(of url: URL) -> (hue: Double, sat: Double, share: Double)? {
        guard let bm = bitmap(of: url) else { return nil }
        let sx = max(1, bm.pixelsWide / 200), sy = max(1, bm.pixelsHigh / 200)

        var samples: [(h: Double, s: Double, v: Double)] = []
        samples.reserveCapacity(40000)
        for x in stride(from: 0, to: bm.pixelsWide, by: sx) {
            for y in stride(from: 0, to: bm.pixelsHigh, by: sy) {
                guard let c = bm.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let t = toHSV(RGB(r: Double(c.redComponent), g: Double(c.greenComponent),
                                  b: Double(c.blueComponent)))
                if t.v >= 0.10 { samples.append((t.h, t.s, t.v)) }
            }
        }
        guard samples.count > 20 else { return nil }

        let scores = samples.map { $0.s * $0.v }.sorted()
        let cut = max(0.12, scores[Int(0.90 * Double(scores.count - 1))])
        guard samples.filter({ $0.s * $0.v >= cut && $0.s >= 0.18 }).count > 5 else { return nil }

        var bucket = [Double](repeating: 0, count: 36)
        var bs = [Double](repeating: 0, count: 36)
        for t in samples where t.s >= 0.10 {
            let w = t.s * t.v * t.v * t.v
            let i = min(35, Int(t.h / 10))
            bucket[i] += w
            bs[i] += t.s * w
        }

        var smooth = [Double](repeating: 0, count: 36)
        for i in 0..<36 { for d in -2...2 { smooth[i] += bucket[(i + d + 36) % 36] } }
        guard let best = smooth.indices.max(by: { smooth[$0] < smooth[$1] }), smooth[best] > 0
        else { return nil }

        var wsum = 0.0, hx = 0.0, hy = 0.0, ss = 0.0
        for d in -2...2 {
            let i = (best + d + 36) % 36
            let w = bucket[i]; guard w > 0 else { continue }
            let ang = (Double(i) * 10 + 5) * .pi / 180
            hx += cos(ang) * w; hy += sin(ang) * w; ss += bs[i]; wsum += w
        }
        guard wsum > 0 else { return nil }
        var h = atan2(hy, hx) * 180 / .pi
        if h < 0 { h += 360 }
        let totalWeight = bucket.reduce(0, +)
        return (h, min(1.0, ss / wsum), totalWeight > 0 ? smooth[best] / totalWeight : 0)
    }

    // The hue the picture has in its shadows, for a pill below the bar.
    static func darkToneColour(of url: URL) -> (hue: Double, sat: Double)? {
        guard let bm = bitmap(of: url) else { return nil }
        let sx = max(1, bm.pixelsWide / 200), sy = max(1, bm.pixelsHigh / 200)
        var hx = 0.0, hy = 0.0, w = 0.0, ss = 0.0, n = 0.0, all = 0.0
        for x in stride(from: 0, to: bm.pixelsWide, by: sx) {
            for y in stride(from: 0, to: bm.pixelsHigh, by: sy) {
                guard let c = bm.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let t = toHSV(RGB(r: Double(c.redComponent), g: Double(c.greenComponent),
                                  b: Double(c.blueComponent)))
                all += 1
                guard t.v >= 0.12, t.v <= 0.50, t.s >= 0.20 else { continue }
                let a = t.h * .pi / 180
                let k = t.s * (0.55 - t.v)
                hx += cos(a) * k; hy += sin(a) * k; w += k; ss += t.s; n += 1
            }
        }
        guard n >= 0.05 * all, w > 0 else { return nil }
        var h = atan2(hy, hx) * 180 / .pi
        if h < 0 { h += 360 }
        return (h, ss / n)
    }

    // MARK: OKLCH and contrast

    static func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    static func gam(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    static func toOKLCH(_ c: RGB) -> (L: Double, C: Double, h: Double) {
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var h = atan2(B, A) * 180 / .pi; if h < 0 { h += 360 }
        return (L, (A * A + B * B).squareRoot(), h)
    }

    // nil when the colour is outside sRGB
    static func fromOKLCH(_ L: Double, _ C: Double, _ h: Double) -> RGB? {
        let A = C * cos(h * .pi / 180), B = C * sin(h * .pi / 180)
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        let e = 0.0001
        guard r >= -e, r <= 1 + e, g >= -e, g <= 1 + e, b >= -e, b <= 1 + e else { return nil }
        return RGB(r: gam(clamp01(r)), g: gam(clamp01(g)), b: gam(clamp01(b)))
    }

    // A colour at this lightness and hue; chroma drops until it fits sRGB.
    static func oklchFit(_ L: Double, _ C: Double, _ h: Double) -> RGB? {
        var cc = C
        while cc >= 0 { if let x = fromOKLCH(L, cc, h) { return x }; cc -= 0.005 }
        return nil
    }

    static func relLum(_ c: RGB) -> Double {
        let q = q8(c)
        return 0.2126 * lin(q.r) + 0.7152 * lin(q.g) + 0.0722 * lin(q.b)
    }

    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let x = relLum(a), y = relLum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func legible(_ c: RGB, against refs: [RGB], ratio: Double) -> RGB {
        func worst(_ x: RGB) -> Double { refs.map { contrast(x, $0) }.min() ?? 99 }
        if worst(c) >= ratio { return c }
        let o = toOKLCH(c)
        var best = c, bestScore = worst(c)
        for dir in [1.0, -1.0] {
            var L = o.L
            while L > 0.0 && L < 1.0 {
                L += 0.005 * dir
                guard let x = oklchFit(L, o.C, o.h) else { continue }
                let w = worst(x)
                if w >= ratio {
                    if bestScore < ratio || abs(L - o.L) < abs(toOKLCH(best).L - o.L) { best = x; bestScore = w }
                    break
                }
                if bestScore < ratio && w > bestScore { best = x; bestScore = w }
            }
        }
        return best
    }

    static func brighten(_ c: RGB, from ref: RGB, need: Double) -> RGB {
        let lr = q8(ref).lum
        if lr + need > 0.85 { return separate(c, from: ref, need: need) }
        if q8(c).lum >= lr + need { return c }
        for step in 1...50 {
            let cand = blend(c, toward: white, 0.02 * Double(step))
            if q8(cand).lum >= lr + need { return cand }
        }
        return separate(c, from: ref, need: need)
    }

    // MARK: the floors

    static func separate(_ c: RGB, from ref: RGB, need: Double) -> RGB {
        let lr = q8(ref).lum
        if abs(q8(c).lum - lr) >= need { return c }
        let target = (1 - lr) >= lr ? white : black
        for step in 1...50 {
            let cand = blend(c, toward: target, 0.02 * Double(step))
            if abs(q8(cand).lum - lr) >= need { return cand }
        }
        return target
    }

    static func towardLum(_ c: RGB, _ wanted: Double) -> RGB {
        let target = wanted > q8(c).lum ? white : black
        var best = c
        for step in 0...50 {
            let cand = blend(c, toward: target, 0.02 * Double(step))
            if abs(q8(cand).lum - wanted) < abs(q8(best).lum - wanted) { best = cand }
        }
        return best
    }

    static func clearOf(_ c: RGB, bar: RGB, pill: RGB, preferUp: Bool) -> RGB {
        let lb = q8(bar).lum, lp = q8(pill).lum
        let lo = min(lb - 0.28, lp - 0.20)
        let hi = max(lb + 0.28, lp + 0.20)
        let lc = q8(c).lum
        if lc <= lo || lc >= hi { return c }
        let downOK = lo >= 0.0, upOK = hi <= 1.0
        let goUp: Bool
        if upOK && downOK { goUp = preferUp }
        else if upOK { goUp = true }
        else if downOK { goUp = false }
        else { goUp = (1.0 - lc) >= lc }
        let target = goUp ? white : black
        let wanted = goUp ? hi : lo
        for step in 1...50 {
            let cand = blend(c, toward: target, 0.02 * Double(step))
            let l = q8(cand).lum
            if goUp ? (l >= wanted) : (l <= wanted) { return cand }
        }
        return target
    }

    // MARK: the role engine

    struct Palette {
        var bar: RGB, pill: RGB, muted: RGB, label: RGB, accent: RGB, ring: RGB
        var surface: RGB
        var isLight: Bool, isLowChroma: Bool
        var hue: Double, sat: Double, val: Double
    }

    static func derive(_ base: RGB, picture: (hue: Double, sat: Double, share: Double)?,
                       darkTone: (hue: Double, sat: Double)?, strip: [RGB], chroma: Double?,
                       warm: (hue: Double, share: Double)?) -> Palette {
        let (baseH, baseS, V) = toHSV(base)
        let H = picture?.hue ?? 0
        let S = picture?.sat ?? 0
        let low = picture == nil

        var pillH = baseH, pillS = baseS
        if let p = picture, p.share >= 0.65 {
            let gap = min(abs(p.hue - baseH), 360 - abs(p.hue - baseH))
            if gap <= 90 { pillH = p.hue; pillS = max(baseS, p.sat * 0.7) }
        }

        var accentH = baseH, accentS = baseS
        if let p = picture, p.share >= 0.50 { accentH = p.hue; accentS = max(baseS, p.sat) }
        let light = base.lum > 0.45

        let greenish = accentH >= 70 && accentH <= 150
        let tame = greenish ? min(1.0, max(0.35, accentS * 1.5)) : 1.0

        var pill: RGB, muted: RGB, label: RGB, accent: RGB
        var shiftedRing: RGB? = nil
        if light {
            pill   = fromHSV(pillH, pillS * 0.75, V * 0.80)
            muted  = fromHSV(pillH, min(pillS, 0.30), V * 0.42)
            label  = fromHSV(pillH, min(pillS, 0.38), V * 0.16)
            accent = low ? fromHSV(0, 0, 0.06)
                         : fromHSV(accentH, min(tame, min(0.92, max(0.35, accentS * 2.4))), 0.92)
        } else {
            pill   = fromHSV(pillH, pillS * 0.85, max(V + 0.11, 0.20))
            muted  = fromHSV(pillH, min(pillS, 0.22), 0.48)
            label  = fromHSV(pillH, min(pillS, 0.18), 0.92)
            accent = low ? fromHSV(0, 0, 0.99)
                         : fromHSV(accentH, min(tame, min(0.95, max(0.35, accentS * 2.4))), 0.92)
        }

        pill   = separate(pill,   from: base, need: 0.085)
        label  = separate(label,  from: pill, need: 0.50)
        let brokenLabel = q8(label).lum < q8(pill).lum
        if !light {
            let want = (!brokenLabel && q8(base).lum - 0.085 < 0.10)
                ? q8(pill).lum
                : min(q8(base).lum - 0.085, 0.20)
            let dh = darkTone?.hue ?? baseH
            let ds = darkTone.map { min($0.sat, 0.55) } ?? baseS * 0.45
            pill  = towardLum(fromHSV(dh, ds, V), want)
            label = separate(fromHSV(dh, min(ds, 0.18), 0.92), from: pill, need: 0.50)
            muted = fromHSV(dh, min(ds, 0.22), 0.48)
            if darkTone != nil {
                let dark = fromHSV(dh, max(ds, 0.5), 0.35)
                let hb = toOKLCH(base).h, hd = toOKLCH(dark).h
                var gap = hd - hb
                if gap > 180 { gap -= 360 }; if gap < -180 { gap += 360 }
                if abs(gap) <= 45 {
                    let step = max(-30, min(30, gap))
                    let h = (hd + step + 360).truncatingRemainder(dividingBy: 360)
                    accent = oklchFit(0.78, 0.14, h) ?? dark
                    shiftedRing = oklchFit(0.72, 0.18, h) ?? dark
                }
            }
        }
        if light {
            if contrast(pill, base) < 1.7 {
                let o = toOKLCH(pill)
                var L = o.L
                while L > 0.0 {
                    L -= 0.005
                    if let x = oklchFit(L, o.C, o.h), contrast(x, base) >= 1.7 { pill = x; break }
                }
            }
        } else {
            let behind = strip.isEmpty ? [base] : strip
            let skip = behind.count >= 8 ? 2 : 0
            func worstVs(_ x: RGB) -> Double { behind.map { contrast(x, $0) }.sorted()[skip] }
            let darkest = behind.map(relLum).sorted()[skip]
            let o = toOKLCH(pill)
            var cands: [(L: Double, x: RGB)] = []
            var L = 0.10
            while L <= 0.95 {
                if let x = oklchFit(L, o.C, o.h), relLum(x) >= 0.012 { cands.append((L, x)) }
                L += 0.005
            }
            func nearest(_ ok: (RGB) -> Bool) -> RGB? {
                cands.filter { ok($0.x) }.min { abs($0.L - o.L) < abs($1.L - o.L) }?.x
            }
            if worstVs(pill) < 1.7 || relLum(pill) >= darkest {
                if let x = nearest({ relLum($0) < darkest && worstVs($0) >= 1.7 }) { pill = x }
                else if let x = nearest({ relLum($0) < darkest && worstVs($0) >= 1.5 }) { pill = x }
                else if relLum(pill) >= darkest {
                    let lighter = cands.filter { relLum($0.x) >= darkest && worstVs($0.x) >= 1.3 }
                    if let x = lighter.min(by: { $0.L < $1.L })?.x { pill = x }
                } else if worstVs(pill) < 1.3, let x = nearest({ worstVs($0) >= 1.3 }) { pill = x }
            }
        }

        let accHSV = toHSV(accent)
        if !light && V < 0.30 && baseH >= 140 && baseH <= 185 && accHSV.h >= 140 && accHSV.h <= 180 {
            let ha = toOKLCH(accent).h
            let h = ha + (160 - ha) * 0.5
            accent = oklchFit(0.70, 0.10, h) ?? accent
            shiftedRing = oklchFit(0.68, 0.11, h) ?? shiftedRing
            let lo = toOKLCH(label)
            label = oklchFit(lo.L, 0.04, warm?.hue ?? lo.h) ?? label
            let mo = toOKLCH(muted)
            muted = oklchFit(mo.L, min(mo.C, 0.04), mo.h) ?? muted
            let behindL = (strip.isEmpty ? [base] : strip).map { toOKLCH($0).L }.sorted()
            let shadow = darkTone.map { fromHSV($0.hue, max(min($0.sat, 0.55), 0.5), 0.35) } ?? base
            let hs = toOKLCH(shadow).h
            let pillC = min(0.05, max(0.02, 0.3 * (chroma ?? 0.1)))
            pill = oklchFit(behindL[behindL.count / 2], pillC, hs + (160 - hs) * 0.5) ?? pill
        }
        accent = clearOf(accent, bar: base, pill: pill, preferUp: !light)
        if !light {
            let lo = toOKLCH(label)
            let c = min(0.055, 0.6 * toOKLCH(accent).C)
            label = oklchFit(0.85, max(c, lo.C), lo.h) ?? label
        }
        muted = towardLum(muted, (q8(pill).lum + q8(label).lum) / 2)
        label = legible(label, against: [pill], ratio: 4.5)

        var greyCap: Double? = nil
        if let pc = chroma, pc < 0.07 {
            let cap = max(0.05, 2.5 * pc)
            greyCap = cap
            let o = toOKLCH(accent)
            if o.C > cap { accent = oklchFit(o.L, cap, o.h) ?? accent }
        }

        var surface = base
        do {
            let o = toOKLCH(pill)
            let prefer = light ? toOKLCH(base).L : max(0.12, o.L - 0.12)
            let C = min(o.C, 0.06)
            func at(_ L: Double) -> RGB? { oklchFit(L, C, o.h) }
            func score(_ x: RGB) -> Double {
                min(contrast(label, x) / 7.0, contrast(muted, x) / 4.5, contrast(accent, x) / 3.0)
            }
            var pick: RGB? = nil, pickDist = 9.0, best: RGB? = nil, bestScore = 0.0
            var L = 0.04
            while L <= 0.98 {
                if let x = at(L) {
                    let sc = score(x)
                    if sc >= 1 && abs(L - prefer) < pickDist { pick = x; pickDist = abs(L - prefer) }
                    if sc > bestScore { best = x; bestScore = sc }
                }
                L += 0.01
            }
            surface = pick ?? best ?? base
            if pick == nil {
                label  = legible(label,  against: [pill, surface], ratio: 4.5)
                muted  = legible(muted,  against: [surface], ratio: 4.5)
                accent = legible(accent, against: [pill, surface], ratio: 3.0)
            }
        }
        accent = legible(accent, against: [surface, pill], ratio: 3.0)

        var ring = accent
        if !low {
            let ringS = min(max(0.45, tame), min(0.95, max(0.45, accentS * 1.20)))
            ring = shiftedRing ?? fromHSV(accentH, ringS, light ? 0.86 : 0.94)
            ring = brighten(ring, from: base, need: 0.10)
        }

        if let cap = greyCap {
            let o = toOKLCH(ring)
            if o.C > cap + 0.02 { ring = oklchFit(o.L, cap + 0.02, o.h) ?? ring }
        }

        let rh = toHSV(ring)
        if rh.h >= 35 && rh.h <= 70 && rh.s > 0.65 { ring = fromHSV(rh.h, 0.65, rh.v) }

        return Palette(bar: base, pill: pill, muted: muted, label: label, accent: accent, ring: ring,
                       surface: surface,
                       isLight: light, isLowChroma: low, hue: H, sat: S, val: V)
    }
}

// The terminal formula of helper/term-palette.swift (the computed branch):
// the 16 OMACOSY_P values from the bar roles. Ported verbatim so Magic and
// the auto-theme pipeline open on the same colours.
enum TermFormula {
    struct C {
        var r: Double, g: Double, b: Double

        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

        init(hex: String) {
            let v = ColorMath.hexUInt32(hex) ?? 0
            self.init(r: Double((v >> 16) & 0xff) / 255,
                      g: Double((v >> 8) & 0xff) / 255,
                      b: Double(v & 0xff) / 255)
        }

        var hex: String { String(format: "#%02x%02x%02x", q(r), q(g), q(b)) }
        func q(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    }

    static func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    static func gam(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    static func toOK(_ c: C) -> (L: Double, C: Double, h: Double) {
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var h = atan2(B, A) * 180 / .pi; if h < 0 { h += 360 }
        return (L, sqrt(A * A + B * B), h)
    }

    static func fromOK(_ L: Double, _ ch: Double, _ h: Double) -> C? {
        let A = ch * cos(h * .pi / 180), B = ch * sin(h * .pi / 180)
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        let e = 0.001
        guard r >= -e, r <= 1 + e, g >= -e, g <= 1 + e, b >= -e, b <= 1 + e else { return nil }
        return C(r: gam(min(1, max(0, r))), g: gam(min(1, max(0, g))), b: gam(min(1, max(0, b))))
    }

    static func fit(_ L: Double, _ ch: Double, _ h: Double) -> C {
        var c = ch
        while c > 0 { if let x = fromOK(L, c, h) { return x }; c -= 0.005 }
        return fromOK(L, 0, h) ?? C(r: 0, g: 0, b: 0)
    }

    static func relLum(_ c: C) -> Double { 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) }

    static func contrast(_ a: C, _ b: C) -> Double {
        let x = relLum(a), y = relLum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func legible(_ c: C, on bg: C, ratio: Double) -> C {
        if contrast(c, bg) >= ratio { return c }
        let o = toOK(c), up = relLum(bg) < 0.2
        var L = o.L
        while L > 0.02 && L < 0.99 {
            L += up ? 0.01 : -0.01
            let x = fit(L, o.C, o.h)
            if contrast(x, bg) >= ratio { return x }
        }
        return up ? C(r: 1, g: 1, b: 1) : C(r: 0, g: 0, b: 0)
    }

    // term-palette.swift lines 138-193. Only accent, surface and label feed
    // the 16 values; pill and muted are roles of the env, not of P0..P15.
    static func palette(accent accentHex: String, surface: String, label: String) -> [String] {
        var accent = C(hex: accentHex)
        let lab = C(hex: label)
        let bg = C(hex: terminalBackground(surface: surface, label: label))

        let dark = relLum(lab) > 0.4
        accent = legible(accent, on: bg, ratio: 4.5)

        let aOK = toOK(accent)
        let base: [Double] = [29, 142, 95, 258, 328, 210]
        func harmonised(_ h: Double) -> Double {
            var d = aOK.h - h
            if d > 180 { d -= 360 }; if d < -180 { d += 360 }
            return h + max(-15, min(15, d))
        }
        let chroma = max(0.09, min(0.16, aOK.C * 1.2))
        let normalL = dark ? 0.68 : 0.52, brightL = dark ? 0.80 : 0.62
        let bgL = toOK(bg).L, bgC = min(toOK(bg).C, 0.03), bgH = toOK(bg).h

        var ansi: [String] = []
        ansi.append(fit(bgL + (dark ? 0.10 : -0.10), bgC, bgH).hex)
        for h in base { ansi.append(legible(fit(normalL, chroma, harmonised(h)), on: bg, ratio: 4.5).hex) }
        ansi.append(legible(lab, on: bg, ratio: 7).hex)
        ansi.append(legible(fit(bgL + (dark ? 0.26 : -0.26), bgC, bgH), on: bg, ratio: 3.5).hex)
        for h in base { ansi.append(legible(fit(brightL, chroma, harmonised(h)), on: bg, ratio: 4.5).hex) }
        ansi.append(legible(lab, on: bg, ratio: 10).hex)
        return ansi
    }

    // The background a Magic theme's terminal actually draws on
    // (omacosy-term-palette's OMACOSY_BG): the theme's surface pushed away
    // from its text until it reads at 8:1, the same rule term-palette.swift
    // applies. A deep surface does not move.
    static func terminalBackground(surface: String, label: String) -> String {
        var bg = C(hex: surface)
        let lab = C(hex: label)
        let dark = relLum(lab) > 0.4
        if contrast(lab, bg) < 8 {
            let o = toOK(bg)
            var L = o.L
            while L > 0.03 && L < 0.99 {
                L += dark ? -0.01 : 0.01
                let x = fit(L, min(o.C, 0.05), o.h)
                if contrast(lab, x) >= 8 { bg = x; break }
                bg = x
            }
        }
        return bg.hex
    }

    // A Magic theme's 16 colours with slot 0 set to the background it really
    // draws on. `palette` returns term-palette's ANSI set, whose slot 0 is
    // ANSI black (the background lightened 0.10) — a colour to write text
    // with, not a pane to paint. Every Aether palette keeps the background in
    // slot 0, and the Theme Studio reads slot 0 as the background; without
    // this swap a Magic pane came out one rung too light over the wallpaper.
    static func themePalette(accent accentHex: String, surface: String, label: String) -> [String] {
        var colors = palette(accent: accentHex, surface: surface, label: label)
        if colors.count == 16 {
            colors[0] = terminalBackground(surface: surface, label: label)
        }
        return colors
    }
}

// The bar roles of the auto-theme pipeline for one image: bar, pill, muted,
// label, accent, ring and the solid surface, all lowercase hex.
struct MagicRoles {
    var bar: DerivePort.RGB
    var pill: DerivePort.RGB
    var muted: DerivePort.RGB
    var label: DerivePort.RGB
    var accent: DerivePort.RGB
    var ring: DerivePort.RGB
    var surface: DerivePort.RGB
    var isLight: Bool
    var isLowChroma: Bool

    var ladder: String { isLight ? "light" : "dark" }
}

func magicRoles(url: URL, useCache: Bool = true) throws -> MagicRoles {
    let cacheKey = useCache ? ExtractCache.rolesKey(path: url.path) : nil
    if let cacheKey, let cached = ExtractCache.loadRoles(cacheKey) { return cached }

    guard let base = DerivePort.baseColour(of: url) else {
        throw ThemeError(message: "cannot decode image: \(url.path)")
    }
    let p = DerivePort.derive(
        base,
        picture: DerivePort.pictureColour(of: url),
        darkTone: DerivePort.darkToneColour(of: url),
        strip: DerivePort.stripSlices(of: url),
        chroma: DerivePort.pictureChroma(of: url),
        warm: DerivePort.warmToneColour(of: url))
    let roles = MagicRoles(bar: p.bar, pill: p.pill, muted: p.muted, label: p.label,
                           accent: p.accent, ring: p.ring, surface: p.surface,
                           isLight: p.isLight, isLowChroma: p.isLowChroma)
    if let cacheKey { ExtractCache.saveRoles(cacheKey, roles) }
    return roles
}

func magicPalette(url: URL, useCache: Bool = true) throws -> [String] {
    let key = ExtractCache.key(path: url.path, light: false, mode: "magic")
    if useCache, let key, let cached = ExtractCache.load(key) { return cached }

    let roles = try magicRoles(url: url, useCache: useCache)
    let palette = TermFormula.themePalette(accent: roles.accent.hex,
                                           surface: roles.surface.hex,
                                           label: roles.label.hex)
    if useCache, let key { ExtractCache.save(key, palette) }
    return palette
}

// MARK: bar roles

struct BarRoles {
    var bar: String
    var pill: String
    var muted: String
    var label: String
    var accent: String
    var ring: String
}

// Maps any 16-colour palette onto the values the bar reads. The UI surfaces
// are built from the palette's ACCENT, the one colour that names it: the
// background is the accent's hue at a dark, muted lightness, the pill the
// accent darkened to sit on it. That is how a Magic theme carries the
// wallpaper's colour, so a monochromatic green palette gets a dark green
// dashboard instead of the near-neutral #080004 of its slot 0. If that fails
// the floors/contrast contract, the palette's own background (colors[0]) is
// tried, and finally the old surface search. In every case the text roles
// hold the floors of docs/derived-themes.md 4.4 (pill vs bar >= 0.085, label
// vs pill >= 0.50, muted >= 0.18 from both, accent >= 0.28/0.20 from bar and
// pill, ring >= 0.10 from the bar) and the WCAG checks (text 4.5:1, accent
// 3:1). The blend loops are derive.swift's.
func barRoles(_ colors: [String], accent accentHex: String,
              ui: [String: String] = [:]) -> BarRoles {
    var roles = barRolesCore(colors, accent: accentHex)
    // Omacosy-UI overrides are applied VERBATIM: the user asked to drive those
    // surfaces directly, so nothing derived from them moves. Read by no
    // terminal writer, so the terminal palette is untouched.
    func override(_ role: String, _ field: inout String) {
        guard let h = ui[role], let n = normalizedColorHex(h) else { return }
        field = n.hasPrefix("#") ? String(n.dropFirst()) : n
    }
    override("background", &roles.bar)
    override("pill", &roles.pill)
    override("muted", &roles.muted)
    override("label", &roles.label)
    override("accent", &roles.accent)
    override("ring", &roles.ring)
    return roles
}

private func barRolesCore(_ colors: [String], accent accentHex: String) -> BarRoles {
    if colors.count != 16 { fail("bar roles need exactly 16 colours") }
    let p0 = DerivePort.RGB(hex: colors[0])
    let p7 = DerivePort.RGB(hex: colors[7])
    let p8 = DerivePort.RGB(hex: colors[8])
    let accentSeed = DerivePort.RGB(hex: accentHex)
    let light = p0.lum > 0.45
    let up = !light

    func separateDir(_ c: DerivePort.RGB, from ref: DerivePort.RGB, need: Double) -> DerivePort.RGB {
        let lr = DerivePort.q8(ref).lum
        if abs(DerivePort.q8(c).lum - lr) >= need { return c }
        let target = up ? DerivePort.white : DerivePort.black
        for step in 1...50 {
            let cand = DerivePort.blend(c, toward: target, 0.02 * Double(step))
            if abs(DerivePort.q8(cand).lum - lr) >= need { return cand }
        }
        return target
    }

    // The pill and the label are built as a pair on the ladder's side: on a
    // light bar the pill sits below it with a dark label under that; on a
    // dark bar above it with a light label over it. The luminance targets
    // leave the 0.085 and 0.50 floors room by construction, and the WCAG
    // passes below only have to fine-tune.
    func assemble(bar: DerivePort.RGB, pillSeed: DerivePort.RGB) -> BarRoles {
        let barL = DerivePort.q8(bar).lum
        let pillL = light ? min(0.58, barL - 0.20) : min(0.20, max(barL + 0.10, 0.10))
        var pill = DerivePort.towardLum(pillSeed, pillL)
        pill = separateDir(pill, from: bar, need: 0.085)
        let labelL = light ? max(0.02, DerivePort.q8(pill).lum - 0.55)
                           : min(0.98, DerivePort.q8(pill).lum + 0.55)
        var label = DerivePort.towardLum(p7, labelL)
        label = separateDir(label, from: pill, need: 0.50)
        var muted = DerivePort.towardLum(p8, (DerivePort.q8(pill).lum + DerivePort.q8(label).lum) / 2)
        var accent = DerivePort.clearOf(accentSeed, bar: bar, pill: pill, preferUp: !light)

        // Text checks first, then the floors: separate() and clearOf() only
        // move a colour further away, so re-flooring cannot give the
        // contrast back.
        func floorPass() {
            if abs(DerivePort.q8(pill).lum - DerivePort.q8(bar).lum) < 0.085 {
                pill = separateDir(pill, from: bar, need: 0.085)
            }
            if abs(DerivePort.q8(label).lum - DerivePort.q8(pill).lum) < 0.50 {
                label = separateDir(label, from: pill, need: 0.50)
            }
            let lp = DerivePort.q8(pill).lum, ll = DerivePort.q8(label).lum
            let lm = DerivePort.q8(muted).lum
            if abs(lm - lp) < 0.18 || abs(lm - ll) < 0.18 {
                muted = DerivePort.towardLum(muted, (lp + ll) / 2)
            }
            if abs(DerivePort.q8(accent).lum - DerivePort.q8(bar).lum) < 0.28 ||
               abs(DerivePort.q8(accent).lum - DerivePort.q8(pill).lum) < 0.20 {
                accent = DerivePort.clearOf(accent, bar: bar, pill: pill, preferUp: !light)
            }
        }

        for _ in 0..<3 {
            label = DerivePort.legible(label, against: [bar, pill], ratio: 4.5)
            muted = DerivePort.legible(muted, against: [bar], ratio: 4.5)
            accent = DerivePort.legible(accent, against: [bar, pill], ratio: 3.0)
            floorPass()
        }

        let ring = DerivePort.brighten(accent, from: bar, need: 0.10)
        return BarRoles(bar: bar.hex, pill: pill.hex, muted: muted.hex,
                        label: label.hex, accent: accent.hex, ring: ring.hex)
    }

    // The contract the tests and docs/derived-themes.md 4.4 state: every
    // luminance floor holds and every WCAG text/accent check passes.
    func passes(_ r: BarRoles) -> Bool {
        func rgb(_ h: String) -> DerivePort.RGB { DerivePort.RGB(hex: h) }
        func lum(_ h: String) -> Double { DerivePort.q8(rgb(h)).lum }
        func gap(_ a: String, _ b: String) -> Double { abs(lum(a) - lum(b)) }
        if gap(r.pill, r.bar) < 0.085 || gap(r.label, r.pill) < 0.50 { return false }
        if gap(r.muted, r.pill) < 0.18 || gap(r.muted, r.label) < 0.18 { return false }
        if gap(r.accent, r.bar) < 0.28 || gap(r.accent, r.pill) < 0.20 { return false }
        if gap(r.ring, r.bar) < 0.10 { return false }
        if DerivePort.contrast(rgb(r.label), rgb(r.pill)) < 4.5 { return false }
        if DerivePort.contrast(rgb(r.label), rgb(r.bar)) < 4.5 { return false }
        if DerivePort.contrast(rgb(r.muted), rgb(r.bar)) < 4.5 { return false }
        if DerivePort.contrast(rgb(r.accent), rgb(r.bar)) < 3.0 { return false }
        if DerivePort.contrast(rgb(r.accent), rgb(r.pill)) < 3.0 { return false }
        return true
    }

    // The old surface search: the tone in the pill's hue where label read at
    // 7:1, muted at 4.5:1 and the accent at 3:1. It can never be satisfied
    // on a normal dark palette (colors[8] is a "bright black", dark itself),
    // so its fallback is often near black. That is why the anchor below is
    // tried first; this remains for a palette whose slot 0 is no background.
    func searchedBar() -> DerivePort.RGB {
        let pillLch = DerivePort.toOKLCH(p8)
        let prefer = light ? DerivePort.toOKLCH(p0).L : max(0.12, pillLch.L - 0.12)
        let chroma = min(pillLch.C, 0.06)
        func at(_ l: Double) -> DerivePort.RGB? { DerivePort.oklchFit(l, chroma, pillLch.h) }
        func score(_ x: DerivePort.RGB) -> Double {
            min(DerivePort.contrast(p7, x) / 7.0,
                DerivePort.contrast(p8, x) / 4.5,
                DerivePort.contrast(accentSeed, x) / 3.0)
        }
        var pick: DerivePort.RGB? = nil
        var pickDist = 9.0
        var best: DerivePort.RGB? = nil
        var bestScore = 0.0
        var l = 0.04
        while l <= 0.98 {
            if let x = at(l) {
                let sc = score(x)
                if sc >= 1 && abs(l - prefer) < pickDist { pick = x; pickDist = abs(l - prefer) }
                if sc > bestScore { best = x; bestScore = sc }
            }
            l += 0.01
        }
        return pick ?? best ?? p0
    }

    // THE UI CARRIES THE PALETTE'S ACCENT.
    //
    // bar (BAR_BG_SOLID) fills the settings dashboard, the focused workspace
    // chip and the popups; the pill sits behind every bar item. A palette's
    // colors[0] is often a near-neutral near-black and colors[8] a grey, so
    // deriving them straight from those slots painted every dark Aether mode
    // #080004 / #1e1c1d — black and grey, off theme — while the terminal,
    // which reads the whole palette, looked right.
    //
    // So the surfaces are built from the palette's ACCENT, the one colour
    // that names the theme: the background is the accent's hue at a dark,
    // muted lightness (a light one on a light palette), the pill the accent
    // darkened to sit on it. That is what a Magic theme does with the
    // wallpaper, so a monochromatic green palette gets a dark green
    // dashboard and green pills, and Tokyo Night keeps its blue. The
    // palette's own background and the old surface search remain as
    // fallbacks for a palette this cannot make pass.
    let aok = DerivePort.toOKLCH(accentSeed)
    let surfaceL = light ? 0.90 : 0.21
    let surfaceC = light ? min(aok.C * 0.30, 0.05) : min(aok.C * 0.80, 0.07)
    let tinted = DerivePort.oklchFit(surfaceL, surfaceC, aok.h) ?? p0
    let tintedRoles = assemble(bar: tinted, pillSeed: accentSeed)
    if passes(tintedRoles) { return tintedRoles }

    // Fallback 1: the palette's own background (colors[0]), when it can carry
    // the UI — the four stock themes set BAR_BG_SOLID to exactly this.
    let anchored = assemble(bar: p0, pillSeed: p8)
    if passes(anchored) { return anchored }

    // Fallback 2: the old surface search.
    return assemble(bar: searchedBar(), pillSeed: p8)
}

// The Light/Dark suggestion: the same fill-crop band baseColour reads, before
// the menu-bar transform, over the 0.5 luma line.
func suggestMode(url: URL) throws -> String {
    guard let mean = DerivePort.fillCropMean(of: url) else {
        throw ThemeError(message: "cannot decode image: \(url.path)")
    }
    return mean.lum > 0.5 ? "light" : "dark"
}

// MARK: Pixel sampling

struct SampleResult {
    var format: String
    var width: Int
    var height: Int
    var hasAlpha: Bool
    var pixels: [RGB]
    var mean: (r: Double, g: Double, b: Double)
    var digest: String
}

// Sampling and the histogram only need a few hundred pixels. Above the
// pixel cap, ask ImageIO to downsample while it decodes; an 8K photo then
// costs a thumbnail buffer instead of a ~180 MB full-size one. Under the cap
// the full frame still goes through the old path, so recorded fixtures stay
// byte-identical.
func imageForSampling(source: CGImageSource, width: Int, height: Int,
                      maxPixel: Int, url: URL) throws -> CGImage {
    if width * height > Extract.maxImagePixels {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: false,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ThemeError(message: "cannot decode image: \(url.path)")
        }
        return thumb
    }
    guard let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw ThemeError(message: "cannot decode image: \(url.path)")
    }
    return cg
}

// Decode the image, scale it to 400 px on the long side, and take every
// step-th pixel (up to 50 000). The bitmap is an sRGB context, so an embedded
// profile is converted, never read raw — the 22/255 trap of derive.swift.
// Unlike Aether's Go CatmullRom downscale, ImageIO's resampler differs by a
// few thousandths of a byte; exact fixtures are recorded on images whose long
// side is already 400, where both pipelines are identity up to the pixel.
func sampleImage(url: URL) throws -> SampleResult {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int else {
        throw ThemeError(message: "cannot read image: \(url.path)")
    }
    guard width > 0, height > 0,
          width <= Extract.maxImageDimension, height <= Extract.maxImageDimension else {
        throw ThemeError(message: "unsafe image dimensions \(width)x\(height)")
    }
    let cg = try imageForSampling(source: source, width: width, height: height,
                                  maxPixel: Extract.imageScaleSize, url: url)

    let dw: Int, dh: Int
    if width >= height {
        dw = Extract.imageScaleSize
        dh = max(1, Int((Double(height) * Double(Extract.imageScaleSize) / Double(width)).rounded()))
    } else {
        dh = Extract.imageScaleSize
        dw = max(1, Int((Double(width) * Double(Extract.imageScaleSize) / Double(height)).rounded()))
    }

    let bytesPerRow = dw * 4
    let byteCount = bytesPerRow * dh
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
    defer { buffer.deallocate() }
    buffer.initialize(repeating: 0, count: byteCount)

    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: buffer, width: dw, height: dh, bitsPerComponent: 8,
                                  bytesPerRow: bytesPerRow, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw ThemeError(message: "cannot create the sRGB bitmap for \(url.path)")
    }
    context.interpolationQuality = .high
    context.draw(cg, in: CGRect(x: 0, y: 0, width: dw, height: dh))

    let step = max(1, Int(floor(Double(dw * dh) / Double(Extract.maxPixelsToSample))))
    var pixels: [RGB] = []
    pixels.reserveCapacity(min(dw * dh, Extract.maxPixelsToSample))
    var bytes: [UInt8] = []
    bytes.reserveCapacity(pixels.capacity * 3)
    var rSum = 0.0, gSum = 0.0, bSum = 0.0

    for y in stride(from: 0, to: dh, by: step) {
        for x in stride(from: 0, to: dw, by: step) {
            let offset = y * bytesPerRow + x * 4
            let alpha = buffer[offset + 3]
            if alpha < 128 { continue }
            let r: Double, g: Double, b: Double
            if alpha == 255 {
                r = Double(buffer[offset])
                g = Double(buffer[offset + 1])
                b = Double(buffer[offset + 2])
            } else {
                let a = Double(alpha) / 255.0
                r = min(255, (Double(buffer[offset]) / a).rounded())
                g = min(255, (Double(buffer[offset + 1]) / a).rounded())
                b = min(255, (Double(buffer[offset + 2]) / a).rounded())
            }
            pixels.append(RGB(r: r, g: g, b: b))
            bytes.append(UInt8(r))
            bytes.append(UInt8(g))
            bytes.append(UInt8(b))
            rSum += r
            gSum += g
            bSum += b
        }
    }

    let n = Double(pixels.count)
    let mean: (r: Double, g: Double, b: Double) = n > 0 ? (rSum / n, gSum / n, bSum / n) : (0, 0, 0)
    let digest = SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined()
    let type = CGImageSourceGetType(source) as String? ?? ""
    let format = type.components(separatedBy: ".").last?.uppercased() ?? "UNKNOWN"
    let hasAlpha = (props[kCGImagePropertyHasAlpha] as? Bool) ?? false

    return SampleResult(format: format, width: width, height: height, hasAlpha: hasAlpha,
                        pixels: pixels, mean: mean, digest: digest)
}

// The 256-bin luminance histogram of an image, for the tone-curve backdrop.
// Ported from Aether's computeHistogram (frontend canvas-filters.ts): the
// image is drawn at no more than 512 px wide in sRGB and every pixel lands
// in bin (r*77 + g*150 + b*29) >> 8, its BT.601 luma.
func imageHistogram(url: URL, maxWidth: Int = 512) throws -> [Int] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int else {
        throw ThemeError(message: "cannot read image: \(url.path)")
    }
    guard width > 0, height > 0,
          width <= Extract.maxImageDimension, height <= Extract.maxImageDimension else {
        throw ThemeError(message: "unsafe image dimensions \(width)x\(height)")
    }
    let longSide = width >= height
        ? maxWidth
        : max(maxWidth, Int((Double(height) * Double(maxWidth) / Double(width)).rounded()))
    let cg = try imageForSampling(source: source, width: width, height: height,
                                  maxPixel: longSide, url: url)

    let dw = min(width, maxWidth)
    let dh = max(1, Int((Double(height) * Double(dw) / Double(width)).rounded()))
    let bytesPerRow = dw * 4
    let byteCount = bytesPerRow * dh
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
    defer { buffer.deallocate() }
    buffer.initialize(repeating: 0, count: byteCount)

    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: buffer, width: dw, height: dh, bitsPerComponent: 8,
                                  bytesPerRow: bytesPerRow, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw ThemeError(message: "cannot create the sRGB bitmap for \(url.path)")
    }
    context.interpolationQuality = .high
    context.draw(cg, in: CGRect(x: 0, y: 0, width: dw, height: dh))

    var histogram = [Int](repeating: 0, count: 256)
    for y in 0..<dh {
        for x in 0..<dw {
            let offset = y * bytesPerRow + x * 4
            let alpha = buffer[offset + 3]
            if alpha < 128 { continue }
            var r = Int(buffer[offset]), g = Int(buffer[offset + 1]), b = Int(buffer[offset + 2])
            if alpha != 255 {
                let a = Double(alpha) / 255.0
                r = min(255, Int((Double(r) / a).rounded()))
                g = min(255, Int((Double(g) / a).rounded()))
                b = min(255, Int((Double(b) / a).rounded()))
            }
            let luma = (r * 77 + g * 150 + b * 29) >> 8
            histogram[min(255, max(0, luma))] += 1
        }
    }
    return histogram
}

// MARK: - Image filters (Phase 8a)

// Ported from Aether's frontend `canvas-filters.ts` (v4.32.0). The filter
// fields, the strength scaling, the per-pixel pass, the box blur, the
// sharpen pass, the vignette and the transform order follow that file
// operation for operation; the slider ranges come from Aether's
// `wallpaper-editor/FilterControls.svelte`. The engine is the single
// implementation of record for export; the dashboard draws a best-effort
// CoreImage preview of the same recipe (ImageFilters there mirrors these
// fields).
//
// All 30 fields of Aether's Filters are typed here. Pixelate is the one that
// cannot be matched to the browser exactly: Aether hands the shrink to the
// canvas, whose resampling is its own, so the engine uses the box average the
// recorder's shim defines (see record-image-fixtures.sh) — lossless against
// the fixtures, an approximation of WebKit on a real photo, like resize.

// ECMAScript ToUint8Clamp: round half to even, then clamp to 0...255. The
// canvas pixel stores in Aether go through a Uint8ClampedArray, not
// Math.round, so a %.5 tie lands on the even byte there and must land on the
// same byte here or the fixtures disagree by one.
func toUint8Clamp(_ v: Double) -> UInt8 {
    if v.isNaN { return 0 }
    if v <= 0 { return 0 }
    if v >= 255 { return 255 }
    return UInt8(v.rounded(.toNearestOrEven))
}

// ECMAScript Math.round: a half rounds toward +infinity, so -0.5 -> 0. Swift's
// .rounded() rounds halves away from zero, which differs on negatives.
func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

// HSL with h, s, l all in 0...1, the palette-grade LUT's own primitive
// (color.ts `rgbToHsl01` / `hslToRgb01`).
func rgbToHSL01(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, l: Double) {
    let rn = r / 255, gn = g / 255, bn = b / 255
    let maxV = max(rn, max(gn, bn)), minV = min(rn, min(gn, bn))
    let l = (maxV + minV) / 2
    var h = 0.0, s = 0.0
    if maxV != minV {
        let d = maxV - minV
        s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        if maxV == rn {
            h = ((gn - bn) / d + (gn < bn ? 6 : 0)) / 6
        } else if maxV == gn {
            h = ((bn - rn) / d + 2) / 6
        } else {
            h = ((rn - gn) / d + 4) / 6
        }
    }
    return (h, s, l)
}

func hslToRGB01(_ h: Double, _ s: Double, _ l: Double) -> (r: Double, g: Double, b: Double) {
    if s == 0 { return (l, l, l) }
    let q = l < 0.5 ? l * (1 + s) : l + s - l * s
    let p = 2 * l - q
    func hue2rgb(_ p: Double, _ q: Double, _ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
        if t < 1.0 / 2.0 { return q }
        if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
        return p
    }
    return (hue2rgb(p, q, h + 1.0 / 3.0), hue2rgb(p, q, h), hue2rgb(p, q, h - 1.0 / 3.0))
}

// Hue (0...1) interpolated along the shortest arc (canvas-filters `lerpHue`).
func lerpHue(_ a: Double, _ b: Double, _ t: Double) -> Double {
    var d = b - a
    if d > 0.5 { d -= 1 } else if d < -0.5 { d += 1 }
    var h = a + d * t
    if h < 0 { h += 1 }
    if h >= 1 { h -= 1 }
    return h
}

// 256*3 RGB LUT from ordered palette hex stops (Aether `buildPaletteLUT`).
// Hue and saturation are interpolated between stops at position Y/255;
// lightness IS Y/255 itself, so original brightness survives the grade.
// Stops are sorted by lightness, so the picker's click order never matters.
// nil for fewer than two stops, or any invalid stop (Aether's rule: an
// unparsable hex yields (0,0,0), which it rejects unless it really is
// #000000).
func buildPaletteLUT(_ stops: [String]) -> [UInt8]? {
    if stops.count < 2 { return nil }
    var hsl: [(h: Double, s: Double, l: Double)] = []
    for hex in stops {
        guard hex.count >= 7, let rgb = ColorMath.hexUInt32(hex) else { return nil }
        let r = Double((rgb >> 16) & 0xff), g = Double((rgb >> 8) & 0xff), b = Double(rgb & 0xff)
        if r == 0 && g == 0 && b == 0 && hex.lowercased() != "#000000" { return nil }
        hsl.append(rgbToHSL01(r, g, b))
    }
    hsl.sort { $0.l < $1.l }
    let segs = hsl.count - 1
    var lut = [UInt8](repeating: 0, count: 256 * 3)
    for y in 0..<256 {
        let t = Double(y) / 255
        let pos = t * Double(segs)
        let i0 = min(segs - 1, Int(pos.rounded(.down)))
        let f = pos - Double(i0)
        let a = hsl[i0], b = hsl[i0 + 1]
        let out = hslToRGB01(lerpHue(a.h, b.h, f), a.s * (1 - f) + b.s * f, t)
        lut[y * 3] = UInt8(max(0, min(255, (out.r * 255).rounded())))
        lut[y * 3 + 1] = UInt8(max(0, min(255, (out.g * 255).rounded())))
        lut[y * 3 + 2] = UInt8(max(0, min(255, (out.b * 255).rounded())))
    }
    return lut
}

struct ImageFilters {
    var blur = 0.0
    var brightness = 100.0
    var contrast = 100.0
    var saturation = 100.0
    var hueRotate = 0.0
    var sepia = 0.0
    var invert = 0.0
    var exposure = 0.0
    var vignette = 0.0
    var sharpen = 0.0
    var grain = 0.0
    var oilPaint = 0.0
    var pixelate = 0.0
    var clarity = 0.0
    var fade = 0.0
    var posterize = 0.0
    var noise = 0.0
    var shadows = 0.0
    var highlights = 0.0
    var temperature = 0.0
    var tint = 0.0
    // A photographic colour filter: the picture's luma tinted by `hue` (0-360)
    // and blended by `strength` (0-100). With Saturation 0 this is a black-and-
    // white picture under a coloured filter.
    var colorFilterHue = 0.0
    var colorFilterStrength = 0.0
    var curvePoints: [[Double]] = []
    var paletteStops: [String] = []
    var paletteStrength = 70.0
    var cropX = 0.0
    var cropY = 0.0
    var cropW = 1.0
    var cropH = 1.0
    var resizeW = 0.0
    var resizeH = 0.0
    var rotate = 0.0
    var flipH = false
    var flipV = false
    var strength = 100.0
    var extra: [String: Any] = [:]

    init() {}

    // "auto levels|contrast|white-balance" returns a fragment, not a full set.
    init(json: [String: Any]) {
        self.init()
        applyJSON(json)
    }

    // Lay a recipe's fields onto this one. Unknown keys are preserved in
    // `extra`; snake_case aliases are accepted. Shared by init(json:) and the
    // custom-preset merge, so both speak one vocabulary.
    mutating func applyJSON(_ json: [String: Any]) {
        let known: Set<String> = ["blur", "brightness", "contrast", "saturation", "hueRotate",
            "hue_rotate", "sepia", "invert", "exposure", "vignette", "sharpen", "grain",
            "oilPaint", "oil_paint", "pixelate", "clarity", "fade", "posterize", "noise",
            "shadows", "highlights", "temperature", "tint", "curvePoints", "curve_points",
            "paletteStops", "palette_stops", "paletteStrength", "palette_strength",
            "cropX", "cropY", "cropW", "cropH", "crop_x", "crop_y", "crop_w", "crop_h",
            "resizeW", "resizeH", "resize_w", "resize_h", "rotate", "flipH", "flipV",
            "flip_h", "flip_v", "strength", "colorFilterHue", "color_filter_hue",
            "colorFilterStrength", "color_filter_strength"]
        for (key, value) in json {
            let canon: String
            switch key {
            case "hue_rotate": canon = "hueRotate"
            case "oil_paint": canon = "oilPaint"
            case "curve_points": canon = "curvePoints"
            case "palette_stops": canon = "paletteStops"
            case "palette_strength": canon = "paletteStrength"
            case "crop_x": canon = "cropX"
            case "crop_y": canon = "cropY"
            case "crop_w": canon = "cropW"
            case "crop_h": canon = "cropH"
            case "resize_w": canon = "resizeW"
            case "resize_h": canon = "resizeH"
            case "flip_h": canon = "flipH"
            case "flip_v": canon = "flipV"
            case "color_filter_hue": canon = "colorFilterHue"
            case "color_filter_strength": canon = "colorFilterStrength"
            default: canon = key
            }
            guard known.contains(key) else { extra[key] = value; continue }
            switch canon {
            case "blur": blur = num(value)
            case "brightness": brightness = num(value)
            case "contrast": contrast = num(value)
            case "saturation": saturation = num(value)
            case "hueRotate": hueRotate = num(value)
            case "sepia": sepia = num(value)
            case "invert": invert = num(value)
            case "exposure": exposure = num(value)
            case "vignette": vignette = num(value)
            case "sharpen": sharpen = num(value)
            case "grain": grain = num(value)
            case "oilPaint": oilPaint = num(value)
            case "pixelate": pixelate = num(value)
            case "clarity": clarity = num(value)
            case "fade": fade = num(value)
            case "posterize": posterize = num(value)
            case "noise": noise = num(value)
            case "shadows": shadows = num(value)
            case "highlights": highlights = num(value)
            case "temperature": temperature = num(value)
            case "tint": tint = num(value)
            case "colorFilterHue": colorFilterHue = num(value)
            case "colorFilterStrength": colorFilterStrength = num(value)
            case "paletteStrength": paletteStrength = num(value)
            case "cropX": cropX = num(value)
            case "cropY": cropY = num(value)
            case "cropW": cropW = num(value)
            case "cropH": cropH = num(value)
            case "resizeW": resizeW = num(value)
            case "resizeH": resizeH = num(value)
            case "rotate": rotate = num(value)
            case "strength": strength = num(value)
            case "flipH": flipH = bool(value)
            case "flipV": flipV = bool(value)
            case "curvePoints":
                if let outer = value as? [Any] {
                    var pts: [[Double]] = []
                    for row in outer {
                        if let pair = row as? [Any], pair.count == 2,
                           let x = (pair[0] as? NSNumber)?.doubleValue,
                           let y = (pair[1] as? NSNumber)?.doubleValue {
                            pts.append([x, y])
                        }
                    }
                    curvePoints = pts
                }
            case "paletteStops":
                if let list = value as? [String] { paletteStops = list }
            default: break
            }
        }
    }

    private func num(_ value: Any) -> Double {
        if let n = value as? NSNumber { return n.doubleValue }
        if let n = value as? Double { return n }
        if let n = value as? Int { return Double(n) }
        return 0
    }
    private func bool(_ value: Any) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }

    // Aether's applyStrength: 100 leaves every value alone; 0 returns the
    // neutral recipe. Structural fields (crop, resize, rotate, flip, palette
    // stops) are NOT scaled — strength dials stylistic intensity only. Curve
    // control points move toward the y=x identity line.
    func strengthScaled() -> ImageFilters {
        let s = strength / 100
        if s == 1 { return self }
        var f = self
        func lerp(_ v: Double, _ def: Double) -> Double { def + (v - def) * s }
        f.brightness = lerp(brightness, 100)
        f.contrast = lerp(contrast, 100)
        f.saturation = lerp(saturation, 100)
        f.exposure = lerp(exposure, 0)
        f.shadows = lerp(shadows, 0)
        f.highlights = lerp(highlights, 0)
        f.temperature = lerp(temperature, 0)
        f.tint = lerp(tint, 0)
        f.colorFilterStrength = lerp(colorFilterStrength, 0)
        f.hueRotate = hueRotate * s
        f.sepia = sepia * s
        f.invert = invert * s
        f.vignette = vignette * s
        f.sharpen = sharpen * s
        f.grain = grain * s
        f.oilPaint = oilPaint * s
        f.pixelate = pixelate * s
        f.clarity = clarity * s
        f.fade = fade * s
        f.posterize = posterize * s
        f.noise = noise * s
        f.blur = blur * s
        f.paletteStrength = paletteStrength * s
        f.curvePoints = curvePoints.map { [$0[0], $0[0] + ($0[1] - $0[0]) * s] }
        return f
    }

    var isIdentity: Bool {
        curvePoints.isEmpty && paletteStops.count < 2 && blur == 0 && brightness == 100
            && contrast == 100 && saturation == 100 && hueRotate == 0 && sepia == 0 && invert == 0
            && exposure == 0 && vignette == 0 && sharpen == 0 && grain == 0 && shadows == 0
            && oilPaint == 0 && pixelate == 0 && clarity == 0 && fade == 0 && posterize == 0 && noise == 0
            && highlights == 0 && temperature == 0 && tint == 0 && rotate == 0 && !flipH && !flipV
            && colorFilterStrength == 0
            && cropX == 0 && cropY == 0 && cropW == 1 && cropH == 1 && resizeW == 0 && resizeH == 0
    }

    // Every typed field as canonical JSON — the shape a custom preset stores
    // and the engine's `image render --filters` takes. curvePoints and
    // paletteStops appear only when set, matching the dashboard's own
    // jsonObject().
    func canonicalJSON() -> [String: Any] {
        var o: [String: Any] = [
            "blur": blur, "brightness": brightness, "contrast": contrast,
            "saturation": saturation, "hueRotate": hueRotate, "sepia": sepia,
            "invert": invert, "exposure": exposure, "vignette": vignette,
            "sharpen": sharpen, "grain": grain, "oilPaint": oilPaint, "pixelate": pixelate,
            "clarity": clarity, "fade": fade, "posterize": posterize, "noise": noise,
            "shadows": shadows, "highlights": highlights, "temperature": temperature,
            "tint": tint, "paletteStrength": paletteStrength,
            "colorFilterHue": colorFilterHue, "colorFilterStrength": colorFilterStrength,
            "cropX": cropX, "cropY": cropY, "cropW": cropW, "cropH": cropH,
            "resizeW": resizeW, "resizeH": resizeH, "rotate": rotate,
            "flipH": flipH, "flipV": flipV, "strength": strength,
        ]
        if !curvePoints.isEmpty { o["curvePoints"] = curvePoints }
        if paletteStops.count >= 2 { o["paletteStops"] = paletteStops }
        return o
    }

    // The fields that differ from the defaults — Aether's currentFilterDiff.
    // A foreign key the engine kept in `extra` is carried too, so nothing the
    // user set is dropped.
    func diffFromDefaults() -> [String: Any] {
        let current = canonicalJSON()
        let defaults = ImageFilters().canonicalJSON()
        var out: [String: Any] = [:]
        for (key, value) in current where !jsonValuesEqual(value, defaults[key]) {
            out[key] = value
        }
        for (key, value) in extra { out[key] = value }
        return out
    }
}

// Loose equality for the values a recipe holds: numbers (NSNumber), booleans
// and nested arrays compare by value, not identity. Used by the preset diff.
func jsonValuesEqual(_ a: Any?, _ b: Any?) -> Bool {
    switch (a, b) {
    case (nil, nil): return true
    case (nil, _), (_, nil): return false
    default: break
    }
    if let na = a as? NSNumber, let nb = b as? NSNumber { return na.doubleValue == nb.doubleValue }
    if let sa = a as? String, let sb = b as? String { return sa == sb }
    if let aa = a as? [Any], let bb = b as? [Any] {
        return aa.count == bb.count && zip(aa, bb).allSatisfy { jsonValuesEqual($0, $1) }
    }
    if let da = a as? [String: Any], let db = b as? [String: Any] {
        return da.count == db.count && da.allSatisfy { jsonValuesEqual($0.value, db[$0.key]) }
    }
    return "\(a!)" == "\(b!)"
}

// The wallpaper editor's custom presets: one JSON array under
// ~/.config/omacosy/presets.json, exactly Aether's `aether-presets.json`
// ({name, values}; values holds only the fields that differ from the filter
// defaults). The engine owns the file so the CLI and the GUI write one format.
enum CustomPresets {
    static var fileURL: URL {
        let env = ProcessInfo.processInfo.environment
        if let override = env["OMACOSY_PRESETS_FILE"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let config = env["OMACOSY_CONFIG_DIR"] ?? "\(home)/.config/omacosy"
        return URL(fileURLWithPath: "\(config)/presets.json")
    }

    // The array as stored. A missing file is an empty list. Entries that are
    // not {name: string, values: object} are skipped rather than failing the
    // whole list, the way Aether's import filters.
    static func load() throws -> [[String: Any]] {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw ThemeError(message: "\(url.path): cannot read (\(error.localizedDescription))") }
        guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            throw ThemeError(message: "\(url.path): expected a JSON array of {name, values}")
        }
        return parsed.compactMap(validEntry)
    }

    static func write(_ list: [[String: Any]]) throws {
        let url = fileURL
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true) }
        catch { throw ThemeError(message: "cannot create \(url.deletingLastPathComponent().path): \(error.localizedDescription)") }
        let data = try JSONSerialization.data(withJSONObject: list,
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try ThemeLibrary.writeAtomically(data, to: url)
    }

    // One valid entry, or nil. The top-level shape is {name, values}; anything
    // else in an imported file is ignored.
    static func validEntry(_ object: Any) -> [String: Any]? {
        guard let d = object as? [String: Any],
              let name = d["name"] as? String, !name.isEmpty,
              let values = d["values"] as? [String: Any] else { return nil }
        return ["name": name, "values": values]
    }
}

// The quick presets, verbatim from Aether's FilterControls.svelte (its own
// eighteen built-ins at v4.32.0). `image render --preset` lays one over
// neutral defaults, so absent fields are neutral. The dashboard's
// EditorPresets mirrors this list and, per Aether's applyPreset, keeps the
// structural fields a preset does not carry (crop, resize, rotate, flip,
// curve, strength) while resetting every absent stylistic field.
struct ImagePreset {
    let name: String
    let values: [String: Any]
}

enum ImagePresets {
    static let all: [ImagePreset] = [
        ImagePreset(name: "Muted", values: ["brightness": 95, "contrast": 85, "saturation": 60, "exposure": -10]),
        ImagePreset(name: "Dramatic", values: ["brightness": 90, "contrast": 130, "saturation": 110]),
        ImagePreset(name: "Soft", values: ["brightness": 105, "contrast": 90, "saturation": 95, "exposure": 10]),
        ImagePreset(name: "Vintage", values: ["brightness": 95, "contrast": 110, "saturation": 70, "sepia": 30]),
        ImagePreset(name: "Vibrant", values: ["brightness": 105, "contrast": 115, "saturation": 140, "exposure": 10]),
        ImagePreset(name: "Faded", values: ["brightness": 110, "contrast": 75, "saturation": 65, "exposure": 20]),
        ImagePreset(name: "Cool", values: ["contrast": 105, "saturation": 95, "hueRotate": 200]),
        ImagePreset(name: "Warm", values: ["contrast": 105, "saturation": 95, "hueRotate": 20]),
        ImagePreset(name: "Cinematic", values: ["contrast": 120, "saturation": 85, "shadows": 20, "highlights": -15, "vignette": 35]),
        ImagePreset(name: "Film", values: ["contrast": 95, "saturation": 90, "grain": 3, "sepia": 15, "vignette": 20]),
        ImagePreset(name: "Crisp", values: ["contrast": 110, "saturation": 105, "sharpen": 40, "exposure": 5]),
        ImagePreset(name: "Portrait", values: ["brightness": 102, "contrast": 95, "saturation": 92, "shadows": 15, "vignette": 25]),
        ImagePreset(name: "Golden Hour", values: ["temperature": 40, "brightness": 105, "saturation": 115, "fade": 10]),
        ImagePreset(name: "Nordic", values: ["temperature": -30, "contrast": 110, "saturation": 80, "fade": 15, "clarity": 30]),
        ImagePreset(name: "Retro", values: ["fade": 30, "saturation": 70, "contrast": 115, "grain": 4, "sepia": 10]),
        ImagePreset(name: "Poster", values: ["posterize": 5, "contrast": 130, "saturation": 140]),
        ImagePreset(name: "Dreamy", values: ["blur": 15, "brightness": 110, "saturation": 80, "fade": 20]),
        ImagePreset(name: "Noir", values: ["saturation": 0, "contrast": 140, "grain": 3, "vignette": 40]),
        ImagePreset(name: "Red Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 0, "colorFilterStrength": 100]),
        ImagePreset(name: "Orange Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 30, "colorFilterStrength": 100]),
        ImagePreset(name: "Yellow Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 55, "colorFilterStrength": 100]),
        ImagePreset(name: "Green Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 120, "colorFilterStrength": 100]),
        ImagePreset(name: "Teal Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 180, "colorFilterStrength": 100]),
        ImagePreset(name: "Blue Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 220, "colorFilterStrength": 100]),
        ImagePreset(name: "Violet Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 275, "colorFilterStrength": 100]),
        ImagePreset(name: "Magenta Filter", values: ["saturation": 0, "contrast": 115, "colorFilterHue": 320, "colorFilterStrength": 100]),
    ]
    static func named(_ name: String) -> ImagePreset? {
        all.first { $0.name.lowercased() == name.lowercased() }
    }
}

// 8-bit non-premultiplied RGBA, row-major. The whole pipeline works on this.
struct RGBAImage {
    var width: Int
    var height: Int
    var pixels: [UInt8]   // width * height * 4

    init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

enum ImagePipeline {
    // Decode at full resolution into sRGB, straight (non-premultiplied)
    // RGBA. Same profile discipline as sampleImage: an sRGB bitmap context
    // converts an embedded profile rather than reading it raw.
    static func decode(_ url: URL) throws -> RGBAImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            throw ThemeError(message: "cannot read image: \(url.path)")
        }
        guard width > 0, height > 0,
              width <= Extract.maxImageDimension, height <= Extract.maxImageDimension,
              width * height <= Extract.maxImagePixels else {
            throw ThemeError(message: "unsafe image dimensions \(width)x\(height)")
        }
        guard let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ThemeError(message: "cannot decode image: \(url.path)")
        }
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw ThemeError(message: "cannot create the sRGB colour space")
        }
        buffer.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // Un-premultiply so the filter maths sees straight 0...255 channels.
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = buffer[i + 3]
            if a == 255 || a == 0 { continue }
            let af = Double(a) / 255
            buffer[i] = toUint8Clamp(Double(buffer[i]) / af)
            buffer[i + 1] = toUint8Clamp(Double(buffer[i + 1]) / af)
            buffer[i + 2] = toUint8Clamp(Double(buffer[i + 2]) / af)
        }
        return RGBAImage(width: width, height: height, pixels: buffer)
    }

    static func encode(_ image: RGBAImage, to url: URL, jpegQuality: Double = 0.92) throws {
        // Test-support: a ".rgba" target is the raw width*height*4 bytes, so
        // the fixture harness can compare pixels without a PNG decoder.
        if url.pathExtension.lowercased() == "rgba" {
            try Data(image.pixels).write(to: url)
            return
        }
        let bytesPerRow = image.width * 4
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var buffer = image.pixels
        let cg: CGImage? = buffer.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        guard let cg else { throw ThemeError(message: "cannot make an image buffer") }
        let isJPEG = url.pathExtension.lowercased() == "jpg" || url.pathExtension.lowercased() == "jpeg"
        let type = isJPEG ? "public.jpeg" : "public.png"
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else {
            throw ThemeError(message: "cannot write \(url.path)")
        }
        let options: [CFString: Any] = isJPEG ? [kCGImageDestinationLossyCompressionQuality: jpegQuality] : [:]
        CGImageDestinationAddImage(dest, cg, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ThemeError(message: "cannot write \(url.path)")
        }
    }

    // Crop a sub-rectangle (caller has already rounded/clamped it).
    static func crop(_ image: RGBAImage, x: Int, y: Int, w: Int, h: Int) -> RGBAImage {
        if x == 0 && y == 0 && w == image.width && h == image.height { return image }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for row in 0..<h {
            let src = ((y + row) * image.width + x) * 4
            let dst = row * w * 4
            out[dst..<(dst + w * 4)] = image.pixels[src..<(src + w * 4)]
        }
        return RGBAImage(width: w, height: h, pixels: out)
    }

    // A downscaled copy, decoded at the target size. Unlike `render`, this
    // never allocates the full-resolution frame, so an 8K source works
    // without raising the editor's pixel cap.
    static func downscale(url: URL, to dest: URL, maxPixel: Int,
                          jpegQuality: Double = 0.92) throws -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            throw ThemeError(message: "cannot read image: \(url.path)")
        }
        guard width > 0, height > 0,
              width <= Extract.maxImageDimension, height <= Extract.maxImageDimension else {
            throw ThemeError(message: "unsafe image dimensions \(width)x\(height)")
        }
        let longSide = max(width, height)
        let target = max(1, min(maxPixel, longSide))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ThemeError(message: "cannot decode image: \(url.path)")
        }
        let ext = dest.pathExtension.lowercased()
        let isJPEG = ext == "jpg" || ext == "jpeg"
        let type: CFString
        if isJPEG {
            type = "public.jpeg" as CFString
        } else if ext == "png" {
            type = "public.png" as CFString
        } else if let sourceType = CGImageSourceGetType(source),
                  ext == url.pathExtension.lowercased() {
            type = sourceType
        } else {
            throw ThemeError(message: "image downscale writes .jpg or .png (got .\(ext))")
        }
        guard let out = CGImageDestinationCreateWithURL(dest as CFURL, type, 1, nil) else {
            throw ThemeError(message: "cannot write \(dest.path)")
        }
        let writeOptions: [CFString: Any] = isJPEG
            ? [kCGImageDestinationLossyCompressionQuality: jpegQuality] : [:]
        CGImageDestinationAddImage(out, thumb, writeOptions as CFDictionary)
        guard CGImageDestinationFinalize(out) else {
            try? FileManager.default.removeItem(at: dest)
            throw ThemeError(message: "cannot write \(dest.path)")
        }
        return (thumb.width, thumb.height)
    }

    // Resample with the system resampler. Aether's is the browser's (a
    // CatmullRom-like) and can never be matched byte for byte; the engine is
    // the record, so the exact pixels are whatever this produces.
    static func resample(_ image: RGBAImage, toW w: Int, toH h: Int) throws -> RGBAImage {
        if w == image.width && h == image.height { return image }
        var src = image.pixels
        let srcCG: CGImage? = src.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        guard let srcCG else { throw ThemeError(message: "cannot prepare a resize") }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .high
            ctx.draw(srcCG, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return RGBAImage(width: w, height: h, pixels: out)
    }

    // Aether's renderInternal, in its exact order: strength, crop, resize,
    // maxSize cap, blur, the per-pixel pass, sharpen, vignette, rotate/flip.
    static func render(url: URL, filters rawFilters: ImageFilters, maxSize: Int = 0) throws -> RGBAImage {
        let f = rawFilters.strengthScaled()
        let source = try decode(url)
        let natW = source.width, natH = source.height

        let srcX = Int((f.cropX * Double(natW)).rounded())
        let srcY = Int((f.cropY * Double(natH)).rounded())
        let srcW = max(1, Int((f.cropW * Double(natW)).rounded()))
        let srcH = max(1, Int((f.cropH * Double(natH)).rounded()))
        let cx = min(max(0, srcX), max(0, natW - 1))
        let cy = min(max(0, srcY), max(0, natH - 1))
        let cw = min(srcW, natW - cx)
        let ch = min(srcH, natH - cy)

        var outW = cw, outH = ch
        if f.resizeW > 0 && f.resizeH > 0 {
            outW = Int(f.resizeW); outH = Int(f.resizeH)
        } else if f.resizeW > 0 {
            outW = Int(f.resizeW); outH = Int((Double(ch) * (Double(outW) / Double(cw))).rounded())
        } else if f.resizeH > 0 {
            outH = Int(f.resizeH); outW = Int((Double(cw) * (Double(outH) / Double(ch))).rounded())
        }
        let fullLong = max(outW, outH)
        if maxSize > 0 && (outW > maxSize || outH > maxSize) {
            let scale = Double(maxSize) / Double(max(outW, outH))
            outW = Int((Double(outW) * scale).rounded())
            outH = Int((Double(outH) * scale).rounded())
        }
        let spatialScale = fullLong > 0 ? Double(max(outW, outH)) / Double(fullLong) : 1

        var image = crop(source, x: cx, y: cy, w: cw, h: ch)
        image = try resample(image, toW: outW, toH: outH)

        if f.pixelate > 0 {
            pixelate(&image, pixelate: f.pixelate, spatialScale: spatialScale)
        }

        if f.blur > 0 {
            boxBlur(&image, radius: max(1, Int(((f.blur / 4) * spatialScale).rounded())))
        }

        if f.oilPaint > 0 {
            boxBlur(&image, radius: max(2, Int((f.oilPaint * 2 * spatialScale).rounded())))
        }

        let curveLUT: [UInt8]? = f.curvePoints.isEmpty ? nil : ToneCurve.lut(f.curvePoints)
        let paletteLUT: [UInt8]? = (f.paletteStops.count >= 2 && f.paletteStrength > 0)
            ? buildPaletteLUT(f.paletteStops) : nil
        applyPixelPass(&image, f, curveLUT: curveLUT, paletteLUT: paletteLUT)
        if f.sharpen > 0 { sharpen(&image, amount: f.sharpen / 100) }
        if f.clarity > 0 { clarity(&image, amount: f.clarity / 100) }
        if f.vignette > 0 { vignette(&image, strength: f.vignette / 100) }
        if f.rotate.truncatingRemainder(dividingBy: 360) != 0 || f.flipH || f.flipV {
            image = transform(image, rotate: f.rotate, flipH: f.flipH, flipV: f.flipV)
        }
        return image
    }

    // The single-pass per-pixel adjustments (canvas-filters.ts:508-690).
    // Values stay floating point from one step to the next; only the store
    // rounds, through ToUint8Clamp.
    static func applyPixelPass(_ image: inout RGBAImage, _ f: ImageFilters,
                               curveLUT: [UInt8]?, paletteLUT: [UInt8]?) {
        let needsPixel = curveLUT != nil || paletteLUT != nil || f.brightness != 100
            || f.contrast != 100 || f.saturation != 100 || f.hueRotate != 0 || f.sepia > 0
            || f.invert > 0 || f.exposure != 0 || f.shadows != 0 || f.highlights != 0 || f.grain > 0
            || f.temperature != 0 || f.tint != 0 || f.fade > 0 || f.posterize > 0 || f.noise > 0
            || f.colorFilterStrength > 0
        if !needsPixel { return }

        let bri = f.brightness / 100
        let conFactor = f.contrast / 100
        let sat = f.saturation / 100
        let sepiaAmt = f.sepia / 100
        let invertAmt = f.invert / 100
        let gamma: Double = f.exposure != 0
            ? (f.exposure > 0 ? 1 / (1 + f.exposure / 100) : 1 + abs(f.exposure) / 100) : 1
        let shadowAdj = f.shadows / 200
        let highlightAdj = f.highlights / 200
        let paletteBlend = paletteLUT != nil ? f.paletteStrength / 100 : 0
        let grainInt = f.grain * 8
        let tempWarm = f.temperature / 100
        let tintShift = f.tint / 100
        let fadeAmt = f.fade / 100
        let noiseInt = f.noise * 2.5
        let posterLevels = f.posterize > 0 ? max(2, jsRound(11 - f.posterize)) : 0
        let posterStep = posterLevels > 1 ? 255 / (posterLevels - 1) : 0
        let hueRad = f.hueRotate * Double.pi / 180
        let cosH = cos(hueRad), sinH = sin(hueRad)
        // The colour filter's tint: a hue at moderate saturation, normalised so
        // its brightest channel is 1. White therefore stays white-ish rather
        // than collapsing to the pure hue.
        let filterAmt = f.colorFilterStrength / 100
        var filterHue = f.colorFilterHue.truncatingRemainder(dividingBy: 360)
        if filterHue < 0 { filterHue += 360 }
        let filterRGB = ColorMath.rgb(fromHSL: HSL(h: filterHue, s: 60, l: 50))
        let filterMax = max(filterRGB.r, max(filterRGB.g, filterRGB.b))
        let filterR = filterMax > 0 ? filterRGB.r / filterMax : 1
        let filterG = filterMax > 0 ? filterRGB.g / filterMax : 1
        let filterB = filterMax > 0 ? filterRGB.b / filterMax : 1

        var d = image.pixels
        for i in stride(from: 0, to: d.count, by: 4) {
            var r = Double(d[i]), g = Double(d[i + 1]), b = Double(d[i + 2])

            if let lut = curveLUT {
                r = Double(lut[min(255, max(0, Int(r)))])
                g = Double(lut[min(255, max(0, Int(g)))])
                b = Double(lut[min(255, max(0, Int(b)))])
            }
            if invertAmt > 0 {
                r += (255 - 2 * r) * invertAmt
                g += (255 - 2 * g) * invertAmt
                b += (255 - 2 * b) * invertAmt
            }
            r *= bri; g *= bri; b *= bri
            r = 128 + (r - 128) * conFactor
            g = 128 + (g - 128) * conFactor
            b = 128 + (b - 128) * conFactor
            if sat != 1 {
                let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
                r = gray + (r - gray) * sat
                g = gray + (g - gray) * sat
                b = gray + (b - gray) * sat
            }
            if f.hueRotate != 0 {
                let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let u = -0.09991 * r - 0.33609 * g + 0.436 * b
                let v = 0.615 * r - 0.55861 * g - 0.05639 * b
                let u2 = u * cosH - v * sinH
                let v2 = u * sinH + v * cosH
                r = l + 1.28033 * v2
                g = l - 0.21482 * u2 - 0.38059 * v2
                b = l + 2.12798 * u2
            }
            if sepiaAmt > 0 {
                let sr = 0.393 * r + 0.769 * g + 0.189 * b
                let sg = 0.349 * r + 0.686 * g + 0.168 * b
                let sb = 0.272 * r + 0.534 * g + 0.131 * b
                r += (sr - r) * sepiaAmt
                g += (sg - g) * sepiaAmt
                b += (sb - b) * sepiaAmt
            }
            if filterAmt > 0 {
                let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
                r += (gray * filterR - r) * filterAmt
                g += (gray * filterG - g) * filterAmt
                b += (gray * filterB - b) * filterAmt
            }
            if gamma != 1 {
                r = pow(max(0, r) / 255, gamma) * 255
                g = pow(max(0, g) / 255, gamma) * 255
                b = pow(max(0, b) / 255, gamma) * 255
            }
            if shadowAdj != 0 {
                let rv = r / 255, gv = g / 255, bv = b / 255
                if rv < 0.5 { r = (rv + shadowAdj * (1 - rv / 0.5)) * 255 }
                if gv < 0.5 { g = (gv + shadowAdj * (1 - gv / 0.5)) * 255 }
                if bv < 0.5 { b = (bv + shadowAdj * (1 - bv / 0.5)) * 255 }
            }
            if highlightAdj != 0 {
                let rv = r / 255, gv = g / 255, bv = b / 255
                if rv > 0.5 { r = (rv + highlightAdj * ((rv - 0.5) / 0.5)) * 255 }
                if gv > 0.5 { g = (gv + highlightAdj * ((gv - 0.5) / 0.5)) * 255 }
                if bv > 0.5 { b = (bv + highlightAdj * ((bv - 0.5) / 0.5)) * 255 }
            }
            if tempWarm != 0 { r += tempWarm * 30; b -= tempWarm * 30 }
            if tintShift != 0 { g -= tintShift * 20; r += tintShift * 10; b += tintShift * 10 }
            if fadeAmt > 0 {
                let lift = fadeAmt * 60
                r += lift * (1 - r / 255)
                g += lift * (1 - g / 255)
                b += lift * (1 - b / 255)
            }
            if let lut = paletteLUT {
                let cMax = max(r, max(g, b)), cMin = min(r, min(g, b))
                let y = Int((cMax + cMin) / 2)
                let yi = y < 0 ? 0 : (y > 255 ? 255 : y)
                let base = yi * 3
                let t = paletteBlend, inv = 1 - t
                r = r * inv + Double(lut[base]) * t
                g = g * inv + Double(lut[base + 1]) * t
                b = b * inv + Double(lut[base + 2]) * t
            }
            if posterLevels > 0 {
                r = jsRound(r / posterStep) * posterStep
                g = jsRound(g / posterStep) * posterStep
                b = jsRound(b / posterStep) * posterStep
            }
            if grainInt > 0 {
                let noise = (Double.random(in: 0..<1) - 0.5) * grainInt
                r += noise; g += noise; b += noise
            }
            if noiseInt > 0 {
                r += (Double.random(in: 0..<1) - 0.5) * noiseInt
                g += (Double.random(in: 0..<1) - 0.5) * noiseInt
                b += (Double.random(in: 0..<1) - 0.5) * noiseInt
            }
            d[i] = toUint8Clamp(r)
            d[i + 1] = toUint8Clamp(g)
            d[i + 2] = toUint8Clamp(b)
        }
        image.pixels = d
    }

    // Aether's boxBlur: a naive two-pass (horizontal then vertical) average
    // with clamped edges, every store through ToUint8Clamp. Kept naive for
    // byte-exactness; the blur radius the UI can reach is small.
    static func boxBlur(_ image: inout RGBAImage, radius: Int) {
        let w = image.width, h = image.height
        let src = image.pixels
        var dst = src
        for y in 0..<h {
            for x in 0..<w {
                var rS = 0.0, gS = 0.0, bS = 0.0, cnt = 0.0
                for dx in -radius...radius {
                    let nx = min(w - 1, max(0, x + dx))
                    let j = (y * w + nx) * 4
                    rS += Double(src[j]); gS += Double(src[j + 1]); bS += Double(src[j + 2]); cnt += 1
                }
                let j = (y * w + x) * 4
                dst[j] = toUint8Clamp(rS / cnt)
                dst[j + 1] = toUint8Clamp(gS / cnt)
                dst[j + 2] = toUint8Clamp(bS / cnt)
            }
        }
        let mid = dst
        for y in 0..<h {
            for x in 0..<w {
                var rS = 0.0, gS = 0.0, bS = 0.0, cnt = 0.0
                for dy in -radius...radius {
                    let ny = min(h - 1, max(0, y + dy))
                    let j = (ny * w + x) * 4
                    rS += Double(mid[j]); gS += Double(mid[j + 1]); bS += Double(mid[j + 2]); cnt += 1
                }
                let j = (y * w + x) * 4
                dst[j] = toUint8Clamp(rS / cnt)
                dst[j + 1] = toUint8Clamp(gS / cnt)
                dst[j + 2] = toUint8Clamp(bS / cnt)
            }
        }
        image.pixels = dst
    }

    // Aether's sharpen: a 5-centre-minus-neighbours kernel, edges untouched.
    static func sharpen(_ image: inout RGBAImage, amount: Double) {
        let w = image.width, h = image.height
        let src = image.pixels
        var d = src
        if w < 3 || h < 3 { return }
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let idx = (y * w + x) * 4
                for c in 0..<3 {
                    let center = Double(src[idx + c]) * 5
                    let n = Double(src[((y - 1) * w + x) * 4 + c])
                        + Double(src[((y + 1) * w + x) * 4 + c])
                        + Double(src[(y * w + x - 1) * 4 + c])
                        + Double(src[(y * w + x + 1) * 4 + c])
                    d[idx + c] = toUint8Clamp(Double(src[idx + c]) + (center - n) * amount * 0.25)
                }
            }
        }
        image.pixels = d
    }

    // Aether's pixelate: shrink to a block grid by box average, then stretch
    // back with the nearest map — the two canvas drawImage calls its
    // renderInternal makes. Block size is the same `round(pixelate/5 *
    // spatialScale)` the browser uses. The shrink mirrors the recorder's
    // drawImage (record-image-fixtures.sh) exactly: a destination pixel takes
    // the mean of the source pixels whose centres fall in its half-open area.
    static func pixelate(_ image: inout RGBAImage, pixelate value: Double, spatialScale: Double) {
        let w = image.width, h = image.height
        let block = max(2, Int((value / 5 * spatialScale).rounded()))
        let sw = max(1, Int((Double(w) / Double(block)).rounded()))
        let sh = max(1, Int((Double(h) / Double(block)).rounded()))
        if sw == w && sh == h { return }
        let small = boxDownscale(image, toW: sw, toH: sh)
        image = nearestResample(small, toW: w, toH: h)
    }

    static func boxDownscale(_ image: RGBAImage, toW sw: Int, toH sh: Int) -> RGBAImage {
        let W = image.width, H = image.height
        var out = [UInt8](repeating: 0, count: sw * sh * 4)
        for Y in 0..<sh {
            let v0 = Double(Y) * Double(H) / Double(sh)
            let v1 = Double(Y + 1) * Double(H) / Double(sh)
            let jLo = max(0, Int(ceil(v0 - 0.5)))
            let jHi = min(H - 1, Int(ceil(v1 - 0.5)) - 1)
            for X in 0..<sw {
                let u0 = Double(X) * Double(W) / Double(sw)
                let u1 = Double(X + 1) * Double(W) / Double(sw)
                let iLo = max(0, Int(ceil(u0 - 0.5)))
                let iHi = min(W - 1, Int(ceil(u1 - 0.5)) - 1)
                let di = (Y * sw + X) * 4
                if iLo > iHi || jLo > jHi {
                    let nx = min(W - 1, max(0, Int(((Double(X) + 0.5) * Double(W) / Double(sw)).rounded(.down))))
                    let ny = min(H - 1, max(0, Int(((Double(Y) + 0.5) * Double(H) / Double(sh)).rounded(.down))))
                    let si = (ny * W + nx) * 4
                    out[di] = image.pixels[si]; out[di + 1] = image.pixels[si + 1]
                    out[di + 2] = image.pixels[si + 2]; out[di + 3] = image.pixels[si + 3]
                    continue
                }
                var rS = 0.0, gS = 0.0, bS = 0.0, aS = 0.0, cnt = 0.0
                for j in jLo...jHi {
                    for i in iLo...iHi {
                        let si = (j * W + i) * 4
                        rS += Double(image.pixels[si]); gS += Double(image.pixels[si + 1])
                        bS += Double(image.pixels[si + 2]); aS += Double(image.pixels[si + 3]); cnt += 1
                    }
                }
                out[di] = toUint8Clamp(rS / cnt); out[di + 1] = toUint8Clamp(gS / cnt)
                out[di + 2] = toUint8Clamp(bS / cnt); out[di + 3] = toUint8Clamp(aS / cnt)
            }
        }
        return RGBAImage(width: sw, height: sh, pixels: out)
    }

    static func nearestResample(_ image: RGBAImage, toW W: Int, toH H: Int) -> RGBAImage {
        let sw = image.width, sh = image.height
        if sw == W && sh == H { return image }
        var out = [UInt8](repeating: 0, count: W * H * 4)
        for Y in 0..<H {
            let sy = min(sh - 1, max(0, Int(((Double(Y) + 0.5) * Double(sh) / Double(H)).rounded(.down))))
            for X in 0..<W {
                let sx = min(sw - 1, max(0, Int(((Double(X) + 0.5) * Double(sw) / Double(W)).rounded(.down))))
                let si = (sy * sw + sx) * 4, di = (Y * W + X) * 4
                out[di] = image.pixels[si]; out[di + 1] = image.pixels[si + 1]
                out[di + 2] = image.pixels[si + 2]; out[di + 3] = image.pixels[si + 3]
            }
        }
        return RGBAImage(width: W, height: H, pixels: out)
    }

    // Aether's clarity: an unsharp mask against a large box blur, its local
    // contrast. Radius max(3, round(w/80)) on the current width.
    static func clarity(_ image: inout RGBAImage, amount: Double) {
        let w = image.width
        var blurred = image
        boxBlur(&blurred, radius: max(3, Int((Double(w) / 80).rounded())))
        var d = image.pixels
        for i in stride(from: 0, to: d.count, by: 4) {
            for c in 0..<3 {
                let diff = Double(image.pixels[i + c]) - Double(blurred.pixels[i + c])
                d[i + c] = toUint8Clamp(Double(image.pixels[i + c]) + diff * amount)
            }
        }
        image.pixels = d
    }

    // Aether's vignette: a radial black gradient from 0 at 0.3 of the corner
    // radius to strength*0.8 at 0.85, composited source-over (out = src*(1-a)).
    static func vignette(_ image: inout RGBAImage, strength: Double) {
        let w = image.width, h = image.height
        let cx = Double(w) / 2, cy = Double(h) / 2
        let maxR = (cx * cx + cy * cy).squareRoot()
        let r0 = maxR * 0.3, r1 = maxR * 0.85
        let maxA = strength * 0.8
        var d = image.pixels
        for y in 0..<h {
            for x in 0..<w {
                // Pixel centres, as the canvas gradient samples them.
                let dx = Double(x) + 0.5 - cx, dy = Double(y) + 0.5 - cy
                let r = (dx * dx + dy * dy).squareRoot()
                var t = (r - r0) / (r1 - r0)
                if t < 0 { t = 0 }; if t > 1 { t = 1 }
                let a = t * maxA
                if a <= 0 { continue }
                let j = (y * w + x) * 4
                let inv = 1 - a
                d[j] = toUint8Clamp(Double(d[j]) * inv)
                d[j + 1] = toUint8Clamp(Double(d[j + 1]) * inv)
                d[j + 2] = toUint8Clamp(Double(d[j + 2]) * inv)
            }
        }
        image.pixels = d
    }

    // Rotate (clockwise) and flip about the centre, in Aether's order:
    // flip first, then rotate. Implemented as an inverse nearest-neighbour
    // map, which is exact for the 90-degree steps the UI allows.
    static func transform(_ image: RGBAImage, rotate: Double, flipH: Bool, flipV: Bool) -> RGBAImage {
        let w = image.width, h = image.height
        let rot = ((rotate.truncatingRemainder(dividingBy: 360)) + 360)
            .truncatingRemainder(dividingBy: 360)
        let swap = rot == 90 || rot == 270
        let outW = swap ? h : w, outH = swap ? w : h
        let theta = rot * Double.pi / 180
        let cosT = cos(theta), sinT = sin(theta)
        let sx = flipH ? -1.0 : 1.0
        let sy = flipV ? -1.0 : 1.0
        var out = [UInt8](repeating: 0, count: outW * outH * 4)
        // Inverse transform, in pixel-CENTRE coordinates: a destination
        // pixel centre maps back through undo-rotate and undo-flip to a
        // source pixel centre; the containing source pixel is its floor.
        // Pixel centres (not corners) are what makes this agree with the
        // browser's rasterizer and with the recorder's canvas shim.
        for oy in 0..<outH {
            for ox in 0..<outW {
                let ux = Double(ox) + 0.5 - Double(outW) / 2
                let uy = Double(oy) + 0.5 - Double(outH) / 2
                // Forward order is flip then rotate, so the inverse undoes
                // the flip first, then the rotation.
                let fx = ux / sx, fy = uy / sy
                let rx = fx * cosT + fy * sinT
                let ry = -fx * sinT + fy * cosT
                let su = rx + Double(w) / 2
                let sv = ry + Double(h) / 2
                let srcX = Int(su.rounded(.down))
                let srcY = Int(sv.rounded(.down))
                guard srcX >= 0, srcX < w, srcY >= 0, srcY < h else { continue }
                let s = (srcY * w + srcX) * 4
                let o = (oy * outW + ox) * 4
                out[o] = image.pixels[s]
                out[o + 1] = image.pixels[s + 1]
                out[o + 2] = image.pixels[s + 2]
                out[o + 3] = image.pixels[s + 3]
            }
        }
        return RGBAImage(width: outW, height: outH, pixels: out)
    }
}

// MARK: Auto-correct fragments (canvas-filters.ts)

func percentileIndex(_ hist: [Int], _ pct: Double) -> Int {
    let total = hist.reduce(0, +)
    let target = Double(total) * pct
    var cum = 0.0
    for i in 0..<256 {
        cum += Double(hist[i])
        if cum >= target { return i }
    }
    return 255
}

// Auto Levels: stretch the 0.5-99.5 percentile luminance range to 0..1.
func autoLevelsCurve(_ hist: [Int]) -> [[Double]] {
    let lo = percentileIndex(hist, 0.005)
    let hi = percentileIndex(hist, 0.995)
    if hi - lo < 10 { return [] }
    var points: [[Double]] = []
    if lo > 2 { points.append([Double(lo) / 255, 0.02]) }
    if hi < 253 { points.append([Double(hi) / 255, 0.98]) }
    return points
}

func autoContrastCurve() -> [[Double]] {
    [[0.25, 0.18], [0.75, 0.82]]
}

func channelMean(_ hist: [Int]) -> Double {
    var sum = 0.0, count = 0.0
    for i in 0..<256 { sum += Double(hist[i]) * Double(i); count += Double(hist[i]) }
    return count > 0 ? sum / count : 128
}

// Auto White Balance via the grey-world assumption: temperature and tint
// that push the channel means toward equality.
func autoWhiteBalance(r: [Int], g: [Int], b: [Int]) -> (temperature: Double, tint: Double) {
    let mR = channelMean(r), mG = channelMean(g), mB = channelMean(b)
    let temp = max(-100, min(100, ((mB - mR) * 100) / 60))
    let tint = max(-100, min(100, (mG - (mR + mB) / 2) * 5))
    return (temp.rounded(), tint.rounded())
}

// R, G, B histograms of a downsampled sRGB image, for Auto White Balance.
func channelHistograms(url: URL, maxWidth: Int = 512) throws -> (r: [Int], g: [Int], b: [Int]) {
    let image = try ImagePipeline.decode(url)
    let dw = min(image.width, maxWidth)
    let dh = max(1, Int((Double(image.height) * Double(dw) / Double(image.width)).rounded()))
    var r = [Int](repeating: 0, count: 256)
    var g = [Int](repeating: 0, count: 256)
    var b = [Int](repeating: 0, count: 256)
    for y in 0..<dh {
        let sy = min(image.height - 1, Int(Double(y) * Double(image.height) / Double(dh)))
        for x in 0..<dw {
            let sx = min(image.width - 1, Int(Double(x) * Double(image.width) / Double(dw)))
            let j = (sy * image.width + sx) * 4
            r[Int(image.pixels[j])] += 1
            g[Int(image.pixels[j + 1])] += 1
            b[Int(image.pixels[j + 2])] += 1
        }
    }
    return (r, g, b)
}

// MARK: - Theme records (schema v1)

// One TOML file per theme under ~/.config/omacosy/themes/ (schema 1's JSON
// spelling is still read, and a save or `theme migrate` converts it). The
// typed fields are the v1 schema of the plan; `raw` keeps the document as
// parsed, so keys this build does not know survive a load -> save
// round-trip untouched. Writing is canonical: sorted keys, one
// deterministic spelling per value, one trailing newline. `id` is
// immutable -- a rename edits `name` only.

struct ThemeError: Error { let message: String }

struct Extended {
    var accent: String
    var cursor: String
    var selectionForeground: String
    var selectionBackground: String
    // Omacosy-UI-ONLY overrides, keyed by role: background, pill, muted,
    // label, accent, ring, red, green, yellow. Applied verbatim by barRoles /
    // materialise and read by NO terminal writer, so recolouring Omacosy's own
    // chrome never moves the palette the terminal tools use. Unset = derive.
    var ui: [String: String] = [:]
    // An explicit operator colour, pinned by the Theme Studio's Operator
    // swatch. Unset = derive the syntax role from the palette.
    var operatorPin: String? = nil
    // The other base syntax roles, pinned by the Syntax row's swatches:
    // keyword, function, string, number, type, variable, property, comment,
    // punctuation. Unset = the role's palette slot.
    var syntax: [String: String] = [:]

    // Engine rule: when absent, these derive from the palette.
    static func defaults(for colors: [String]) -> Extended {
        Extended(accent: colors[4], cursor: colors[7],
                 selectionForeground: colors[0], selectionBackground: colors[7])
    }
}

struct ThemeWallpaper {
    var path: String?
    var source = "local"
    var wallhaven: [String: Any]?
    var media: String?
    var blur = false
    var edited = false
    // The picture-editor recipe (filters, curve, crop), stored so reopening
    // an edition restores the sliders. A schema-preserving addition: opaque
    // here, round-tripped byte-stable, and validated only as an object.
    var filters: [String: Any]?
}

struct Palette16 {
    var method: String
    var mode = "auto"
    var resolvedMode = "dark"
    var colors: [String]
    var extended: Extended
    var locked: [Int] = []
    var adjustments = Adjustments()
    var curve: [[Double]] = []
    // How variants within a syntax family are coloured: classic (the shipped
    // bindings), grouped (one colour per family), neighboring (close shades)
    // or expressive (wider shades).
    var syntax = "classic"
}

struct Theme {
    static let defaultTerminals = ["ghostty", "btop", "nvim", "lazygit", "fastfetch",
                                   "yazi", "bat", "delta", "fzf", "tmux"]

    var schema = 1
    var id: String
    var name: String
    var primary = false
    var created: String?
    var updated: String?
    var wallpaper = ThemeWallpaper()
    var palette: Palette16
    var appOverrides: [String: [String: String]] = [:]
    var toolOpacity: Int?   // 0...100; nil = follow the machine default
    var terminals = Theme.defaultTerminals
    var favorite = false
    var raw: [String: Any] = [:]
}

func isThemeID(_ value: String) -> Bool {
    !value.isEmpty && value.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil
}

// "Sunset Drive (Night)" -> "sunset-drive-night"; the base of a new id.
func slugify(_ name: String) -> String {
    var out = ""
    var pendingDash = false
    for ch in name.lowercased() {
        if (ch.isASCII && ch.isLetter) || (ch.isASCII && ch.isNumber) {
            if pendingDash && !out.isEmpty { out.append("-") }
            out.append(ch)
            pendingDash = false
        } else {
            pendingDash = true
        }
    }
    return out.isEmpty ? "theme" : out
}

func isoNow() -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter.string(from: Date())
}

// MARK: - Importing a foreign palette (Phase 9)

// Which reader theme import uses: `--format` first, then the content (our
// record in either spelling, a base16 scheme, a flat omarchy colors.toml),
// then the file extension.
func importFormat(_ flag: String?, path: String?, data: Data) throws -> String {
    if let flag {
        guard ["json", "toml", "colors-toml", "base16"].contains(flag) else {
            throw ThemeError(message: "--format must be json, toml, colors-toml or base16")
        }
        return flag
    }
    let ext = path.map { ($0 as NSString).pathExtension.lowercased() }
    if let text = String(data: data, encoding: .utf8) {
        if text.contains("\"schema\"") { return "json" }
        if text.range(of: "(?m)^\\s*schema\\s*=", options: .regularExpression) != nil { return "toml" }
        if text.range(of: "(?m)^\\s*base0[0-9a-fA-F]\\s*:", options: .regularExpression) != nil { return "base16" }
        if text.range(of: "(?m)^\\s*(background|color0)\\s*=", options: .regularExpression) != nil { return "colors-toml" }
    }
    if ext == "toml" { return "colors-toml" }
    if ext == "yaml" || ext == "yml" { return "base16" }
    return "json"
}

// A flat omarchy colors.toml (background, foreground, color0..color15, the
// selection pair, accent and cursor). Missing ANSI slots fall back to the
// background/foreground so a sparse file still imports. `mode` is ours:
// auto (default), dark or light, so a light-looking palette can declare a
// dark terminal theme.
func parseColorsToml(_ data: Data, label: String) throws -> (colors: [String], extended: Extended, mode: String) {
    guard let text = String(data: data, encoding: .utf8) else {
        throw ThemeError(message: "\(label): not valid UTF-8")
    }
    var map: [String: String] = [:]
    var mode = "auto"
    for raw in text.split(separator: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { continue }
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
        let value = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'\t"))
        let clean = value.split(separator: " ").first.map(String.init) ?? value
        if key == "mode" {
            let m = clean.lowercased()
            if ["auto", "dark", "light"].contains(m) { mode = m }
            continue
        }
        guard let hex = normalizedColorHex(clean) else { continue }
        map[key] = hex
    }
    guard let bg = map["background"], let fg = map["foreground"] else {
        throw ThemeError(message: "\(label): colors.toml needs background and foreground")
    }
    var colors: [String] = []
    for i in 0..<16 {
        if let c = map["color\(i)"] { colors.append(c) }
        else if i == 0 { colors.append(bg) }
        else if i == 7 { colors.append(fg) }
        else if i == 8 { colors.append(ColorMath.darkened(fg, 50)) }
        else { colors.append(fg) }
    }
    let extended = Extended(accent: map["accent"] ?? colors[4],
                            cursor: map["cursor"] ?? colors[7],
                            selectionForeground: map["selection_foreground"] ?? bg,
                            selectionBackground: map["selection_background"] ?? fg)
    return (colors, extended, mode)
}

// A base16 scheme (base00..base0F), mapped to the 16 ANSI slots the way
// base16-shell does, so an imported community scheme lands where a terminal
// expects it. Reads the flat `base0A: "#rrggbb"` lines; no full YAML parser.
func parseBase16(_ data: Data, label: String) throws -> (colors: [String], extended: Extended, mode: String) {
    guard let text = String(data: data, encoding: .utf8) else {
        throw ThemeError(message: "\(label): not valid UTF-8")
    }
    var map: [String: String] = [:]
    for raw in text.split(separator: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { continue }
        let parts = line.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let key = String(parts[0]).trimmingCharacters(in: .whitespaces).lowercased()
        let value = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'\t"))
        guard let hex = normalizedColorHex(value) else { continue }
        map[key] = hex
    }
    func base(_ digit: String) -> String? { map["base0" + digit.lowercased()] }
    guard let b00 = base("0"), let b05 = base("5") else {
        throw ThemeError(message: "\(label): base16 needs base00..base0F")
    }
    let order = ["0", "8", "b", "a", "d", "e", "c", "5",
                 "3", "8", "b", "a", "d", "e", "c", "7"]
    let colors = order.map { base($0) ?? b05 }
    let extended = Extended(accent: base("d") ?? colors[4],
                            cursor: base("5") ?? b05,
                            selectionForeground: b00,
                            selectionBackground: base("2") ?? base("3") ?? b05)
    return (colors, extended, "auto")
}

// An imported palette becomes a theme like any other. An explicit `mode`
// wins; auto falls back to the background's luminance. The method is left as
// "import".
func themeFromPalette(_ palette: (colors: [String], extended: Extended, mode: String),
                      id: String, name: String) -> Theme {
    let mode = ["auto", "dark", "light"].contains(palette.mode) ? palette.mode : "auto"
    let light = mode == "light"
        || (mode == "auto" && ColorMath.relativeLuminance(palette.colors[0]) > 0.5)
    let resolvedMode = light ? "light" : "dark"
    var theme = Theme(id: id, name: name,
                      palette: Palette16(method: "import", mode: mode, resolvedMode: resolvedMode,
                                         colors: palette.colors, extended: palette.extended))
    theme.created = isoNow()
    theme.updated = theme.created
    return theme
}

// "#abc" and "AABBCC" normalise to "#aabbcc"; anything else is nil.
func normalizedColorHex(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    if !s.hasPrefix("#") { s = "#" + s }
    guard ColorMath.isHexColor(s) else { return nil }
    if s.count == 4 {
        let digits = Array(s.dropFirst())
        s = "#" + digits.map { "\($0)\($0)" }.joined()
    }
    return s
}

// JSONSerialization hands back NSNumber for every number. objCType "c" is
// a boolean (the shared CFBoolean singletons); only JSON booleans get it.
enum JSONField {
    static func bool(_ value: Any?) -> Bool? {
        guard let n = value as? NSNumber, String(cString: n.objCType) == "c" else { return nil }
        return n.boolValue
    }
    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, String(cString: n.objCType) != "c" else { return nil }
        return n.doubleValue
    }
    static func int(_ value: Any?) -> Int? {
        guard let d = number(value), d.rounded() == d else { return nil }
        return Int(d)
    }
    static func string(_ value: Any?) -> String? { value as? String }
    static func dict(_ value: Any?) -> [String: Any]? { value as? [String: Any] }
    static func array(_ value: Any?) -> [Any]? { value as? [Any] }
}

func jsonTopLevel(_ data: Data, label: String) throws -> [String: Any] {
    let object: Any
    do { object = try JSONSerialization.jsonObject(with: data) }
    catch { throw ThemeError(message: "\(label): not valid JSON (\(error.localizedDescription))") }
    guard let top = object as? [String: Any] else {
        throw ThemeError(message: "\(label): the top level must be a JSON object")
    }
    return top
}

extension Theme {
    // Both spellings read through the same door: the top level is a JSON
    // object or a TOML document, and every typed field on top of it is the
    // same.
    static func parse(_ data: Data, label: String) throws -> Theme {
        try parse(try themeTopLevel(data, label: label), label: label)
    }

    static func parse(_ top: [String: Any], label: String) throws -> Theme {
        func bad(_ what: String) throws -> Never {
            throw ThemeError(message: "\(label): \(what)")
        }

        guard let schema = JSONField.int(top["schema"]) else {
            try bad("missing or non-numeric \"schema\" (expected 1)")
        }
        guard schema == 1 else {
            try bad("unsupported \"schema\" \(schema); this build understands schema 1")
        }
        guard let id = JSONField.string(top["id"]) else { try bad("missing \"id\"") }
        guard isThemeID(id) else { try bad("\"id\" must match [a-z0-9-]+ (got \"\(id)\")") }
        guard let name = JSONField.string(top["name"]),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            try bad("\"name\" must be a non-empty string")
        }

        guard let paletteObj = JSONField.dict(top["palette"]) else { try bad("missing \"palette\"") }
        guard let method = JSONField.string(paletteObj["method"]), isThemeID(method) else {
            try bad("\"palette.method\" must match [a-z0-9-]+")
        }
        guard let rawColors = JSONField.array(paletteObj["colors"]) else {
            try bad("\"palette.colors\" must be an array of 16 hex colours")
        }
        guard rawColors.count == 16 else {
            try bad("\"palette.colors\" holds \(rawColors.count) colours; exactly 16 are required")
        }
        var colors: [String] = []
        for (i, item) in rawColors.enumerated() {
            guard let s = JSONField.string(item), let hex = normalizedColorHex(s) else {
                try bad("\"palette.colors[\(i)]\" is not a hex colour")
            }
            colors.append(hex)
        }

        let mode = JSONField.string(paletteObj["mode"]) ?? "auto"
        guard ["auto", "dark", "light"].contains(mode) else {
            try bad("\"palette.mode\" must be auto, dark or light (got \"\(mode)\")")
        }
        let resolvedMode = JSONField.string(paletteObj["resolvedMode"]) ?? (mode == "light" ? "light" : "dark")
        guard ["dark", "light"].contains(resolvedMode) else {
            try bad("\"palette.resolvedMode\" must be dark or light (got \"\(resolvedMode)\")")
        }
        let syntax = JSONField.string(paletteObj["syntax"]) ?? "classic"
        guard ["classic", "grouped", "neighboring", "expressive"].contains(syntax) else {
            try bad("\"palette.syntax\" must be classic, grouped, neighboring or expressive (got \"\(syntax)\")")
        }

        var extended = Extended.defaults(for: colors)
        if let extObj = JSONField.dict(paletteObj["extended"]) {
            func colour(_ key: String, _ fallback: String) throws -> String {
                guard let value = extObj[key] else { return fallback }
                guard let s = JSONField.string(value), let hex = normalizedColorHex(s) else {
                    try bad("\"palette.extended.\(key)\" is not a hex colour")
                }
                return hex
            }
            extended.accent = try colour("accent", extended.accent)
            extended.cursor = try colour("cursor", extended.cursor)
            extended.selectionForeground = try colour("selection_foreground", extended.selectionForeground)
            extended.selectionBackground = try colour("selection_background", extended.selectionBackground)
            if let value = extObj["operator"] {
                guard let s = JSONField.string(value), let hex = normalizedColorHex(s) else {
                    try bad("\"palette.extended.operator\" is not a hex colour")
                }
                extended.operatorPin = hex
            }
            // Omacosy-UI-only overrides: `ui_<role>`, and the bare
            // `background` (the earlier spelling of `ui_background`).
            for (k, v) in extObj {
                guard let s = JSONField.string(v), let hex = normalizedColorHex(s) else { continue }
                if k.hasPrefix("ui_") { extended.ui[String(k.dropFirst(3))] = hex }
                else if k.hasPrefix("syntax_") { extended.syntax[String(k.dropFirst(7))] = hex }
                else if k == "background" { extended.ui["background"] = hex }
            }
        } else if paletteObj["extended"] != nil && !(paletteObj["extended"] is NSNull) {
            try bad("\"palette.extended\" must be an object")
        }

        // `locked` is the v1 spelling; Aether's `lockedColors` is accepted as
        // indices or as 16 positional booleans, and normalised to `locked`.
        var locked: [Int] = []
        let lockedValue = paletteObj["locked"] ?? paletteObj["lockedColors"]
        if let value = lockedValue, !(value is NSNull) {
            guard let arr = JSONField.array(value) else {
                try bad("\"palette.locked\" must be an array of indices or booleans")
            }
            var indices: [Int] = []
            if let first = arr.first, JSONField.bool(first) != nil {
                for (i, item) in arr.enumerated() where JSONField.bool(item) == true { indices.append(i) }
            } else {
                for item in arr {
                    guard let i = JSONField.int(item), i >= 0, i < 16 else {
                        try bad("\"palette.locked\" indices must be whole numbers 0...15")
                    }
                    indices.append(i)
                }
            }
            locked = Array(Set(indices)).sorted()
        }

        var adjustments = Adjustments()
        if let adjObj = JSONField.dict(paletteObj["adjustments"]) {
            func number(_ key: String) throws -> Double? {
                guard let value = adjObj[key] else { return nil }
                guard let d = JSONField.number(value) else {
                    throw ThemeError(message: "\(label): \"palette.adjustments.\(key)\" must be a number")
                }
                return d
            }
            if let v = try number("vibrance") { adjustments.vibrance = v }
            if let v = try number("saturation") { adjustments.saturation = v }
            if let v = try number("contrast") { adjustments.contrast = v }
            if let v = try number("brightness") { adjustments.brightness = v }
            if let v = try number("shadows") { adjustments.shadows = v }
            if let v = try number("highlights") { adjustments.highlights = v }
            if let v = try number("hueShift") { adjustments.hueShift = v }
            if let v = try number("temperature") { adjustments.temperature = v }
            if let v = try number("tint") { adjustments.tint = v }
            if let v = try number("blackPoint") { adjustments.blackPoint = v }
            if let v = try number("whitePoint") { adjustments.whitePoint = v }
            if let v = try number("gamma") { adjustments.gamma = v }
        } else if paletteObj["adjustments"] != nil && !(paletteObj["adjustments"] is NSNull) {
            try bad("\"palette.adjustments\" must be an object")
        }

        var curve: [[Double]] = []
        if let value = paletteObj["curve"], !(value is NSNull) {
            guard let arr = JSONField.array(value) else {
                try bad("\"palette.curve\" must be an array of [x, y] points")
            }
            for (i, item) in arr.enumerated() {
                guard let pair = JSONField.array(item), pair.count == 2,
                      let x = JSONField.number(pair[0]), let y = JSONField.number(pair[1]) else {
                    try bad("\"palette.curve[\(i)]\" must be an [x, y] pair of numbers")
                }
                guard x >= 0, x <= 1, y >= 0, y <= 1 else {
                    try bad("\"palette.curve[\(i)]\" must lie inside 0...1")
                }
                if let last = curve.last, x <= last[0] {
                    try bad("\"palette.curve\" x values must strictly increase")
                }
                curve.append([x, y])
            }
        }

        var wallpaper = ThemeWallpaper()
        if let value = top["wallpaper"], !(value is NSNull) {
            guard let wallObj = JSONField.dict(value) else { try bad("\"wallpaper\" must be an object") }
            if let v = wallObj["path"], !(v is NSNull) {
                guard let s = JSONField.string(v) else { try bad("\"wallpaper.path\" must be a string") }
                wallpaper.path = s
            }
            if let v = wallObj["source"] {
                guard let s = JSONField.string(v), ["local", "wallhaven", "stock"].contains(s) else {
                    try bad("\"wallpaper.source\" must be local, wallhaven or stock")
                }
                wallpaper.source = s
            }
            if let v = wallObj["wallhaven"], !(v is NSNull) {
                guard let d = JSONField.dict(v) else { try bad("\"wallpaper.wallhaven\" must be an object") }
                wallpaper.wallhaven = d
            }
            if let v = wallObj["media"], !(v is NSNull) {
                guard let s = JSONField.string(v), !s.isEmpty, !s.contains("/"), !s.contains("..") else {
                    try bad("\"wallpaper.media\" must be a bare filename")
                }
                wallpaper.media = s
            }
            if let v = wallObj["blur"] {
                guard let b = JSONField.bool(v) else { try bad("\"wallpaper.blur\" must be true or false") }
                wallpaper.blur = b
            }
            if let v = wallObj["edited"] {
                guard let b = JSONField.bool(v) else { try bad("\"wallpaper.edited\" must be true or false") }
                wallpaper.edited = b
            }
            if let v = wallObj["filters"], !(v is NSNull) {
                guard let d = JSONField.dict(v) else { try bad("\"wallpaper.filters\" must be an object") }
                wallpaper.filters = d
            }
        }

        var appOverrides: [String: [String: String]] = [:]
        if let value = top["appOverrides"], !(value is NSNull) {
            guard let obj = JSONField.dict(value) else { try bad("\"appOverrides\" must be an object") }
            for (app, roles) in obj {
                guard let roleObj = JSONField.dict(roles) else {
                    try bad("\"appOverrides.\(app)\" must be an object of role -> colour")
                }
                var out: [String: String] = [:]
                for (role, colour) in roleObj {
                    guard let s = JSONField.string(colour), let hex = normalizedColorHex(s) else {
                        try bad("\"appOverrides.\(app).\(role)\" is not a hex colour")
                    }
                    out[role] = hex
                }
                appOverrides[app] = out
            }
        }

        var toolOpacity: Int? = nil
        if let value = top["toolOpacity"], !(value is NSNull) {
            guard let n = JSONField.number(value), n == n.rounded(), n >= 0, n <= 100 else {
                try bad("\"toolOpacity\" must be a whole number from 0 to 100")
            }
            toolOpacity = Int(n)
        }

        var terminals = Theme.defaultTerminals
        if let value = top["terminals"] {
            guard let arr = JSONField.array(value) else { try bad("\"terminals\" must be an array of names") }
            var out: [String] = []
            for (i, item) in arr.enumerated() {
                guard let s = JSONField.string(item), !s.isEmpty else {
                    try bad("\"terminals[\(i)]\" must be a non-empty string")
                }
                out.append(s)
            }
            terminals = out
        }

        var primary = false
        if let v = top["primary"] {
            guard let b = JSONField.bool(v) else { try bad("\"primary\" must be true or false") }
            primary = b
        }
        var favorite = false
        if let v = top["favorite"] {
            guard let b = JSONField.bool(v) else { try bad("\"favorite\" must be true or false") }
            favorite = b
        }
        let created = top["created"].flatMap { JSONField.string($0) }
        let updated = top["updated"].flatMap { JSONField.string($0) }

        return Theme(schema: schema, id: id, name: name, primary: primary,
                     created: created, updated: updated,
                     wallpaper: wallpaper,
                     palette: Palette16(method: method, mode: mode, resolvedMode: resolvedMode,
                                           colors: colors, extended: extended, locked: locked,
                                           adjustments: adjustments, curve: curve, syntax: syntax),
                     appOverrides: appOverrides, toolOpacity: toolOpacity,
                     terminals: terminals, favorite: favorite, raw: top)
    }
}

private func jsonOrNull(_ value: String?) -> Any {
    value.map { $0 as Any } ?? NSNull()
}

// MARK: - TOML

// The canonical theme writer is hand-rolled, like the JSON writer before
// it, because JSONSerialization prints a parsed 0.18 back as
// 0.17999999999999999 and these records are read by people. Swift's Double
// description is the shortest round-trip form, so the file stays clean and
// still lossless. Output is canonical: sorted keys, a table's own values
// before any subtable header, one deterministic spelling per value, one
// trailing newline, so re-saving an unchanged record does not move a byte.
// TOML has no null: a null value is omitted, and a null inside an array is
// an error rather than a silently shorter array.
private func tomlQuoted(_ value: String) -> String {
    var out = "\""
    for scalar in value.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if scalar.value < 0x20 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    return out + "\""
}

// Bare when TOML allows it, quoted otherwise, so an app id or an unknown
// key with a dot or a space still round-trips.
private func tomlKey(_ key: String) -> String {
    let bare = key.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    return bare ? key : tomlQuoted(key)
}

// TOML forbids leading zeros in an exponent, so `5e-05` prints as `5e-5`.
private func tomlDouble(_ value: Double) -> String {
    if value.isNaN { return "nan" }
    if value.isInfinite { return value < 0 ? "-inf" : "inf" }
    let text = "\(value)"
    guard let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) else { return text }
    var exponent = String(text[text.index(after: e)...])
    var sign = ""
    if exponent.hasPrefix("+") || exponent.hasPrefix("-") {
        sign = String(exponent.removeFirst())
    }
    while exponent.count > 1 && exponent.hasPrefix("0") { exponent.removeFirst() }
    return String(text[..<e]) + "e" + sign + exponent
}

private func tomlNumber(_ number: NSNumber) -> String {
    let type = String(cString: number.objCType)
    if type == "c" || type == "B" { return number.boolValue ? "true" : "false" }
    if type == "d" || type == "f" { return tomlDouble(number.doubleValue) }
    return number.stringValue
}

private func tomlValue(_ value: Any) throws -> String? {
    switch value {
    case let number as NSNumber:
        return tomlNumber(number)
    case let string as String:
        return tomlQuoted(string)
    case is NSNull:
        return nil
    case let array as [Any]:
        var parts: [String] = []
        for item in array {
            guard let rendered = try tomlValue(item) else {
                throw ThemeError(message: "the record holds a null inside an array, which TOML cannot express")
            }
            parts.append(rendered)
        }
        return "[" + parts.joined(separator: ", ") + "]"
    case let object as [String: Any]:
        var parts: [String] = []
        for key in object.keys.sorted() {
            guard let rendered = try tomlValue(object[key]!) else { continue }
            parts.append(tomlKey(key) + " = " + rendered)
        }
        return "{" + (parts.isEmpty ? "" : " " + parts.joined(separator: ", ") + " ") + "}"
    default:
        throw ThemeError(message: "cannot encode a \(type(of: value)) as TOML")
    }
}

// A table's own values come before its subtables, and both sort; that is
// what makes the output canonical.
private func tomlBody(_ object: [String: Any], path: [String]) throws -> String {
    var own: [String] = []
    var children: [String] = []
    for key in object.keys.sorted() {
        let value = object[key]!
        if let dict = value as? [String: Any], !dict.isEmpty {
            let childPath = path + [key]
            let body = try tomlBody(dict, path: childPath)
            let header = "[" + childPath.map(tomlKey).joined(separator: ".") + "]"
            children.append(body.isEmpty ? header : header + "\n" + body)
        } else {
            guard let rendered = try tomlValue(value) else { continue }
            own.append(tomlKey(key) + " = " + rendered)
        }
    }
    var text = own.joined(separator: "\n")
    for child in children {
        if !text.isEmpty { text += "\n" }
        text += "\n" + child
    }
    return text
}

private func tomlRendered(_ object: [String: Any]) throws -> String {
    try tomlBody(object, path: [])
}

// The reader understands the shapes the writer emits plus the ordinary
// hand-editing freedoms: comments, dotted keys, literal strings, arrays
// over several lines, inline tables, arrays of tables. Dates and
// multi-line strings are refused with a clear message rather than guessed.
private struct TomlReader {
    private let chars: [Character]
    private var index = 0

    init(text: String) { chars = Array(text) }

    func error(_ message: String) -> ThemeError {
        var line = 1
        for c in chars[..<min(index, chars.count)] where c == "\n" { line += 1 }
        return ThemeError(message: "line \(line): \(message)")
    }

    var atEnd: Bool { index >= chars.count }

    func peek(_ offset: Int = 0) -> Character? {
        let i = index + offset
        return i < chars.count ? chars[i] : nil
    }

    mutating func advance() { index += 1 }

    mutating func skipInlineWhitespace() {
        while let c = peek(), c == " " || c == "\t" { advance() }
    }

    mutating func skipToEndOfLine() {
        while let c = peek(), c != "\n" { advance() }
    }

    mutating func skipWhitespaceAndComments() {
        while let c = peek() {
            if c == " " || c == "\t" || c == "\n" || c == "\r" { advance() }
            else if c == "#" { skipToEndOfLine() }
            else { break }
        }
    }

    mutating func expect(_ c: Character) throws {
        guard peek() == c else { throw error("expected \"\(c)\"") }
        advance()
    }

    mutating func endOfLine() throws {
        skipInlineWhitespace()
        if peek() == "#" { skipToEndOfLine() }
        guard atEnd || peek() == "\n" || peek() == "\r" else {
            throw error("unexpected characters after a value")
        }
    }

    mutating func readBareKey() throws -> String {
        var out = ""
        while let c = peek(),
              c.isASCII && (c.isLetter || c.isNumber || c == "_" || c == "-") {
            out.append(c)
            advance()
        }
        guard !out.isEmpty else { throw error("expected a key") }
        return out
    }

    mutating func readBasicString() throws -> String {
        try expect("\"")
        if peek() == "\"" && peek(1) == "\"" {
            throw error("multi-line strings are not understood")
        }
        var out = ""
        while let c = peek() {
            if c == "\"" { advance(); return out }
            if c == "\\" {
                advance()
                guard let e = peek() else { throw error("unfinished escape") }
                advance()
                switch e {
                case "b": out.append("\u{08}")
                case "t": out.append("\t")
                case "n": out.append("\n")
                case "f": out.append("\u{0C}")
                case "r": out.append("\r")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "u", "U":
                    let width = e == "u" ? 4 : 8
                    var hex = ""
                    for _ in 0..<width {
                        guard let h = peek(), h.isHexDigit else { throw error("bad \\\(e) escape") }
                        hex.append(h)
                        advance()
                    }
                    guard let value = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(value) else {
                        throw error("bad \\\(e) escape")
                    }
                    out.unicodeScalars.append(scalar)
                default: throw error("unknown escape \\\(e)")
                }
                continue
            }
            if c == "\n" { throw error("unfinished string") }
            out.append(c)
            advance()
        }
        throw error("unfinished string")
    }

    mutating func readLiteralString() throws -> String {
        try expect("'")
        if peek() == "'" && peek(1) == "'" {
            throw error("multi-line strings are not understood")
        }
        var out = ""
        while let c = peek() {
            if c == "'" { advance(); return out }
            if c == "\n" { throw error("unfinished string") }
            out.append(c)
            advance()
        }
        throw error("unfinished string")
    }

    mutating func readKey() throws -> String {
        if peek() == "\"" { return try readBasicString() }
        if peek() == "'" { return try readLiteralString() }
        return try readBareKey()
    }

    mutating func readKeyPath() throws -> [String] {
        var path = [try readKey()]
        while true {
            skipInlineWhitespace()
            guard peek() == "." else { break }
            advance()
            skipInlineWhitespace()
            path.append(try readKey())
        }
        return path
    }

    mutating func readValue() throws -> Any {
        guard let c = peek() else { throw error("expected a value") }
        if c == "\"" { return try readBasicString() }
        if c == "'" { return try readLiteralString() }
        if c == "[" { return try readArray() }
        if c == "{" { return try readInlineTable() }
        var token = ""
        while let t = peek(), ![" ", "\t", "\n", "\r", ",", "]", "}", "#"].contains(t) {
            token.append(t)
            advance()
        }
        guard !token.isEmpty else { throw error("expected a value") }
        if token == "true" { return true }
        if token == "false" { return false }
        guard let number = tomlBareNumber(token) else {
            throw error("unsupported value \"\(token)\" (strings, numbers, booleans, arrays and inline tables are understood)")
        }
        return number
    }

    mutating func readArray() throws -> [Any] {
        try expect("[")
        var out: [Any] = []
        while true {
            skipWhitespaceAndComments()
            if peek() == "]" { advance(); return out }
            out.append(try readValue())
            skipWhitespaceAndComments()
            if peek() == "," { advance(); continue }
            try expect("]")
            return out
        }
    }

    mutating func readInlineTable() throws -> [String: Any] {
        try expect("{")
        var out: [String: Any] = [:]
        while true {
            skipWhitespaceAndComments()
            if peek() == "}" { advance(); return out }
            let path = try readKeyPath()
            skipInlineWhitespace()
            try expect("=")
            skipInlineWhitespace()
            let value = try readValue()
            try assign(path, value, into: &out)
            skipWhitespaceAndComments()
            if peek() == "," { advance(); continue }
            try expect("}")
            return out
        }
    }

    // A dotted key path lands inside the current table; an array of tables
    // ([[x]]) takes the value in its most recent element, matching TOML.
    mutating func assign(_ path: [String], _ value: Any, into table: inout [String: Any]) throws {
        guard let first = path.first else { throw error("empty key") }
        if path.count == 1 {
            guard table[first] == nil else { throw error("duplicate key \"\(first)\"") }
            table[first] = value
            return
        }
        let rest = Array(path.dropFirst())
        if var child = table[first] as? [String: Any] {
            try assign(rest, value, into: &child)
            table[first] = child
        } else if var rows = table[first] as? [Any], var last = rows.last as? [String: Any] {
            try assign(rest, value, into: &last)
            rows[rows.count - 1] = last
            table[first] = rows
        } else if table[first] == nil {
            var child: [String: Any] = [:]
            try assign(rest, value, into: &child)
            table[first] = child
        } else {
            throw error("cannot redefine \"\(first)\"")
        }
    }

    mutating func ensureTable(_ path: [String], in table: inout [String: Any]) throws {
        guard let first = path.first else { return }
        if path.count == 1 {
            if let existing = table[first], !(existing is [String: Any]) {
                throw error("cannot redefine \"\(first)\" as a table")
            }
            if table[first] == nil { table[first] = [String: Any]() }
            return
        }
        let rest = Array(path.dropFirst())
        if var child = table[first] as? [String: Any] {
            try ensureTable(rest, in: &child)
            table[first] = child
        } else if var rows = table[first] as? [Any], var last = rows.last as? [String: Any] {
            try ensureTable(rest, in: &last)
            rows[rows.count - 1] = last
            table[first] = rows
        } else if table[first] == nil {
            var child: [String: Any] = [:]
            try ensureTable(rest, in: &child)
            table[first] = child
        } else {
            throw error("cannot redefine \"\(first)\" as a table")
        }
    }

    mutating func appendArrayOfTables(_ path: [String], in table: inout [String: Any]) throws {
        guard let first = path.first else { return }
        if path.count == 1 {
            if table[first] == nil { table[first] = [Any]() }
            guard var rows = table[first] as? [Any] else {
                throw error("cannot redefine \"\(first)\" as an array of tables")
            }
            rows.append([String: Any]())
            table[first] = rows
            return
        }
        let rest = Array(path.dropFirst())
        if var child = table[first] as? [String: Any] {
            try appendArrayOfTables(rest, in: &child)
            table[first] = child
        } else if table[first] == nil {
            var child: [String: Any] = [:]
            try appendArrayOfTables(rest, in: &child)
            table[first] = child
        } else {
            throw error("cannot redefine \"\(first)\"")
        }
    }

    mutating func read() throws -> [String: Any] {
        var root: [String: Any] = [:]
        var tablePath: [String] = []
        while true {
            skipWhitespaceAndComments()
            if atEnd { return root }
            if peek() == "[" {
                advance()
                if peek() == "[" {
                    advance()
                    let path = try readKeyPath()
                    try expect("]")
                    try expect("]")
                    try appendArrayOfTables(path, in: &root)
                    tablePath = path
                } else {
                    let path = try readKeyPath()
                    try expect("]")
                    try ensureTable(path, in: &root)
                    tablePath = path
                }
                try endOfLine()
            } else {
                let path = try readKeyPath()
                skipInlineWhitespace()
                try expect("=")
                skipInlineWhitespace()
                let value = try readValue()
                try assign(tablePath + path, value, into: &root)
                try endOfLine()
            }
        }
    }
}

// A bare TOML scalar: booleans are handled before this is reached, a
// number is an integer unless it has a fraction or an exponent.
private func tomlBareNumber(_ token: String) -> Any? {
    let clean = token.replacingOccurrences(of: "_", with: "")
    switch clean {
    case "inf", "+inf": return Double.infinity
    case "-inf": return -Double.infinity
    case "nan", "+nan", "-nan": return Double.nan
    default: break
    }
    if clean.contains(".") || clean.lowercased().contains("e") {
        return Double(clean)
    }
    return Int(clean)
}

func tomlTopLevel(_ data: Data, label: String) throws -> [String: Any] {
    guard let text = String(data: data, encoding: .utf8) else {
        throw ThemeError(message: "\(label): not valid UTF-8")
    }
    var reader = TomlReader(text: text)
    do { return try reader.read() }
    catch let e as ThemeError { throw ThemeError(message: "\(label): not valid TOML (\(e.message))") }
}

// A theme record's bytes, whatever their spelling: JSON (what schema 1
// shipped as) or TOML (what this build writes). The file's extension and
// first byte, in that order, decide the reader, so a legacy file with no
// extension hint still reads.
func themeTopLevel(_ data: Data, label: String) throws -> [String: Any] {
    if (label as NSString).pathExtension.lowercased() == "toml" {
        return try tomlTopLevel(data, label: label)
    }
    if let first = data.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0a && $0 != 0x0d }),
       first == 0x7b {   // "{"
        return try jsonTopLevel(data, label: label)
    }
    if let text = String(data: data, encoding: .utf8),
       (text.range(of: "(?m)^\\s*([A-Za-z0-9_.-]+|\"[^\"]*\"|'[^']*')\\s*=", options: .regularExpression) != nil
        || text.range(of: "(?m)^\\s*\\[", options: .regularExpression) != nil) {
        return try tomlTopLevel(data, label: label)
    }
    return try jsonTopLevel(data, label: label)
}

extension Theme {
    func canonicalObject() -> [String: Any] {
        var out = raw
        out["schema"] = schema
        out["id"] = id
        out["name"] = name
        out["primary"] = primary
        if let created { out["created"] = created }
        if let updated { out["updated"] = updated }
        out["favorite"] = favorite
        out["terminals"] = terminals
        out["appOverrides"] = appOverrides
        if let toolOpacity { out["toolOpacity"] = toolOpacity } else { out.removeValue(forKey: "toolOpacity") }

        var wall = JSONField.dict(raw["wallpaper"]) ?? [:]
        wall["path"] = jsonOrNull(wallpaper.path)
        wall["source"] = wallpaper.source
        wall["media"] = jsonOrNull(wallpaper.media)
        wall["blur"] = wallpaper.blur
        wall["edited"] = wallpaper.edited
        if let filters = wallpaper.filters { wall["filters"] = filters }
        else { wall.removeValue(forKey: "filters") }
        if let wallhaven = wallpaper.wallhaven { wall["wallhaven"] = wallhaven }
        out["wallpaper"] = wall

        var pal = JSONField.dict(raw["palette"]) ?? [:]
        pal["method"] = palette.method
        pal["mode"] = palette.mode
        pal["resolvedMode"] = palette.resolvedMode
        pal["syntax"] = palette.syntax
        pal["colors"] = palette.colors
        var ext = JSONField.dict(pal["extended"]) ?? [:]
        ext["accent"] = palette.extended.accent
        ext["cursor"] = palette.extended.cursor
        ext["selection_foreground"] = palette.extended.selectionForeground
        ext["selection_background"] = palette.extended.selectionBackground
        if let op = palette.extended.operatorPin { ext["operator"] = op }
        else { ext.removeValue(forKey: "operator") }
        let staleUI = ext.keys.filter { $0.hasPrefix("ui_") || $0 == "background" }
        for k in staleUI { ext.removeValue(forKey: k) }
        for (role, hex) in palette.extended.ui { ext["ui_\(role)"] = hex }
        let staleSyntax = ext.keys.filter { $0.hasPrefix("syntax_") }
        for k in staleSyntax { ext.removeValue(forKey: k) }
        for (role, hex) in palette.extended.syntax { ext["syntax_\(role)"] = hex }
        pal["extended"] = ext
        pal["locked"] = palette.locked
        pal.removeValue(forKey: "lockedColors")
        var adj = JSONField.dict(pal["adjustments"]) ?? [:]
        adj["vibrance"] = palette.adjustments.vibrance
        adj["saturation"] = palette.adjustments.saturation
        adj["contrast"] = palette.adjustments.contrast
        adj["brightness"] = palette.adjustments.brightness
        adj["shadows"] = palette.adjustments.shadows
        adj["highlights"] = palette.adjustments.highlights
        adj["hueShift"] = palette.adjustments.hueShift
        adj["temperature"] = palette.adjustments.temperature
        adj["tint"] = palette.adjustments.tint
        adj["blackPoint"] = palette.adjustments.blackPoint
        adj["whitePoint"] = palette.adjustments.whitePoint
        adj["gamma"] = palette.adjustments.gamma
        pal["adjustments"] = adj
        pal["curve"] = palette.curve
        out["palette"] = pal
        return out
    }

    // Canonical bytes, ending in one newline: `theme show <id>` prints
    // exactly what is on disk, and re-saving an unchanged record does not
    // move a byte.
    func canonicalData() throws -> Data {
        do {
            return Data((try tomlRendered(canonicalObject()) + "\n").utf8)
        } catch let e as ThemeError {
            throw ThemeError(message: "theme \"\(id)\": \(e.message)")
        }
    }
}

// MARK: - Theme library

struct ThemeLibrary {
    let dir: URL
    let mediaDir: URL
    let materialisedDir: URL

    init() {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let config = env["OMACOSY_CONFIG_DIR"] ?? "\(home)/.config/omacosy"
        let state = env["OMACOSY_STATE_DIR"] ?? "\(home)/.local/state/omacosy"
        let data = env["OMACOSY_DATA_DIR"] ?? "\(home)/.local/share/omacosy"
        dir = URL(fileURLWithPath: env["OMACOSY_THEMES_DIR"] ?? "\(config)/themes")
        mediaDir = URL(fileURLWithPath: "\(data)/theme-media")
        materialisedDir = URL(fileURLWithPath: "\(state)/studio/materialised")
    }

    // The canonical record is `<id>.toml`. `<id>.json` is schema 1's
    // spelling: still read, converted on the first write, never written
    // again.
    func fileURL(id: String) -> URL { dir.appendingPathComponent("\(id).toml") }

    func legacyFileURL(id: String) -> URL { dir.appendingPathComponent("\(id).json") }

    func existingFileURL(id: String) -> URL? {
        let toml = fileURL(id: id)
        if FileManager.default.fileExists(atPath: toml.path) { return toml }
        let json = legacyFileURL(id: id)
        if FileManager.default.fileExists(atPath: json.path) { return json }
        return nil
    }

    func exists(id: String) -> Bool { existingFileURL(id: id) != nil }

    // A name is an edition's display identity; two editions sharing one is
    // confusing (the grid shows two identical cards), so the library refuses a
    // name another record already holds. Case-insensitive; `excluding` skips
    // the record being saved/renamed.
    func nameExists(_ name: String, excluding id: String?) -> Bool {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return false }
        var warnings: [String] = []
        return loadAll(warnings: &warnings).contains {
            $0.id != id && $0.name.lowercased() == target
        }
    }

    // Both spellings list; when a record has both, the TOML file is the
    // live one and the JSON copy is a leftover waiting to be migrated or
    // trashed.
    func recordFiles() -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil) else { return [] }
        let records = items.filter {
            ["toml", "json"].contains($0.pathExtension.lowercased()) && $0.lastPathComponent != "library.json"
        }
        var canonical = Set<String>()
        for url in records where url.pathExtension.lowercased() == "toml" {
            canonical.insert(url.deletingPathExtension().lastPathComponent)
        }
        return records
            .filter {
                !($0.pathExtension.lowercased() == "json"
                  && canonical.contains($0.deletingPathExtension().lastPathComponent))
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func load(id: String) throws -> Theme {
        guard let url = existingFileURL(id: id) else {
            throw ThemeError(message: "no theme \"\(id)\" in \(dir.path)")
        }
        return try load(url: url)
    }

    func load(url: URL) throws -> Theme {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw ThemeError(message: "\(url.path): cannot read (\(error.localizedDescription))") }
        return try Theme.parse(data, label: url.lastPathComponent)
    }

    // Sorted the way the Themes tab shows named editions: A to Z, then id.
    // One unreadable file warns and is skipped rather than failing the list.
    func loadAll(warnings: inout [String]) -> [Theme] {
        var themes: [Theme] = []
        for url in recordFiles() {
            do { themes.append(try load(url: url)) }
            catch let e as ThemeError { warnings.append(e.message) }
            catch { warnings.append("\(url.lastPathComponent): \(error)") }
        }
        return themes.sorted {
            let a = $0.name.lowercased(), b = $1.name.lowercased()
            return a == b ? $0.id < $1.id : a < b
        }
    }

    @discardableResult
    func write(_ theme: Theme) throws -> URL {
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        catch { throw ThemeError(message: "cannot create \(dir.path): \(error.localizedDescription)") }
        let url = fileURL(id: theme.id)
        try ThemeLibrary.writeAtomically(try theme.canonicalData(), to: url)
        removeLegacyRecord(id: theme.id)
        return url
    }

    // A migrated record leaves its JSON self behind; it goes to the Finder
    // Trash (recoverable), and only after the TOML file is safely on disk.
    // Returns where it landed, or nil when there was nothing to remove or
    // the Trash refused -- the leftover is harmless either way, because
    // `load` prefers the TOML file.
    @discardableResult
    func removeLegacyRecord(id: String) -> URL? {
        let legacy = legacyFileURL(id: id)
        guard FileManager.default.fileExists(atPath: legacy.path) else { return nil }
        var resulting: NSURL?
        do { try FileManager.default.trashItem(at: legacy, resultingItemURL: &resulting) }
        catch { return nil }
        return resulting as URL?
    }

    // Removing a record takes both spellings: a migrated library has only
    // the TOML file, one that never wrote a theme has only the JSON.
    func removeRecord(id: String) throws {
        var found = false
        for url in [fileURL(id: id), legacyFileURL(id: id)]
        where FileManager.default.fileExists(atPath: url.path) {
            found = true
            do { try FileManager.default.removeItem(at: url) }
            catch { throw ThemeError(message: "cannot delete \(url.path): \(error.localizedDescription)") }
        }
        guard found else { throw ThemeError(message: "no theme \"\(id)\" in \(dir.path)") }
    }

    // Temp file, fsync, rename: a reader never sees half a record, and a
    // crash never leaves the library without the theme it was editing.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        let tmp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(ProcessInfo.processInfo.processIdentifier)")
        do {
            try data.write(to: tmp)
            if let handle = try? FileHandle(forWritingTo: tmp) {
                try? handle.synchronize()
                try? handle.close()
            }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw ThemeError(message: "cannot write \(url.path): \(error.localizedDescription)")
        }
        if rename(tmp.path, url.path) != 0 {
            let reason = String(cString: strerror(errno))
            try? FileManager.default.removeItem(at: tmp)
            throw ThemeError(message: "cannot write \(url.path): \(reason)")
        }
    }

    func nextFreeId(_ base: String) -> String {
        var candidate = base
        var n = 2
        while exists(id: candidate) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return candidate
    }

    // Exactly one primary per source path: the first save becomes primary on
    // its own, an explicit primary demotes the rest, and a deleted primary
    // hands the flag to the earliest remaining edition (created, then id).
    func normalizePrimary(forPath path: String) throws {
        guard !path.isEmpty else { return }
        var warnings: [String] = []
        let group = loadAll(warnings: &warnings).filter { $0.wallpaper.path == path }
        guard !group.isEmpty else { return }
        let ordered = group.sorted {
            ($0.created ?? "", $0.id) < ($1.created ?? "", $1.id)
        }
        guard let winner = ordered.first else { return }
        for var theme in group {
            let want = theme.id == winner.id
            if theme.primary != want {
                theme.primary = want
                theme.updated = isoNow()
                try write(theme)
            }
        }
    }

    // The edition's own image copy is pruned only when no record references
    // it any more; media is content-addressed, so several editions share one.
    func pruneUnreferencedMedia(_ media: String?) {
        guard let media, !media.isEmpty,
              media.rangeOfCharacter(from: CharacterSet(charactersIn: "/")) == nil else { return }
        var warnings: [String] = []
        guard !loadAll(warnings: &warnings).contains(where: { $0.wallpaper.media == media }) else { return }
        let url = mediaDir.appendingPathComponent(media)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // The edition's own image copy, captured at first save: content-addressed
    // (<sha256-16>.<ext>) so several editions of one wallpaper share a file,
    // and a rename, move or deletion of the source cannot break them. An
    // existing destination is already the same bytes; nothing is written.
    func captureMedia(from path: String) throws -> String {
        let url = URL(fileURLWithPath: path)
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw ThemeError(message: "cannot read \(url.path)")
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        var ext = url.pathExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        if ext.isEmpty { ext = "img" }
        let name = String(digest.prefix(16)) + "." + ext
        let dest = mediaDir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dest.path) {
            ExtractCache.copyCaches(fromPath: url.path, toPath: dest.path)
            return name
        }
        do { try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true) }
        catch { throw ThemeError(message: "cannot create \(mediaDir.path): \(error.localizedDescription)") }
        let tmp = mediaDir.appendingPathComponent(".\(name).tmp-\(ProcessInfo.processInfo.processIdentifier)")
        do {
            try data.write(to: tmp)
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: tmp)   // lost a race
            } else {
                try FileManager.default.moveItem(at: tmp, to: dest)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw ThemeError(message: "cannot capture \(url.path): \(error.localizedDescription)")
        }
        ExtractCache.copyCaches(fromPath: url.path, toPath: dest.path)
        return name
    }

    // Materialised directories are disposable and named <id>-<rev>; deleting
    // the record makes them orphans, so they go with it. Best effort.
    func removeMaterialised(id: String) {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: materialisedDir.path) else { return }
        for item in items where item.hasPrefix("\(id)-") {
            try? FileManager.default.removeItem(at: materialisedDir.appendingPathComponent(item))
        }
    }
}

// MARK: - Template overrides

// The per-app colour roles a saved edition can override. One catalogue, so the
// editor's Template Override panel and the appliers (through the edition's
// overrides.env) agree on the key names. `source` names the palette slot the
// default comes from; it only seeds the editor's swatch — the writer computes
// the real value the override replaces.
struct TemplateRole {
    let key: String
    let label: String
    let source: String
}

struct TemplateApp {
    let id: String
    let name: String
    let roles: [TemplateRole]
}

enum Templates {
    // A role key must be usable in an environment variable name:
    // OMACOSY_OVR_<app>_<key>.
    static func sanitize(_ s: String) -> String {
        String(s.map { ($0.isLetter || $0.isNumber) ? $0 : "_" })
    }

    static let apps: [TemplateApp] = {
        var ghostty: [TemplateRole] = [
            .init(key: "background", label: "Background", source: "bg"),
            .init(key: "foreground", label: "Foreground", source: "fg"),
        ]
        let ansiNames = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        for i in 0..<8 {
            ghostty.append(.init(key: ansiNames[i], label: ansiNames[i].capitalized, source: "p\(i)"))
        }
        for i in 0..<8 {
            ghostty.append(.init(key: "bright_\(ansiNames[i])",
                                 label: "Bright \(ansiNames[i].capitalized)", source: "p\(i + 8)"))
        }
        // Neovim: Aether's colourscheme roles (omacom/aether.nvim).
        let nvim: [TemplateRole] = [
            .init(key: "background", label: "Background", source: "bg"),
            .init(key: "foreground", label: "Foreground", source: "fg"),
            .init(key: "muted", label: "Muted", source: "muted"),
            .init(key: "lighter_bg", label: "Lighter Background", source: "lighter_bg"),
            .init(key: "dark_bg", label: "Dark Background", source: "dark_bg"),
            .init(key: "darker_bg", label: "Darker Background", source: "darker_bg"),
            .init(key: "dark_fg", label: "Dark Foreground", source: "dark_fg"),
            .init(key: "light_fg", label: "Light Foreground", source: "light_fg"),
            .init(key: "bright_fg", label: "Bright Foreground", source: "bright_fg"),
            .init(key: "red", label: "Red", source: "red"),
            .init(key: "yellow", label: "Yellow", source: "yellow"),
            .init(key: "orange", label: "Orange", source: "orange"),
            .init(key: "operator", label: "Operator", source: "operator"),
            .init(key: "green", label: "Green", source: "green"),
            .init(key: "cyan", label: "Cyan", source: "cyan"),
            .init(key: "blue", label: "Blue", source: "blue"),
            .init(key: "purple", label: "Purple", source: "magenta"),
            .init(key: "brown", label: "Brown", source: "brown"),
            .init(key: "bright_red", label: "Bright Red", source: "p9"),
            .init(key: "bright_yellow", label: "Bright Yellow", source: "p11"),
            .init(key: "bright_green", label: "Bright Green", source: "p10"),
            .init(key: "bright_cyan", label: "Bright Cyan", source: "p14"),
            .init(key: "bright_blue", label: "Bright Blue", source: "p12"),
            .init(key: "bright_purple", label: "Bright Purple", source: "p13"),
            .init(key: "accent", label: "Accent", source: "accent"),
            .init(key: "cursor", label: "Cursor", source: "cursor"),
            .init(key: "selection", label: "Selection", source: "lighter_bg"),
            .init(key: "selection_foreground", label: "Selection Foreground", source: "fg"),
            .init(key: "selection_background", label: "Selection Background", source: "lighter_bg"),
        ]
        // starship: the named roles and the sixteen ANSI names.
        var starship: [TemplateRole] = [
            .init(key: "bg", label: "Background", source: "bg"),
            .init(key: "fg", label: "Foreground", source: "fg"),
            .init(key: "accent", label: "Accent", source: "accent"),
            .init(key: "ok", label: "OK", source: "green"),
            .init(key: "warn", label: "Warn", source: "yellow"),
            .init(key: "err", label: "Error", source: "red"),
            .init(key: "info", label: "Info", source: "cyan"),
            .init(key: "peach", label: "Peach", source: "peach"),
            .init(key: "muted", label: "Muted", source: "muted"),
        ]
        let ansi = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        for i in 0..<8 {
            starship.append(.init(key: ansi[i], label: ansi[i].capitalized, source: "p\(i)"))
        }
        for i in 0..<8 {
            starship.append(.init(key: "bright_\(ansi[i])",
                                  label: "Bright \(ansi[i].capitalized)", source: "p\(i + 8)"))
        }
        return [
            TemplateApp(id: "btop", name: "btop", roles: [
                .init(key: "background", label: "Background", source: "bg"),
                .init(key: "foreground", label: "Foreground", source: "fg"),
                .init(key: "muted", label: "Muted", source: "muted"),
                .init(key: "lighter_bg", label: "Lighter Background", source: "lighter_bg"),
                .init(key: "accent", label: "Accent", source: "blue"),
                .init(key: "blue", label: "Blue", source: "blue"),
                .init(key: "cyan", label: "Cyan", source: "cyan"),
                .init(key: "magenta", label: "Magenta", source: "magenta"),
                .init(key: "green", label: "Green", source: "green"),
                .init(key: "red", label: "Red", source: "red"),
                .init(key: "yellow", label: "Yellow", source: "yellow"),
            ]),
            TemplateApp(id: "herdr", name: "herdr", roles: [
                .init(key: "background", label: "Background", source: "bg"),
                .init(key: "foreground", label: "Foreground", source: "fg"),
                .init(key: "accent", label: "Accent", source: "accent"),
                .init(key: "selection", label: "Selection", source: "sel_bg"),
                .init(key: "red", label: "Red", source: "red"),
                .init(key: "green", label: "Green", source: "green"),
                .init(key: "yellow", label: "Yellow", source: "yellow"),
                .init(key: "blue", label: "Blue", source: "blue"),
                .init(key: "mauve", label: "Mauve", source: "magenta"),
                .init(key: "teal", label: "Teal", source: "cyan"),
                .init(key: "peach", label: "Peach", source: "peach"),
            ]),
            TemplateApp(id: "ghostty", name: "Ghostty", roles: ghostty),
            TemplateApp(id: "fastfetch", name: "fastfetch", roles: [
                .init(key: "color_keys", label: "Keys Colour", source: "accent"),
                .init(key: "color_title", label: "Title Colour", source: "accent"),
            ]),
            TemplateApp(id: "lazygit", name: "lazygit", roles: [
                .init(key: "activeBorderColor", label: "Active Border", source: "accent"),
                .init(key: "inactiveBorderColor", label: "Inactive Border", source: "muted"),
                .init(key: "searchingActiveBorderColor", label: "Searching Border", source: "warn"),
                .init(key: "optionsTextColor", label: "Options Text", source: "info"),
                .init(key: "selectedLineBgColor", label: "Selected Line Background", source: "sel_bg"),
                .init(key: "cherryPickedCommitFgColor", label: "Cherry-Picked Foreground", source: "accent"),
                .init(key: "cherryPickedCommitBgColor", label: "Cherry-Picked Background", source: "sel_bg"),
                .init(key: "markedBaseCommitFgColor", label: "Marked Base Foreground", source: "info"),
                .init(key: "markedBaseCommitBgColor", label: "Marked Base Background", source: "warn"),
                .init(key: "unstagedChangesColor", label: "Unstaged Changes", source: "err"),
                .init(key: "defaultFgColor", label: "Default Foreground", source: "fg"),
            ]),
            TemplateApp(id: "nvim", name: "Neovim", roles: nvim),
            TemplateApp(id: "starship", name: "starship", roles: starship),
            TemplateApp(id: "yazi", name: "yazi", roles: [
                .init(key: "accent", label: "Accent", source: "accent"),
                .init(key: "bg", label: "Background", source: "bg"),
                .init(key: "fg", label: "Foreground", source: "fg"),
                .init(key: "muted", label: "Muted", source: "muted"),
                .init(key: "warn", label: "Warn", source: "warn"),
                .init(key: "alt", label: "Alternate", source: "magenta"),
                .init(key: "ok", label: "OK", source: "green"),
                .init(key: "err", label: "Error", source: "red"),
                .init(key: "info", label: "Info", source: "cyan"),
            ]),
            TemplateApp(id: "delta", name: "delta", roles: [
                .init(key: "bg", label: "Background", source: "bg"),
                .init(key: "ok", label: "Added Lines", source: "green"),
                .init(key: "err", label: "Removed Lines", source: "red"),
            ]),
            TemplateApp(id: "tmux", name: "tmux", roles: [
                .init(key: "bg", label: "Status Background", source: "bg"),
            ]),
            // The editor exports. Only the syntax role Omacosy adds is
            // exposed, so a user can tune an operator per editor without a
            // second palette model.
            TemplateApp(id: "zed", name: "Zed", roles: [
                .init(key: "operator", label: "Operator", source: "operator"),
            ]),
            TemplateApp(id: "vscode", name: "VS Code", roles: [
                .init(key: "operator", label: "Operator", source: "operator"),
            ]),
        ]
    }()
}

// MARK: - Aether template engine (Phase 9)

// Ported from Aether (https://github.com/omacom/aether)
// Copyright (c) Bjarne Overli — MIT License
//
// Aether renders each app's config from ONE variable map built out of the
// palette: the sixteen semantic names (background, foreground, black …
// bright_white) with color0..color15 aliases, the extended colours and the
// derived shades (the bg/fg ramps, orange, brown, selection). The Zed, VS Code
// and neovim.lua exporters read it from here. `build` follows Aether's
// `template.BuildVariables` (an optional overrides map wins last, no
// recompute); `recomputeDerived` follows `template.RecomputeDerived`, used
// after a per-app override replaces a base colour. Both match Aether v4.32.0
// byte for byte.
struct ThemeVariables {
    // Aether's semanticOrder: ANSI 0..15 as role names.
    static let semanticOrder = ["black", "red", "green", "yellow", "blue",
                                "magenta", "cyan", "white",
                                "bright_black", "bright_red", "bright_green",
                                "bright_yellow", "bright_blue", "bright_magenta",
                                "bright_cyan", "bright_white"]

    static func build(colors: [String], extended: Extended, light: Bool,
                      overrides: [String: String] = [:]) -> [String: String] {
        var vars: [String: String] = [:]
        // Aether's roles: background/foreground are the ANSI black/white slots.
        vars["background"] = colors[0]
        vars["foreground"] = colors[7]
        for (i, name) in semanticOrder.enumerated() { vars[name] = colors[i] }
        vars["accent"] = extended.accent
        vars["cursor"] = extended.cursor
        vars["selection_foreground"] = extended.selectionForeground
        vars["selection_background"] = extended.selectionBackground
        for (i, name) in semanticOrder.enumerated() { vars["color\(i)"] = vars[name] }
        vars["theme_type"] = light ? "light" : "dark"
        vars["mode"] = vars["theme_type"]!
        derive(&vars, light: light)
        for (key, value) in overrides where !value.isEmpty { vars[key] = value }
        return vars
    }

    // Omacosy's syntax layer beside Aether's map. Base roles keep their
    // current palette slots; variants either collapse onto the base
    // (grouped), take a small bounded shift (neighboring), or a wider one
    // (expressive). `classic` returns the shipped bindings byte for byte.
    static func syntaxColors(colors: [String], variety: String,
                             operatorPin: String?,
                             pins: [String: String] = [:]) -> [String: String] {
        guard colors.count == 16 else { return [:] }
        let number = ColorMath.lightened(colors[1], 15)
        let darkFG = ColorMath.darkened(colors[7], 75)
        let operatorHex = operatorPin ?? ColorMath.syntaxOperator(colors: colors)
        var base: [String: String] = [
            "operator": operatorHex,
            "keyword": colors[13],
            "function": colors[4],
            "string": colors[2],
            "number": number,
            "type": colors[3],
            "variable": colors[7],
            "property": colors[6],
            "comment": colors[8],
            "punctuation": darkFG,
            "invalid": colors[1],
            "invalid.deprecated": colors[3],
        ]
        for (role, hex) in pins where base[role] != nil { base[role] = hex }
        if let operatorPin { base["operator"] = operatorPin }
        var classic: [String: String] = [
            "operator": operatorHex,
            "keyword": colors[13],
            "keyword.control": colors[13],
            "keyword.import": colors[4],
            "storage.modifier": colors[3],
            "storage.type": colors[3],
            "function": colors[4],
            "function.builtin": colors[6],
            "function.definition": colors[4],
            "function.method": colors[4],
            "function.special.definition": colors[4],
            "function.defaultLibrary": colors[6],
            "function.decorator": colors[6],
            "constructor": colors[3],
            "string": colors[2],
            "string.escape": colors[13],
            "string.regex": colors[14],
            "regexp": colors[14],
            "string.special": colors[2],
            "string.special.symbol": colors[6],
            "string.interpolation": colors[12],
            "text.literal": colors[2],
            "number": number,
            "boolean": number,
            "constant": colors[11],
            "constant.builtin": colors[6],
            "constant.character": colors[2],
            "constant.character.escape": colors[13],
            "enum": colors[3],
            "enumMember": number,
            "variant": number,
            "variable": colors[7],
            "variable.parameter": colors[6],
            "variable.special": colors[7],
            "variable.member": colors[6],
            "variable.readonly": colors[11],
            "property": colors[6],
            "parameter": colors[6],
            "label": colors[3],
            "type": colors[3],
            "type.builtin": colors[7],
            "type.interface": colors[3],
            "type.super": colors[3],
            "typeParameter": colors[3],
            "type.defaultLibrary": colors[7],
            "class": colors[3],
            "interface": colors[3],
            "attribute": colors[3],
            "tag.attribute": colors[7],
            "tag": colors[3],
            "title": colors[4],
            "embedded": colors[7],
            "comment": colors[8],
            "comment.doc": colors[8],
            "punctuation": darkFG,
            "punctuation.bracket": darkFG,
            "punctuation.delimiter": darkFG,
            "punctuation.list_marker": colors[6],
            "punctuation.special": colors[12],
            "link_text": colors[4],
            "link_uri": colors[6],
            "emphasis": colors[1],
            "emphasis.strong": colors[1],
            "hint": colors[8],
            "predictive": colors[8],
            "preproc": colors[6],
            "primary": colors[7],
            "namespace": colors[4],
            "macro": colors[6],
            "decorator": colors[4],
            "support": colors[6],
            "css.property": colors[6],
            "css.value": colors[7],
            "css.selector": colors[3],
            "css.pseudo": colors[6],
            "css.unit": number,
            "markdown.heading": colors[4],
            "markdown.bold": colors[7],
            "markdown.italic": colors[7],
            "markdown.link": colors[4],
            "markdown.code": colors[2],
            "markdown.quote": colors[8],
            "markdown.list": colors[6],
            "diff.inserted": colors[2],
            "diff.deleted": colors[1],
            "diff.changed": number,
            "this": colors[7],
            "object.key": colors[7],
            "rust.lifetime": colors[6],
            "rust.macro": colors[6],
            "shell.variable": colors[7],
            "shell.command": colors[4],
            "shell.builtin": colors[6],
            "yaml.key": colors[6],
            "toml.key": colors[6],
            "toml.table": colors[3],
            "ini.section": colors[3],
            "ini.key": colors[6],
            "make.target": colors[4],
            "make.variable": colors[7],
            "go.package": colors[4],
            "python.self": colors[7],
            "python.magic": colors[6],
            "php.variable": colors[7],
            "c.preprocessor": colors[6],
            "csharp.attribute": colors[6],
            "sql.keyword": colors[13],
            "graphql.type": colors[3],
            "graphql.field": colors[7],
            "json.0": number,
            "json.1": colors[3],
            "json.2": colors[4],
            "json.3": colors[13],
            "json.4": colors[6],
            "json.5": colors[2],
            "invalid": colors[1],
            "invalid.deprecated": colors[3],
        ]
        // A pinned base role wins in Classic too; the variant bindings stay
        // the shipped ones.
        for role in ["operator", "keyword", "function", "string", "number",
                     "type", "variable", "property", "comment", "punctuation"] {
            if let hex = base[role] { classic[role] = hex }
        }
        if variety == "classic" { return classic }
        let roleFor: [String: String] = [
            "operator": "operator", "keyword": "keyword", "keyword.control": "keyword",
            "keyword.import": "function", "storage.modifier": "type", "storage.type": "type",
            "function": "function", "function.builtin": "function",
            "function.definition": "function", "function.method": "function",
            "function.special.definition": "function", "function.defaultLibrary": "property",
            "function.decorator": "property", "constructor": "function",
            "string": "string", "string.escape": "string", "string.regex": "string",
            "string.special": "string", "string.special.symbol": "string",
            "string.interpolation": "string", "text.literal": "string", "regexp": "string",
            "number": "number", "boolean": "number", "constant": "number",
            "constant.builtin": "number", "constant.character": "string",
            "constant.character.escape": "string", "enum": "number", "enumMember": "number",
            "variant": "number",
            "variable": "variable", "variable.parameter": "property",
            "variable.special": "variable", "variable.member": "property",
            "variable.readonly": "number", "property": "property", "parameter": "property",
            "label": "type",
            "type": "type", "type.builtin": "type", "type.interface": "type",
            "type.super": "type", "typeParameter": "type", "type.defaultLibrary": "variable",
            "class": "type", "interface": "type",
            "attribute": "type", "tag.attribute": "variable", "tag": "type",
            "title": "function", "embedded": "variable",
            "comment": "comment", "comment.doc": "comment",
            "punctuation": "punctuation", "punctuation.bracket": "punctuation",
            "punctuation.delimiter": "punctuation", "punctuation.list_marker": "property",
            "punctuation.special": "punctuation",
            "link_text": "function", "link_uri": "property",
            "emphasis": "keyword", "emphasis.strong": "keyword",
            "hint": "comment", "predictive": "comment", "preproc": "property",
            "primary": "variable", "namespace": "function", "macro": "property",
            "decorator": "function", "support": "property",
            "css.property": "property", "css.value": "variable", "css.selector": "type",
            "css.pseudo": "property", "css.unit": "number",
            "markdown.heading": "title", "markdown.bold": "emphasis.strong",
            "markdown.italic": "emphasis", "markdown.link": "link_text",
            "markdown.code": "string", "markdown.quote": "comment",
            "markdown.list": "punctuation.list_marker",
            "diff.inserted": "string", "diff.deleted": "invalid", "diff.changed": "number",
            "this": "variable", "object.key": "variable",
            "rust.lifetime": "property", "rust.macro": "property",
            "shell.variable": "variable", "shell.command": "function",
            "shell.builtin": "property", "yaml.key": "property", "toml.key": "property",
            "toml.table": "type", "ini.section": "type", "ini.key": "property",
            "make.target": "function", "make.variable": "variable",
            "go.package": "function", "python.self": "variable", "python.magic": "property",
            "php.variable": "variable", "c.preprocessor": "property",
            "csharp.attribute": "property", "sql.keyword": "keyword",
            "graphql.type": "type", "graphql.field": "variable",
            "json.0": "number", "json.1": "type", "json.2": "function",
            "json.3": "keyword", "json.4": "property", "json.5": "string",
            "invalid": "invalid", "invalid.deprecated": "invalid.deprecated",
        ]
        let offsets: [String: (Double, Double, Double)] = [
            "string.escape": (10, 0.05, 1.0), "string.regex": (-12, 0.02, 1.0),
            "string.special": (5, -0.03, 1.0), "string.special.symbol": (-6, 0.06, 1.0),
            "string.interpolation": (8, 0.03, 1.0), "regexp": (-12, 0.02, 1.0),
            "function.builtin": (0, 0.06, 1.0), "function.method": (0, -0.03, 1.0),
            "function.definition": (0, 0.02, 1.0),
            "function.special.definition": (8, 0.04, 1.0),
            "function.defaultLibrary": (-6, 0.03, 1.0),
            "type.builtin": (0, 0.0, 0.7), "type.interface": (10, 0.0, 1.0),
            "type.super": (0, 0.05, 1.0),
            "boolean": (15, 0.0, 1.0), "constant": (0, 0.06, 1.0),
            "constant.builtin": (-10, 0.0, 1.0), "constant.character": (6, 0.03, 1.0),
            "constant.character.escape": (10, 0.05, 1.0),
            "enum": (-15, 0.0, 1.0), "enumMember": (-10, 0.03, 1.0),
            "variable.parameter": (8, 0.02, 1.0), "variable.special": (0, 0.04, 1.0),
            "variable.readonly": (0, 0.03, 1.0),
            "comment.doc": (0, 0.06, 1.0),
            "punctuation.bracket": (0, 0.04, 1.0),
            "punctuation.delimiter": (0, -0.03, 1.0),
            "punctuation.list_marker": (8, 0.02, 1.0),
            "punctuation.special": (10, 0.0, 1.0),
            "attribute": (8, 0.0, 1.0), "tag.attribute": (8, 0.02, 1.0),
            "tag": (-8, 0.0, 1.0),
            "title": (0, 0.04, 1.0), "link_text": (0, 0.04, 1.0),
            "link_uri": (0, 0.02, 1.0), "emphasis": (0, 0.05, 1.0),
            "emphasis.strong": (0, -0.04, 1.0), "hint": (0, -0.03, 1.0),
            "predictive": (0, 0.02, 1.0), "preproc": (8, 0.0, 1.0),
            "namespace": (8, 0.0, 1.0), "macro": (-8, 0.0, 1.0),
            "decorator": (10, 0.0, 1.0), "support": (-6, 0.03, 1.0),
            "markdown.heading": (0, 0.04, 1.0), "markdown.link": (0, 0.04, 1.0),
            "diff.inserted": (0, 0.03, 1.0), "diff.changed": (8, 0.0, 1.0),
            "json.0": (10, 0.0, 1.0), "json.1": (-8, 0.0, 1.0),
            "json.2": (8, 0.0, 1.0), "json.3": (-8, 0.0, 1.0),
            "json.4": (8, 0.0, 1.0), "json.5": (10, 0.04, 1.0),
        ]
        // Expressive is not "neighboring but lighter": it rotates the hue far
        // enough that a variant reads as its own colour inside the family
        // (green -> teal, blue -> violet, yellow -> yellow-green) instead of
        // a tint of the base.
        let expressiveOffsets: [String: (Double, Double, Double)] = [
            "string.escape": (40, 0.08, 1.0), "string.regex": (-38, 0.02, 1.1),
            "string.special": (22, -0.06, 1.0), "string.special.symbol": (-25, 0.08, 1.0),
            "string.interpolation": (30, 0.04, 1.0), "regexp": (-38, 0.02, 1.1),
            "function.builtin": (35, 0.08, 1.0), "function.method": (-28, -0.04, 1.0),
            "function.definition": (0, 0.04, 1.0),
            "function.special.definition": (28, 0.05, 1.0),
            "function.defaultLibrary": (-25, 0.04, 1.0), "function.decorator": (30, 0.04, 1.0),
            "type.builtin": (-32, 0.04, 0.95), "type.interface": (28, 0.0, 1.0),
            "type.super": (0, 0.10, 1.0),
            "boolean": (32, 0.0, 1.0), "constant": (0, 0.12, 1.0),
            "constant.builtin": (-30, 0.02, 1.0), "constant.character": (25, 0.05, 1.0),
            "constant.character.escape": (40, 0.08, 1.0),
            "enum": (-32, 0.0, 1.0), "enumMember": (-28, 0.04, 1.0),
            "variable.parameter": (28, 0.03, 1.0), "variable.special": (0, 0.08, 1.0),
            "variable.readonly": (20, 0.05, 1.0),
            "comment.doc": (20, 0.12, 1.0),
            "punctuation.bracket": (30, 0.08, 1.0),
            "punctuation.delimiter": (0, -0.08, 1.0),
            "punctuation.list_marker": (25, 0.03, 1.0),
            "punctuation.special": (30, 0.0, 1.0),
            "attribute": (25, 0.0, 1.0), "tag.attribute": (25, 0.04, 1.0),
            "tag": (-25, 0.0, 1.0),
            "title": (20, 0.06, 1.0), "link_text": (18, 0.05, 1.0),
            "link_uri": (0, 0.04, 1.0), "emphasis": (0, 0.10, 1.0),
            "emphasis.strong": (0, -0.08, 1.0), "hint": (0, -0.06, 1.0),
            "predictive": (0, 0.04, 1.0), "preproc": (28, 0.0, 1.0),
            "namespace": (28, 0.0, 1.0), "macro": (-25, 0.0, 1.0),
            "decorator": (30, 0.0, 1.0), "support": (-20, 0.05, 1.0),
            "markdown.heading": (20, 0.06, 1.0), "markdown.link": (18, 0.05, 1.0),
            "diff.inserted": (0, 0.06, 1.0), "diff.changed": (28, 0.0, 1.0),
            "json.0": (28, 0.0, 1.0), "json.1": (-25, 0.0, 1.0),
            "json.2": (25, 0.0, 1.0), "json.3": (-25, 0.0, 1.0),
            "json.4": (25, 0.0, 1.0), "json.5": (30, 0.05, 1.0),
        ]
        // Comments and punctuation are allowed to whisper; everything else
        // has to read on the background.
        let soft: Set<String> = ["comment", "comment.doc", "hint", "predictive",
                                 "punctuation", "punctuation.bracket", "punctuation.delimiter",
                                 "punctuation.list_marker", "punctuation.special"]
        var out: [String: String] = [:]
        for (token, role) in roleFor {
            let seed = base[role] ?? colors[7]
            if variety == "grouped" || offsets[token] == nil {
                out[token] = seed
            } else {
                let o = (variety == "expressive" ? expressiveOffsets[token] : nil)
                    ?? offsets[token]!
                out[token] = ColorMath.variant(seed, hue: o.0, light: o.1, chroma: o.2,
                                               on: colors[0],
                                               ratio: soft.contains(token) ? 3.0 : 4.5)
            }
        }
        return out
    }

    // Omacosy's extension beside Aether's map: one syntax role for operators,
    // pinned when the theme carries an explicit value and derived otherwise.
    // Kept out of `build` so `template vars` still matches Aether byte for
    // byte; the exporters call this explicitly.
    static func addSyntaxRoles(_ vars: inout [String: String], colors: [String],
                               extended: Extended, variety: String) {
        for (key, value) in syntaxColors(colors: colors, variety: variety,
                                         operatorPin: extended.operatorPin,
                                         pins: extended.syntax) {
            vars[key] = value
        }
    }

    // Aether's RecomputeDerived: after a per-app override replaced a base
    // value, the aliases and derived shades follow it — except the keys the
    // overrides pinned, which keep their own value.
    static func recomputeDerived(_ vars: inout [String: String], overrides: [String: String],
                                 variety: String = "classic") {
        func set(_ key: String, _ value: String) {
            if overrides[key] == nil { vars[key] = value }
        }
        set("bg", vars["background"]!)
        set("fg", vars["foreground"]!)
        set("dark_bg", ColorMath.darkened(vars["background"]!, 75))
        set("darker_bg", ColorMath.darkened(vars["background"]!, 50))
        set("lighter_bg", ColorMath.lightened(vars["background"]!, 10))
        set("dark_fg", ColorMath.darkened(vars["foreground"]!, 75))
        set("light_fg", ColorMath.lightened(vars["foreground"]!, 15))
        set("bright_fg", ColorMath.lightened(vars["foreground"]!, 25))
        set("muted", vars["bright_black"]!)
        let orange = ColorMath.lightened(vars["red"]!, 15)
        set("orange", orange)
        set("brown", ColorMath.darkened(orange, 60))
        set("selection", selectionColor(vars, light: vars["theme_type"] == "light"))
        set("mode", vars["theme_type"]!)
        for (i, name) in semanticOrder.enumerated() { set("color\(i)", vars[name]!) }
        // Omacosy's syntax layer follows a base-colour override too, unless
        // the caller pinned a token (the pin rides in `overrides`).
        if vars["operator"] != nil {
            let colors = semanticOrder.map { vars[$0]! }
            var pins: [String: String] = [:]
            for role in ["keyword", "function", "string", "number", "type",
                         "variable", "property", "comment", "punctuation"] {
                if let hex = overrides[role] { pins[role] = hex }
            }
            for (key, value) in syntaxColors(colors: colors, variety: variety,
                                             operatorPin: overrides["operator"],
                                             pins: pins) {
                set(key, value)
            }
        }
    }

    // Aether's mergeTemplateVariables: a per-app override map wins over the
    // base, then the derived shades follow it except the pinned keys.
    static func merged(_ base: [String: String], overrides: [String: String],
                       variety: String = "classic") -> [String: String] {
        guard !overrides.isEmpty else { return base }
        var out = base
        for (key, value) in overrides where !value.isEmpty { out[key] = value }
        recomputeDerived(&out, overrides: overrides, variety: variety)
        return out
    }

    private static func derive(_ vars: inout [String: String], light: Bool) {
        vars["bg"] = vars["background"]
        vars["fg"] = vars["foreground"]
        vars["dark_bg"] = ColorMath.darkened(vars["background"]!, 75)
        vars["darker_bg"] = ColorMath.darkened(vars["background"]!, 50)
        vars["lighter_bg"] = ColorMath.lightened(vars["background"]!, 10)
        vars["dark_fg"] = ColorMath.darkened(vars["foreground"]!, 75)
        vars["light_fg"] = ColorMath.lightened(vars["foreground"]!, 15)
        vars["bright_fg"] = ColorMath.lightened(vars["foreground"]!, 25)
        vars["muted"] = vars["bright_black"]
        let orange = ColorMath.lightened(vars["red"]!, 15)
        vars["orange"] = orange
        vars["brown"] = ColorMath.darkened(orange, 60)
        vars["selection"] = selectionColor(vars, light: light)
    }

    // The inverted default pair gets a nearby surface instead of the normal
    // foreground as a fill (Aether's selectionColor).
    static func selectionColor(_ vars: [String: String], light: Bool) -> String {
        if vars["selection_foreground"] == vars["background"],
           vars["selection_background"] == vars["foreground"] {
            return light ? ColorMath.darkened(vars["background"]!, 85)
                         : ColorMath.lightened(vars["background"]!, 10)
        }
        return vars["selection_background"]!
    }
}

// Aether's template/engine.go. `{key}` is the plain substitution; the four
// modifier spellings cover the shipped templates and custom ones alike:
// `{key.strip}` (no "#"), `{key.rgb}` ("r,g,b"), `{key.rgbs}` ("r g b") and
// `{key.rgba}` / `{key.rgba:0.5}`. `.yaru` is Linux icon-theme only and is not
// ported — no template Omacosy ships names it.
enum TemplateEngine {
    static func process(_ content: String, _ variables: [String: String]) -> String {
        var result = content
        for (key, value) in variables {
            result = replaceVariable(result, key: key, value: value)
        }
        return result
    }

    static func replaceVariable(_ content: String, key: String, value: String) -> String {
        var out = content.replacingOccurrences(of: "{\(key)}", with: value)
        if value.hasPrefix("#") {
            let (r, g, b) = components(value)
            out = out.replacingOccurrences(of: "{\(key).strip}", with: String(value.dropFirst()))
            out = out.replacingOccurrences(of: "{\(key).rgb}", with: "\(r),\(g),\(b)")
            out = out.replacingOccurrences(of: "{\(key).rgbs}", with: "\(r) \(g) \(b)")
        } else {
            out = out.replacingOccurrences(of: "{\(key).strip}", with: value)
            out = out.replacingOccurrences(of: "{\(key).rgb}", with: value)
            out = out.replacingOccurrences(of: "{\(key).rgbs}", with: value)
        }
        return applyRGBA(out, key: key, value: value)
    }

    private static func components(_ hex: String) -> (Int, Int, Int) {
        let c = ColorMath.rgb(fromHex: hex)
        return (ColorMath.clampByte(c.r), ColorMath.clampByte(c.g), ColorMath.clampByte(c.b))
    }

    // 1.0 prints as "1" and 0.5 as "0.5", the way Go's %g does.
    private static func formatAlpha(_ value: Double) -> String {
        String(format: "%g", value)
    }

    private static func applyRGBA(_ content: String, key: String, value: String) -> String {
        let pattern = "\\{\(NSRegularExpression.escapedPattern(for: key))\\.rgba(?::([0-9]*\\.?[0-9]+))?\\}"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return content }
        let original = content as NSString
        let matches = regex.matches(in: content, range: NSRange(location: 0, length: original.length))
        var out = content
        for match in matches.reversed() {
            guard let range = Range(match.range, in: out) else { continue }
            let replacement: String
            if value.hasPrefix("#") {
                let alphaRange = match.range(at: 1)
                let alpha = alphaRange.location == NSNotFound
                    ? 1.0 : (Double(original.substring(with: alphaRange)) ?? 1.0)
                let (r, g, b) = components(value)
                replacement = "rgba(\(r), \(g), \(b), \(formatAlpha(alpha)))"
            } else {
                replacement = value
            }
            out.replaceSubrange(range, with: replacement)
        }
        return out
    }
}

// MARK: - Materialise

// Turns a stored theme record into a runnable theme directory. The bar, the
// ring and the terminal pipeline read DIRECTORIES through
// ~/.config/omarchy/current/theme, never a JSON file, so an edition becomes
// usable only once it has been materialised into the same shape the stock
// themes have:
//
//   sketchybar.sh   the bar palette (barRoles + the semantic trio)
//   borders.sh      the focus ring's two colours
//   colors.toml     omarchy's 22-key palette plus mode, for the terminal pipeline
//   backgrounds/    one symlink to the edition's own image
//   preview.png     a small thumbnail of that image
//
// The directory is named <id>-<rev>, where `rev` is a short content hash of
// everything that shapes those files. An unchanged re-apply therefore lands
// on the same directory the live symlink already points at, and the bar and
// the ring get no kqueue event and repaint nothing; one changed colour means
// a new revision, a new symlink target and exactly one real event. That is
// the whole point of the hash. A new directory is built beside its final
// name and renamed into place, so a reader never sees half a theme.
enum Materialise {
    static let semanticDark  = ["RED": "0xffe05f5f", "GREEN": "0xff6fcf87", "YELLOW": "0xffe5c736"]
    static let semanticLight = ["RED": "0xff9d1f1f", "GREEN": "0xff1f7a3a", "YELLOW": "0xff8a6d00"]

    // "#7aa2f7" -> "0xff7aa2f7", the 0xAARRGGBB spelling the bar and the
    // ring parse. barRoles returns the bare hex; both spellings are accepted.
    static func argb(_ hex: String) -> String {
        "0xff" + (hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex))
    }

    // The per-app overrides (and the tool opacity) as shell assignments, the
    // same file a materialised edition carries. A pinned operator is written
    // first, so a per-app `operator` override below still wins. Empty when the
    // record has none.
    static func overridesEnv(_ theme: Theme) -> String {
        var overrides = ""
        if let op = theme.toolOpacity {
            overrides += "OMACOSY_TOOL_OPACITY='\(op)'\n"
        }
        if let op = theme.palette.extended.operatorPin {
            overrides += "OMACOSY_OPERATOR='\(op)'\n"
        }
        for role in theme.palette.extended.syntax.keys.sorted() {
            overrides += "OMACOSY_SYNTAX_\(Templates.sanitize(role))="
                + "'\(theme.palette.extended.syntax[role]!)'\n"
        }
        for app in theme.appOverrides.keys.sorted() {
            let roles = theme.appOverrides[app]!
            for role in roles.keys.sorted() {
                overrides += "OMACOSY_OVR_\(Templates.sanitize(app))_"
                    + "\(Templates.sanitize(role))='\(roles[role]!)'\n"
            }
        }
        return overrides
    }

    // Omarchy's 22-key palette plus our `mode` (auto, dark or light), written
    // next to a materialised theme and into an export bundle where a flat
    // colors.toml is expected.
    static func colorsToml(_ rendered: (colors: [String], extended: Extended),
                           mode: String = "auto") -> String {
        var toml = ""
        toml += "mode = \"\(["auto", "dark", "light"].contains(mode) ? mode : "auto")\"\n"
        toml += "accent = \"\(rendered.extended.accent)\"\n"
        toml += "cursor = \"\(rendered.extended.cursor)\"\n"
        toml += "foreground = \"\(rendered.colors[7])\"\n"
        toml += "background = \"\(rendered.colors[0])\"\n"
        toml += "selection_foreground = \"\(rendered.extended.selectionForeground)\"\n"
        toml += "selection_background = \"\(rendered.extended.selectionBackground)\"\n"
        for i in 0..<16 { toml += "color\(i) = \"\(rendered.colors[i])\"\n" }
        return toml
    }

    // The plan's revision hash: palette, extended colours, resolved mode (it
    // picks the semantic trio), the adjustments and curve (the render
    // recipe), media, blur, edited flag and the app overrides. `name` is
    // deliberately absent: renaming an edition must not repaint the desktop.
    static func revision(of theme: Theme) -> String {
        var parts: [String] = []
        parts.append(theme.palette.colors.joined(separator: ","))
        let ext = theme.palette.extended
        var extParts = [ext.accent, ext.cursor, ext.selectionForeground, ext.selectionBackground]
        if let op = ext.operatorPin { extParts.append("operator=\(op)") }
        if !ext.syntax.isEmpty {
            extParts.append(ext.syntax.keys.sorted().map { "syntax_\($0)=\(ext.syntax[$0]!)" }.joined(separator: ";"))
        }
        if !ext.ui.isEmpty {
            extParts.append(ext.ui.keys.sorted().map { "\($0)=\(ext.ui[$0]!)" }.joined(separator: ";"))
        }
        parts.append(extParts.joined(separator: ","))
        parts.append(theme.palette.resolvedMode)
        parts.append(theme.palette.syntax)
        let a = theme.palette.adjustments
        parts.append([a.vibrance, a.saturation, a.contrast, a.brightness, a.shadows,
                      a.highlights, a.hueShift, a.temperature, a.tint, a.blackPoint,
                      a.whitePoint, a.gamma].map { "\($0)" }.joined(separator: ","))
        parts.append(theme.palette.curve.map { "\($0[0]),\($0[1])" }.joined(separator: ";"))
        parts.append(theme.wallpaper.media ?? "")
        parts.append(theme.wallpaper.blur ? "1" : "0")
        parts.append(theme.wallpaper.edited ? "1" : "0")
        parts.append(theme.toolOpacity.map(String.init) ?? "-")
        for app in theme.appOverrides.keys.sorted() {
            let roles = theme.appOverrides[app]!
            parts.append(app + ":" + roles.keys.sorted().map { "\($0)=\(roles[$0]!)" }.joined(separator: ","))
        }
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(12))
    }

    // The edition's own image: the snapshot in theme-media when it is still
    // there, the recorded provenance path as the fallback. When media is an
    // edited render, that render is what the directory must show.
    static func liveImage(of theme: Theme, library: ThemeLibrary) throws -> URL {
        if let media = theme.wallpaper.media, !media.isEmpty, !media.hasPrefix("."),
           media.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\")) == nil {
            let url = library.mediaDir.appendingPathComponent(media)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if let path = theme.wallpaper.path, !path.isEmpty {
            let url = URL(fileURLWithPath: Wallpapers.resolved(path))
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        throw ThemeError(message: "theme \"\(theme.id)\" has no image: media \(theme.wallpaper.media ?? "(none)") is missing and \(theme.wallpaper.path ?? "(no path)") does not exist")
    }

    static func materialize(_ theme: Theme, library: ThemeLibrary) throws -> URL {
        let image = try liveImage(of: theme, library: library)
        let rev = revision(of: theme)
        let dir = library.materialisedDir.appendingPathComponent("\(theme.id)-\(rev)")
        // An unchanged theme is already on disk: return the same directory
        // without touching a byte, so the live symlink target does not move.
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent("sketchybar.sh").path) {
            return dir
        }
        try? FileManager.default.createDirectory(at: library.materialisedDir, withIntermediateDirectories: true)
        let tmp = library.materialisedDir
            .appendingPathComponent(".\(theme.id)-\(rev).tmp-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.removeItem(at: tmp)
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            try writeArtifacts(theme, image: image, to: tmp)
            if FileManager.default.fileExists(atPath: dir.path) {
                // Lost a race against another writer: the winner is complete.
                try? FileManager.default.removeItem(at: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: dir)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
        return dir
    }

    // The raw-theme test: the palette is the wallpaper's Magic extraction
    // verbatim, no recipe (adjustments, curve) was applied, and the accent
    // is the picture's own role accent. Only then are the edition and the
    // raw wallpaper the same theme, and only then may the raw derivation
    // replace barRoles.
    static func magicUntouched(_ theme: Theme, image: URL) -> Bool {
        guard theme.palette.method == "magic" else { return false }
        guard theme.palette.adjustments.isDefault, theme.palette.curve.isEmpty else { return false }
        guard let magic = try? magicPalette(url: image),
              magic.count == 16, theme.palette.colors.count == 16 else { return false }
        for (a, b) in zip(magic, theme.palette.colors) where a.lowercased() != b.lowercased() {
            return false
        }
        guard let raw = try? magicRoles(url: image) else { return false }
        // DerivePort hexes carry no "#"; records do.
        var accent = theme.palette.extended.accent.lowercased()
        if accent.hasPrefix("#") { accent = String(accent.dropFirst()) }
        return accent == raw.accent.hex.lowercased()
    }

    static func writeArtifacts(_ theme: Theme, image: URL, to dir: URL) throws {
        // The stored colours are the base palette; the desktop sees them with
        // the 12 adjustments and the curve applied (the record's recipe).
        let rendered = theme.palette.rendered()
        let sem = theme.palette.resolvedMode == "light" ? semanticLight : semanticDark

        // A theme whose palette is the wallpaper's own untouched Magic
        // extraction IS the wallpaper's raw theme: the desktop takes the
        // picture's derived roles (magicRoles) — exactly what applying
        // "Wallpaper #N" produces. barRoles over the same 16 colours would
        // drift (its bar/label/accent read the slots, not the picture).
        var bar = "", pill = "", muted = "", label = "", accent = "", ring = ""
        if magicUntouched(theme, image: image), let raw = try? magicRoles(url: image) {
            bar = raw.surface.hex; pill = raw.pill.hex; muted = raw.muted.hex
            label = raw.label.hex; accent = raw.accent.hex; ring = raw.ring.hex
        } else {
            let roles = barRoles(rendered.colors, accent: rendered.extended.accent)
            bar = roles.bar; pill = roles.pill; muted = roles.muted
            label = roles.label; accent = roles.accent; ring = roles.ring
        }
        // Omacosy-UI overrides, verbatim, over either path: they change ONLY
        // the Omacosy surfaces, never the palette the terminal tools read.
        let ui = rendered.extended.ui
        func uiOverride(_ role: String, _ field: inout String) {
            guard let h = ui[role], let n = normalizedColorHex(h) else { return }
            field = n.hasPrefix("#") ? String(n.dropFirst()) : n
        }
        uiOverride("background", &bar); uiOverride("pill", &pill); uiOverride("muted", &muted)
        uiOverride("label", &label); uiOverride("accent", &accent); uiOverride("ring", &ring)
        var semOut = sem
        for (role, key) in [("red", "RED"), ("green", "GREEN"), ("yellow", "YELLOW")] {
            if let h = ui[role], let n = normalizedColorHex(h) { semOut[key] = argb(n) }
        }

        var sb = "#!/usr/bin/env bash\n"
        sb += "# generated by omacosy-themecore from theme \(theme.id)\n"
        sb += "export BAR_BG_SOLID=\(argb(bar))\n"
        sb += "export BAR_COLOR=\(argb(bar))\n"
        sb += "export ITEM_BG=\(argb(pill))\n"
        sb += "export MUTED=\(argb(muted))\n"
        sb += "export LABEL_COLOR=\(argb(label))\n"
        sb += "export ICON_COLOR=\(argb(label))\n"
        sb += "export ACCENT=\(argb(accent))\n"
        for key in ["RED", "GREEN", "YELLOW"] { sb += "export \(key)=\(semOut[key]!)\n" }

        var bd = "#!/usr/bin/env bash\n"
        bd += "# generated by omacosy-themecore from theme \(theme.id)\n"
        bd += "export ACTIVE_COLOR=\(argb(ring))\n"
        bd += "export INACTIVE_COLOR=\(argb(pill))\n"

        let toml = colorsToml(rendered, mode: theme.palette.resolvedMode)

        try sb.write(to: dir.appendingPathComponent("sketchybar.sh"), atomically: true, encoding: .utf8)
        try bd.write(to: dir.appendingPathComponent("borders.sh"), atomically: true, encoding: .utf8)
        try toml.write(to: dir.appendingPathComponent("colors.toml"), atomically: true, encoding: .utf8)
        // The terminal writers read this beside colors.toml, so the live
        // Neovim palette follows the Theme Studio's Syntax Variety.
        try theme.palette.syntax.write(to: dir.appendingPathComponent("syntax"),
                                       atomically: true, encoding: .utf8)

        // The per-app overrides, shell-sourceable, next to colors.toml. The
        // terminal appliers source it (only when terminal = on) and consult it
        // role by role; an edition with none writes nothing.
        let overrides = overridesEnv(theme)
        if !overrides.isEmpty {
            try overrides.write(to: dir.appendingPathComponent("overrides.env"),
                                atomically: true, encoding: .utf8)
        }

        let backgroundDir = dir.appendingPathComponent("backgrounds", isDirectory: true)
        try FileManager.default.createDirectory(at: backgroundDir, withIntermediateDirectories: true)
        // The desktop image: the edition's own image, or the heavy-blur
        // variant when `wallpaper.blur` is on. Roles and extraction above
        // always read the sharp image; only the desktop-facing link moves.
        var desktopImage = image
        var backgroundName = image.lastPathComponent
        if theme.wallpaper.blur {
            desktopImage = try blurredVariant(of: image, cacheDir: Materialise.blurCacheDir)
            backgroundName = image.deletingPathExtension().lastPathComponent + "-blur.jpg"
        }
        try FileManager.default.createSymbolicLink(
            at: backgroundDir.appendingPathComponent(backgroundName), withDestinationURL: desktopImage)

        try writeThumbnail(from: desktopImage, to: dir.appendingPathComponent("preview.png"))
    }

    // Ported from Aether (https://github.com/omacom/aether)
    // Copyright (c) Bjarne Overli — MIT License
    //
    // wallpaper/blur.go CreateBlurredVariant: downscale the long side to 640,
    // a heavy Gaussian (sigma 32), then upscale back but never past 2560,
    // written as JPEG 92. Content-addressed on the source bytes, so the same
    // picture blurs once and every revision reuses the file.
    static var blurCacheDir: URL {
        URL(fileURLWithPath: Wallpapers.stateDir).appendingPathComponent("studio/blur")
    }

    // Gamma-space blur, matching Aether's Go implementation (which blurs the
    // 8-bit sRGB values directly) and the dashboard's preview. CoreImage's
    // default working space is linear sRGB, and blurring a dark picture there
    // lifts its midtones; a blur must not change the average colour.
    private static let blurContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
    ])

    static func blurredVariant(of image: URL, cacheDir: URL) throws -> URL {
        let data: Data
        do { data = try Data(contentsOf: image) }
        catch { throw ThemeError(message: "cannot read \(image.path) for blur") }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let dest = cacheDir.appendingPathComponent("blur-\(digest.prefix(16)).jpg")
        if FileManager.default.fileExists(atPath: dest.path) { return dest }

        guard let ci = CIImage(contentsOf: image) else {
            throw ThemeError(message: "cannot decode \(image.path) for blur")
        }
        let extent = ci.extent
        let long = max(extent.width, extent.height)
        guard long > 0 else { throw ThemeError(message: "empty image: \(image.path)") }
        let downScale = min(1.0, 640.0 / long)
        let down = downScale < 1
            ? ci.transformed(by: CGAffineTransform(scaleX: downScale, y: downScale)) : ci
        let small = down.extent
        let blurred = down.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 32.0])
            .cropped(to: small)
        let targetLong = min(long, 2560.0)
        let upScale = targetLong / max(small.width, small.height)
        let out = upScale == 1 ? blurred
            : blurred.transformed(by: CGAffineTransform(scaleX: upScale, y: upScale))
        do { try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true) }
        catch { throw ThemeError(message: "cannot create \(cacheDir.path): \(error.localizedDescription)") }
        let tmp = cacheDir.appendingPathComponent(".blur-\(digest.prefix(16)).tmp-\(ProcessInfo.processInfo.processIdentifier).jpg")
        // CoreImage's own JPEG writer. Scaling the CIImage to a fixed cache
        // size and writing with ImageIO instead came back ~12/255 brighter on
        // a dark 4K wallpaper; this writer colour-manages correctly.
        do {
            try blurContext.writeJPEGRepresentation(
                of: out, to: tmp, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                options: [kCGImageDestinationLossyCompressionQuality: 0.92] as [CIImageRepresentationOption: Any])
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw ThemeError(message: "cannot write \(tmp.path): \(error.localizedDescription)")
        }
        if FileManager.default.fileExists(atPath: dest.path) {
            try? FileManager.default.removeItem(at: tmp)   // lost a race
        } else {
            do { try FileManager.default.moveItem(at: tmp, to: dest) }
            catch {
                try? FileManager.default.removeItem(at: tmp)
                throw ThemeError(message: "cannot move the blur into \(dest.path): \(error.localizedDescription)")
            }
        }
        return dest
    }

    // A small PNG for the Themes tab, written without decoding the full
    // picture: ImageIO hands back a downsampled thumbnail.
    static func writeThumbnail(from image: URL, to dest: URL, maxPixel: Int = 640) throws {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let src = CGImageSourceCreateWithURL(image as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
              let out = CGImageDestinationCreateWithURL(dest as CFURL, "public.png" as CFString, 1, nil) else {
            throw ThemeError(message: "cannot make a preview of \(image.path)")
        }
        CGImageDestinationAddImage(out, thumb, nil)
        guard CGImageDestinationFinalize(out) else {
            throw ThemeError(message: "cannot write \(dest.path)")
        }
    }
}

// Loads a theme by library id, or from a JSON file when the argument is a
// path instead. `theme materialize` and `theme wallpaper` accept either.
func loadThemeArgument(_ raw: String, library: ThemeLibrary) throws -> Theme {
    if library.exists(id: raw) { return try library.load(id: raw) }
    let path = Wallpapers.resolved(raw)
    guard FileManager.default.fileExists(atPath: path) else {
        throw ThemeError(message: "no theme \"\(raw)\" in \(library.dir.path), and no such file: \(path)")
    }
    return try library.load(url: URL(fileURLWithPath: path))
}

// MARK: - Wallpaper files

enum Wallpapers {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "gif"]

    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }
    static var configDir: String {
        ProcessInfo.processInfo.environment["OMACOSY_CONFIG_DIR"] ?? "\(home)/.config/omacosy"
    }
    static var stateDir: String {
        ProcessInfo.processInfo.environment["OMACOSY_STATE_DIR"] ?? "\(home)/.local/state/omacosy"
    }
    static var derivedDir: String { "\(stateDir)/derived" }

    static func expand(_ raw: String) -> String {
        var s = raw
        if s.hasPrefix("~") { s = home + s.dropFirst() }
        s = s.replacingOccurrences(of: "$HOME", with: home)
        return s
    }

    static func resolved(_ raw: String) -> String {
        let expanded = expand(raw)
        let absolute = expanded.hasPrefix("/") ? expanded
            : FileManager.default.currentDirectoryPath + "/" + expanded
        return URL(fileURLWithPath: absolute).resolvingSymlinksInPath().path
    }

    // The same rule as omacosy-custom-theme: custom_wallpapers in
    // themes.conf (last line wins), else ~/Pictures/wallpapers.
    static func configuredDir() -> String {
        let fallback = "\(home)/Pictures/wallpapers"
        guard let text = try? String(contentsOfFile: "\(configDir)/themes.conf", encoding: .utf8) else {
            return fallback
        }
        var value: String?
        for line in text.components(separatedBy: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            guard line[..<eq].trimmingCharacters(in: .whitespaces) == "custom_wallpapers" else { continue }
            let v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !v.isEmpty { value = v }
        }
        return value.map(expand) ?? fallback
    }

    static func list(dir: String) throws -> [(name: String, path: String)] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir, isDirectory: &isDir) else {
            throw ThemeError(message: "wallpaper directory does not exist: \(dir)")
        }
        guard isDir.boolValue else { throw ThemeError(message: "not a directory: \(dir)") }
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else {
            throw ThemeError(message: "cannot read \(dir)")
        }
        var out: [(name: String, path: String)] = []
        for name in names {
            guard imageExtensions.contains((name as NSString).pathExtension.lowercased()) else { continue }
            let path = (dir as NSString).appendingPathComponent(name)
            var entryIsDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &entryIsDir), !entryIsDir.boolValue else { continue }
            out.append((name, path))
        }
        return out.sorted { $0.path < $1.path }
    }

    // Ported from Aether's wallpaper/local.go ScanDirectory: recursive,
    // hidden directories and symlinked directories skipped, files in
    // subfolders named by their path relative to the root.
    struct ScannedWallpaper {
        var path: String
        var name: String
        var size: Int64
        var modTime: Int64
        var key: String
    }

    static func scan(dir: String) -> [ScannedWallpaper] {
        let fm = FileManager.default
        let root = resolved(dir)
        let prefix = root.hasSuffix("/") ? root : root + "/"
        var out: [ScannedWallpaper] = []

        func walk(_ directory: String) {
            guard let names = try? fm.contentsOfDirectory(atPath: directory) else { return }
            for name in names.sorted() {
                let path = (directory as NSString).appendingPathComponent(name)
                if (try? fm.destinationOfSymbolicLink(atPath: path)) != nil { continue }
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
                if isDir.boolValue {
                    if name.hasPrefix(".") { continue }
                    walk(path)
                    continue
                }
                guard imageExtensions.contains((name as NSString).pathExtension.lowercased()) else { continue }
                let attrs = try? fm.attributesOfItem(atPath: path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                let modTime = Int64((attrs?[.modificationDate] as? Date ?? Date(timeIntervalSince1970: 0))
                    .timeIntervalSince1970)
                let rel = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : name
                out.append(ScannedWallpaper(path: path, name: rel, size: size,
                                            modTime: modTime, key: derivedKey(for: path)))
            }
        }
        walk(root)
        return out
    }

    // Must equal omacosy-custom-theme's key: first 16 hex of SHA-1(path).
    static func derivedKey(for path: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(path.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func pixelSize(_ path: String) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    struct RenameOutcome {
        var oldPath: String
        var newPath: String
        var indexUpdated = false
        var confUpdated = false
        var derivedMoved = false
        var themeIDs: [String] = []
        var warnings: [String] = []
    }

    // One step, every reference: the file, custom-index, day/night specs, the
    // derived cache (re-keyed, backgrounds relinked) and edition provenance.
    static func rename(old rawOld: String, new rawNew: String) throws -> RenameOutcome {
        let fm = FileManager.default
        let oldPath = resolved(rawOld)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: oldPath, isDirectory: &isDir), !isDir.boolValue else {
            throw ThemeError(message: "no such wallpaper: \(oldPath)")
        }
        let newPath: String
        if rawNew.contains("/") || rawNew.hasPrefix("~") || rawNew.contains("$HOME") {
            newPath = resolved(rawNew)
        } else {
            newPath = ((oldPath as NSString).deletingLastPathComponent as NSString)
                .appendingPathComponent(rawNew)
        }
        var outcome = RenameOutcome(oldPath: oldPath, newPath: newPath)
        if newPath == oldPath { return outcome }

        guard imageExtensions.contains((newPath as NSString).pathExtension.lowercased()) else {
            throw ThemeError(message: "the new name must keep an image extension (jpg, jpeg, png, webp, heic, gif)")
        }
        guard !fm.fileExists(atPath: newPath) else {
            throw ThemeError(message: "destination already exists: \(newPath)")
        }
        let newParent = (newPath as NSString).deletingLastPathComponent
        guard fm.fileExists(atPath: newParent, isDirectory: &isDir), isDir.boolValue else {
            throw ThemeError(message: "destination directory does not exist: \(newParent)")
        }
        do { try fm.moveItem(atPath: oldPath, toPath: newPath) }
        catch { throw ThemeError(message: "cannot move \(oldPath): \(error.localizedDescription)") }

        let indexURL = URL(fileURLWithPath: "\(stateDir)/custom-index")
        if let text = try? String(contentsOf: indexURL, encoding: .utf8),
           resolved(text.trimmingCharacters(in: .whitespacesAndNewlines)) == oldPath {
            do {
                try Data((newPath + "\n").utf8).write(to: indexURL)
                outcome.indexUpdated = true
            } catch {
                outcome.warnings.append("could not update \(indexURL.path)")
            }
        }

        let confURL = URL(fileURLWithPath: "\(configDir)/themes.conf")
        if fm.fileExists(atPath: confURL.path) {
            do { outcome.confUpdated = try updateSpecs(at: confURL, oldPath: oldPath, newPath: newPath) }
            catch let e as ThemeError { outcome.warnings.append(e.message) }
        }

        let oldDerived = "\(derivedDir)/\(derivedKey(for: oldPath))"
        let newDerived = "\(derivedDir)/\(derivedKey(for: newPath))"
        var derivedIsDir: ObjCBool = false
        if fm.fileExists(atPath: oldDerived, isDirectory: &derivedIsDir), derivedIsDir.boolValue {
            if fm.fileExists(atPath: newDerived) {
                // the new path already has a current cache: drop the stale one
                try? fm.removeItem(atPath: oldDerived)
            } else {
                try? fm.moveItem(atPath: oldDerived, toPath: newDerived)
            }
            rebuildBackgrounds(derived: newDerived, wallpaper: newPath)
            outcome.derivedMoved = true
        }

        let library = ThemeLibrary()
        var warnings: [String] = []
        for var theme in library.loadAll(warnings: &warnings) {
            guard let recorded = theme.wallpaper.path, resolved(recorded) == oldPath else { continue }
            theme.wallpaper.path = newPath
            theme.updated = isoNow()
            do {
                try library.write(theme)
                outcome.themeIDs.append(theme.id)
            } catch let e as ThemeError {
                outcome.warnings.append(e.message)
            }
        }
        outcome.warnings.append(contentsOf: warnings)
        return outcome
    }

    static func rebuildBackgrounds(derived: String, wallpaper: String) {
        let fm = FileManager.default
        let backgrounds = (derived as NSString).appendingPathComponent("backgrounds")
        if let items = try? fm.contentsOfDirectory(atPath: backgrounds) {
            for item in items {
                try? fm.removeItem(atPath: (backgrounds as NSString).appendingPathComponent(item))
            }
        }
        try? fm.createDirectory(atPath: backgrounds, withIntermediateDirectories: true)
        let link = (backgrounds as NSString).appendingPathComponent((wallpaper as NSString).lastPathComponent)
        try? fm.createSymbolicLink(atPath: link, withDestinationPath: wallpaper)
    }

    // day=/night= values say: "gruvbox", "gruvbox/2-flower.webp", a bare
    // filename in the custom folder, or an absolute path. Only the last two
    // can be this file; everything else is left byte-for-byte.
    static func updateSpecs(at url: URL, oldPath: String, newPath: String) throws -> Bool {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        let hadTrailingNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hadTrailingNewline { lines.removeLast() }
        let wallpaperDir = resolved(configuredDir())
        let oldName = (oldPath as NSString).lastPathComponent
        let newName = (newPath as NSString).lastPathComponent
        let oldParent = (oldPath as NSString).deletingLastPathComponent
        let newParent = (newPath as NSString).deletingLastPathComponent
        var changed = false
        for (i, line) in lines.enumerated() {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard key == "day" || key == "night" else { continue }
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            let replacement: String?
            if value.hasPrefix("/") || value.hasPrefix("~") || value.hasPrefix("$HOME") {
                replacement = resolved(value) == oldPath ? newPath : nil
            } else if value.contains("/") {
                replacement = nil                       // <stock theme>/<wallpaper>
            } else if oldParent == wallpaperDir && value == oldName {
                replacement = newParent == wallpaperDir ? newName : newPath
            } else {
                replacement = nil
            }
            if let replacement {
                lines[i] = "\(key)=\(replacement)"
                changed = true
            }
        }
        guard changed else { return false }
        var out = lines.joined(separator: "\n")
        if hadTrailingNewline { out += "\n" }
        do { try Data(out.utf8).write(to: url) }
        catch { throw ThemeError(message: "cannot update \(url.path): \(error.localizedDescription)") }
        return true
    }

    struct TrashOutcome {
        var path: String
        var trashedTo: String
        var derivedRemoved = false
        var indexCleared = false
    }

    static func trash(_ rawPath: String) throws -> TrashOutcome {
        let fm = FileManager.default
        let path = resolved(rawPath)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            throw ThemeError(message: "no such wallpaper: \(path)")
        }
        var resulting: NSURL?
        do { try fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting) }
        catch { throw ThemeError(message: "cannot move \(path) to Trash: \(error.localizedDescription)") }
        var outcome = TrashOutcome(path: path, trashedTo: resulting?.path ?? "Trash")

        let derived = "\(derivedDir)/\(derivedKey(for: path))"
        if fm.fileExists(atPath: derived) {
            try? fm.removeItem(atPath: derived)
            outcome.derivedRemoved = true
        }
        let indexURL = URL(fileURLWithPath: "\(stateDir)/custom-index")
        if let text = try? String(contentsOf: indexURL, encoding: .utf8),
           resolved(text.trimmingCharacters(in: .whitespacesAndNewlines)) == path {
            try? fm.removeItem(at: indexURL)
            outcome.indexCleared = true
        }
        return outcome
    }
}

func fileSize(_ path: String) -> Int? {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
    return (attrs[.size] as? NSNumber)?.intValue
}

func humanSize(_ bytes: Int) -> String {
    if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576) }
    if bytes >= 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
    return "\(bytes) B"
}

func padded(_ value: String, _ width: Int) -> String {
    value + String(repeating: " ", count: max(0, width - value.count))
}

func themeError(_ error: Error) -> Never {
    if let e = error as? ThemeError { fail(e.message) }
    fail("\(error)")
}

// MARK: - CLI

let themecoreVersion = "0.11.0"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("omacosy-themecore: \(message)\n".data(using: .utf8)!)
    exit(1)
}

func warn(_ message: String) {
    FileHandle.standardError.write("omacosy-themecore: warning: \(message)\n".data(using: .utf8)!)
}

func usage() -> Never {
    FileHandle.standardError.write("""
    usage: omacosy-themecore color convert <hex> [--to rgb|hsl|oklab|oklch] [--json]
           omacosy-themecore color contrast <a> <b> [--json]
           omacosy-themecore color adjust <hex> [--vibrance N] [--saturation N] [--contrast N]
                                          [--brightness N] [--shadows N] [--highlights N]
                                          [--hue-shift N] [--temperature N] [--tint N]
                                          [--black-point N] [--white-point N] [--gamma N] [--json]
           omacosy-themecore color darken <hex> <percent> [--json]
           omacosy-themecore color lighten <hex> <percent> [--json]
           omacosy-themecore color gradient <start> <end> [--steps N] [--json]
           omacosy-themecore color from-color <hex> [--json]
           omacosy-themecore curve lut --points "x,y;x,y" [--json]
           omacosy-themecore presets [--json]
           omacosy-themecore modes [--json]
           omacosy-themecore template apps [--json]
           omacosy-themecore template vars --colors CSV [extended flags] [--light]
                                           [--overrides JSON] [--recompute] [--syntax]
                                           [--syntax-variety ID] [--json]
           omacosy-themecore template render --colors CSV (--file PATH|--text STRING)
                                           [--out FILE] [extended flags] [--light]
                                           [--overrides JSON] [--recompute]
                                           [--syntax-variety ID] [--json]
           omacosy-themecore theme list [--json]
           omacosy-themecore theme show <id> [--json]
           omacosy-themecore theme save [<file>|-] [--id ID] [--name NAME] [--replace] [--json] [--media-from FILE] [--edited]
           omacosy-themecore theme delete <id> [--json]
           omacosy-themecore theme rename <id> <new name> [--json]
           omacosy-themecore theme favorite <id> [--on|--off] [--json]
           omacosy-themecore theme duplicate <id> [--id ID] [--name NAME] [--json]
           omacosy-themecore theme migrate [--dry-run] [--json]
           omacosy-themecore theme import <file> [--id ID] [--name NAME] [--format json|toml|colors-toml|base16] [--replace|--rename] [--json]
           omacosy-themecore theme export <id> [--out PATH | --bundle DIR] [--templates DIR] [--json]
           omacosy-themecore theme materialize <id|theme file> [--wallpaper IMAGE] [--json]
           omacosy-themecore theme wallpaper <id|theme file> [--source] [--json]
           omacosy-themecore wallpaper list [--dir DIR] [--json]
           omacosy-themecore wallpaper scan [--dir DIR] [--json]
           omacosy-themecore wallpaper info <path> [--json]
           omacosy-themecore wallpaper rename <old> <new> [--json]
           omacosy-themecore wallpaper trash <path> [--json]
           omacosy-themecore palette extract <image> [--mode ID] [--light] [--no-cache] [--json]
           omacosy-themecore palette dominant <image> [--count N] [--json]
           omacosy-themecore palette strips <image> [--light] [--no-cache] [--json]
           omacosy-themecore palette generate --colors CSV [--counts CSV|--weights CSV]
                                           [--mode ID] [--light] [--normalize] [--json]
           omacosy-themecore palette magic <image> [--roles] [--no-cache] [--json]
           omacosy-themecore palette roles --colors CSV [--accent HEX] [--json]
           omacosy-themecore palette roles --image PATH [--mode ID] [--light] [--json]
           omacosy-themecore palette operator --colors CSV [--json]
           omacosy-themecore palette syntax --colors CSV [--variety ID] [--operator HEX] [--syntax-json JSON] [--json]
           omacosy-themecore palette render --colors CSV [--accent HEX] [--cursor HEX]
                                           [--selection-foreground HEX] [--selection-background HEX]
                                           [12 adjustment flags] [--curve "x,y;x,y"] [--json]
           omacosy-themecore palette suggest-mode <image> [--json]
           omacosy-themecore palette quantize --pixels-file PATH [--count N] [--json]
           omacosy-themecore palette analyze <op> ...
           omacosy-themecore image info <path> [--json]
           omacosy-themecore image histogram <path> [--json]
           omacosy-themecore image render <path> [--filters JSON|@FILE] [--preset NAME]
                                           [--out FILE] [--max N] [--quality Q] [--json]
           omacosy-themecore image downscale <path> --out FILE [--max N] [--quality Q] [--json]
           omacosy-themecore image auto levels|contrast|white-balance <path> [--json]
           omacosy-themecore image presets [--json]
           omacosy-themecore image presets custom list [--json]
           omacosy-themecore image presets custom save --name NAME
                                             [--filters JSON|@FILE] [filter flags] [--json]
           omacosy-themecore image presets custom delete --name NAME [--json]
           omacosy-themecore image presets custom import <file> [--json]
           omacosy-themecore image presets custom export <file> [--json]
           omacosy-themecore version [--json]

    """.data(using: .utf8)!)
    exit(2)
}

func printJSON(_ object: Any) -> Never {
    do {
        let data = try JSONSerialization.data(withJSONObject: object,
                                              options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        print(String(data: data, encoding: .utf8)!)
        exit(0)
    } catch {
        fail("could not encode JSON: \(error.localizedDescription)")
    }
}

var args = Array(CommandLine.arguments.dropFirst())

func takeFlag(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard i + 1 < args.count else { fail("\(name) needs a value") }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}

func takeBool(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

func takeNumber(_ name: String) -> Double? {
    guard let raw = takeFlag(name) else { return nil }
    guard let value = Double(raw) else { fail("\(name): not a number: \(raw)") }
    return value
}

func normalizedHex(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespaces)
    if !s.hasPrefix("#") { s = "#" + s }
    guard ColorMath.hexUInt32(s) != nil else {
        fail("invalid hex colour \"\(raw)\" (expected #rrggbb)")
    }
    return s
}

func hexArgument(_ label: String) -> String {
    guard let raw = args.first else { usage() }
    args.removeFirst()
    return normalizedHex(raw)
}

func hexListArgument(_ raw: String) -> [String] {
    let parts = raw.split(separator: ",").map { normalizedHex(String($0)) }
    if parts.isEmpty { fail("empty colour list") }
    return parts
}

// A JSON object of string values, for --overrides.
func jsonStringMap(_ raw: String, label: String) -> [String: String] {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data),
          let map = object as? [String: Any] else {
        fail("\(label) must be a JSON object of strings")
    }
    var out: [String: String] = [:]
    for (key, value) in map {
        guard let text = value as? String else { fail("\(label).\(key) must be a string") }
        out[key] = text
    }
    return out
}

// Where the Aether-derived app templates live (config/theme-templates in the
// repo). The explicit flag wins, then OMACOSY_TEMPLATES_DIR, then
// OMACOSY_REPO, then the repo found by resolving ~/.local/bin/theme-set — the
// same door the dashboard uses. An installed Omacosy keeps its repo, so the
// default works out of the box; tests and unusual layouts pass the flag.
func repoTemplatesDir(_ override: String?) -> String {
    if let override { return Wallpapers.resolved(override) }
    let env = ProcessInfo.processInfo.environment
    if let dir = env["OMACOSY_TEMPLATES_DIR"], !dir.isEmpty { return Wallpapers.resolved(dir) }
    if let repo = env["OMACOSY_REPO"], !repo.isEmpty { return repo + "/config/theme-templates" }
    let link = NSHomeDirectory() + "/.local/bin/theme-set"
    if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link), target.hasPrefix("/") {
        let repo = ((target as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        return repo + "/config/theme-templates"
    }
    fail("cannot find the theme templates; pass --templates DIR or set OMACOSY_TEMPLATES_DIR")
}

// The shell pipeline that owns the terminal-tool writers, or nil when it is
// not installed. OMACOSY_TERM_AUTO_THEME_BIN wins for tests.
func termAutoThemeBin() -> String? {
    let env = ProcessInfo.processInfo.environment
    if let bin = env["OMACOSY_TERM_AUTO_THEME_BIN"], !bin.isEmpty { return bin }
    let path = NSHomeDirectory() + "/.local/bin/omacosy-term-auto-theme"
    return FileManager.default.isExecutableFile(atPath: path) ? path : nil
}

// Phase 9: write the shareable bundle into a directory — the theme record,
// its flat colors.toml, the Aether-derived app configs (Zed, the VS Code
// extension, neovim.lua) and, via omacosy-term-auto-theme's own writers, the
// terminal-tool configs so an export matches what an apply produces. Ported
// from Aether's GenerateOnly / applier_zed / applier_vscode
// (https://github.com/omacom/aether, MIT).
func exportBundle(_ theme: Theme, to path: String, templates: String?) throws -> String {
    let dir = Wallpapers.resolved(path)
    try FileManager.default.createDirectory(at: URL(fileURLWithPath: dir),
                                            withIntermediateDirectories: true)

    try ThemeLibrary.writeAtomically(try theme.canonicalData(),
                                     to: URL(fileURLWithPath: dir + "/\(theme.id).toml"))

    let rendered = theme.palette.rendered()
    try Materialise.colorsToml(rendered, mode: theme.palette.resolvedMode)
        .write(toFile: dir + "/colors.toml", atomically: true, encoding: .utf8)

    let overrides = Materialise.overridesEnv(theme)
    if !overrides.isEmpty {
        try overrides.write(toFile: dir + "/overrides.env", atomically: true, encoding: .utf8)
    }

    let root = repoTemplatesDir(templates)
    var base = ThemeVariables.build(colors: rendered.colors, extended: rendered.extended,
                                    light: theme.palette.resolvedMode == "light")
    ThemeVariables.addSyntaxRoles(&base, colors: rendered.colors,
                                  extended: rendered.extended,
                                  variety: theme.palette.syntax)
    base["theme_name"] = theme.name
    base["theme_slug"] = theme.id

    func render(_ relative: String, app: String) throws -> String {
        let file = root + "/" + relative
        guard let content = try? String(contentsOfFile: file, encoding: .utf8) else {
            throw ThemeError(message: "missing theme template: \(file)")
        }
        var overrides = theme.appOverrides[app] ?? [:]
        // The theme-wide pin rides as an override so RecomputeDerived keeps
        // it when a per-app base colour changes; a per-app value still wins.
        if let pin = rendered.extended.operatorPin, overrides["operator"] == nil {
            overrides["operator"] = pin
        }
        for (role, hex) in rendered.extended.syntax where overrides[role] == nil {
            overrides[role] = hex
        }
        let merged = ThemeVariables.merged(base, overrides: overrides,
                                          variety: theme.palette.syntax)
        return TemplateEngine.process(content, merged)
    }

    try render("zed.json", app: "zed")
        .write(toFile: dir + "/zed.json", atomically: true, encoding: .utf8)

    let vscode = dir + "/vscode-extension"
    try FileManager.default.createDirectory(at: URL(fileURLWithPath: vscode + "/themes"),
                                            withIntermediateDirectories: true)
    try render("vscode-extension/package.json", app: "vscode")
        .write(toFile: vscode + "/package.json", atomically: true, encoding: .utf8)
    try render("vscode-extension/themes/theme.json", app: "vscode")
        .write(toFile: vscode + "/themes/theme.json", atomically: true, encoding: .utf8)

    try render("neovim.lua", app: "nvim")
        .write(toFile: dir + "/neovim.lua", atomically: true, encoding: .utf8)

    // The terminal-tool configs come from the shell pipeline's own writers, so
    // an export matches what an apply produces. Absent or failing, the bundle
    // still carries the record and the editor configs.
    if let script = termAutoThemeBin() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: script)
        proc.arguments = ["export-theme", dir, dir, theme.name, theme.palette.syntax]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                warn("the terminal app export failed (status \(proc.terminationStatus))")
            }
        } catch {
            warn("could not run \(script): \(error.localizedDescription)")
        }
    }

    return dir
}

// The palette + extended colours a template verb renders from.
func templateExtended(_ colorsRaw: String?) -> (colors: [String], extended: Extended, syntax: String) {
    guard let colorsRaw else { fail("--colors is required (#rrggbb,...)") }
    let colors = hexListArgument(colorsRaw)
    guard colors.count == 16 else { fail("--colors needs exactly 16 colours") }
    var extended = Extended.defaults(for: colors)
    if let v = takeFlag("--accent") { extended.accent = normalizedHex(v) }
    if let v = takeFlag("--cursor") { extended.cursor = normalizedHex(v) }
    if let v = takeFlag("--selection-foreground") { extended.selectionForeground = normalizedHex(v) }
    if let v = takeFlag("--selection-background") { extended.selectionBackground = normalizedHex(v) }
    if let v = takeFlag("--operator") { extended.operatorPin = normalizedHex(v) }
    let syntax = takeFlag("--syntax-variety") ?? "classic"
    guard ["classic", "grouped", "neighboring", "expressive"].contains(syntax) else {
        fail("--syntax-variety must be classic, grouped, neighboring or expressive")
    }
    return (colors, extended, syntax)
}

func intListArgument(_ raw: String) -> [Int] {
    let parts = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    if parts.isEmpty { fail("empty number list") }
    return parts.map {
        guard let n = Int($0) else { fail("not a whole number: \($0)") }
        return n
    }
}

func doubleListArgument(_ raw: String) -> [Double] {
    let parts = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    if parts.isEmpty { fail("empty number list") }
    return parts.map {
        guard let n = Double($0) else { fail("not a number: \($0)") }
        return n
    }
}

// The 12 adjustment flags, shared by `color adjust` and `palette render`.
func takeAdjustments() -> Adjustments {
    var a = Adjustments()
    if let v = takeNumber("--vibrance") { a.vibrance = v }
    if let v = takeNumber("--saturation") { a.saturation = v }
    if let v = takeNumber("--contrast") { a.contrast = v }
    if let v = takeNumber("--brightness") { a.brightness = v }
    if let v = takeNumber("--shadows") { a.shadows = v }
    if let v = takeNumber("--highlights") { a.highlights = v }
    if let v = takeNumber("--hue-shift") { a.hueShift = v }
    if let v = takeNumber("--temperature") { a.temperature = v }
    if let v = takeNumber("--tint") { a.tint = v }
    if let v = takeNumber("--black-point") { a.blackPoint = v }
    if let v = takeNumber("--white-point") { a.whitePoint = v }
    if let v = takeNumber("--gamma") { a.gamma = v }
    return a
}

// "x,y;x,y"; empty means no curve. Same validation as the record parser:
// values inside 0...1, x strictly increasing.
func curvePointsArgument(_ raw: String) -> [[Double]] {
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return [] }
    var out: [[Double]] = []
    for pair in trimmed.split(separator: ";") {
        let parts = pair.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]),
              x >= 0, x <= 1, y >= 0, y <= 1 else {
            fail("--curve must be \"x,y;x,y\" with values inside 0...1")
        }
        if let last = out.last, x <= last[0] {
            fail("--curve x values must strictly increase")
        }
        out.append([x, y])
    }
    return out
}

// `image render --filters`: an inline JSON object or @path to one.
func imageFiltersJSON(_ raw: String) -> [String: Any] {
    let text: String
    if raw.hasPrefix("@") {
        let path = Wallpapers.resolved(String(raw.dropFirst()))
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            fail("cannot read \(path)")
        }
        text = contents
    } else {
        text = raw
    }
    guard let data = text.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        fail("--filters must be a JSON object or @file")
    }
    return object
}

// The individual image-filter flags, layered over --preset / --filters. Kept
// beside the other CLI parsing so the dashboard and the CLI speak one
// vocabulary.
func takeImageFilterFlags(_ f: inout ImageFilters) {
    if let v = takeNumber("--blur") { f.blur = v }
    if let v = takeNumber("--brightness") { f.brightness = v }
    if let v = takeNumber("--contrast") { f.contrast = v }
    if let v = takeNumber("--saturation") { f.saturation = v }
    if let v = takeNumber("--hue-rotate") { f.hueRotate = v }
    if let v = takeNumber("--sepia") { f.sepia = v }
    if let v = takeNumber("--invert") { f.invert = v }
    if let v = takeNumber("--exposure") { f.exposure = v }
    if let v = takeNumber("--vignette") { f.vignette = v }
    if let v = takeNumber("--sharpen") { f.sharpen = v }
    if let v = takeNumber("--grain") { f.grain = v }
    if let v = takeNumber("--oil-paint") { f.oilPaint = v }
    if let v = takeNumber("--pixelate") { f.pixelate = v }
    if let v = takeNumber("--clarity") { f.clarity = v }
    if let v = takeNumber("--fade") { f.fade = v }
    if let v = takeNumber("--posterize") { f.posterize = v }
    if let v = takeNumber("--noise") { f.noise = v }
    if let v = takeNumber("--shadows") { f.shadows = v }
    if let v = takeNumber("--highlights") { f.highlights = v }
    if let v = takeNumber("--temperature") { f.temperature = v }
    if let v = takeNumber("--tint") { f.tint = v }
    if let v = takeNumber("--color-filter-hue") { f.colorFilterHue = v }
    if let v = takeNumber("--color-filter-strength") { f.colorFilterStrength = v }
    if let v = takeNumber("--palette-strength") { f.paletteStrength = v }
    if let v = takeNumber("--rotate") { f.rotate = v }
    if let v = takeNumber("--strength") { f.strength = v }
    if let v = takeFlag("--curve") { f.curvePoints = curvePointsArgument(v) }
    if let v = takeFlag("--palette") { f.paletteStops = hexListArgument(v) }
    if let v = takeFlag("--crop") {
        let parts = v.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4, parts.allSatisfy({ $0 != nil }) else {
            fail("--crop must be \"x,y,w,h\"")
        }
        f.cropX = parts[0]!; f.cropY = parts[1]!; f.cropW = parts[2]!; f.cropH = parts[3]!
    }
    if let v = takeFlag("--resize") {
        let parts = v.lowercased().split(separator: "x").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, parts.allSatisfy({ $0 != nil && $0! > 0 }) else {
            fail("--resize must be \"WxH\"")
        }
        f.resizeW = parts[0]!; f.resizeH = parts[1]!
    }
    if takeBool("--flip-h") { f.flipH = true }
    if takeBool("--flip-v") { f.flipV = true }
}

func noExtraArguments() {
    if !args.isEmpty { usage() }
}

let jsonOut = takeBool("--json")

guard let verb = args.first else { usage() }
args.removeFirst()

switch verb {
case "version":
    if jsonOut {
        printJSON(["name": "omacosy-themecore", "version": themecoreVersion])
    }
    print("omacosy-themecore \(themecoreVersion)")
    exit(0)

case "color":
    guard let sub = args.first else { usage() }
    args.removeFirst()

    switch sub {
    case "convert":
        let hex = hexArgument("hex")
        let target = takeFlag("--to") ?? "rgb"
        noExtraArguments()
        switch target {
        case "rgb":
            let c = ColorMath.rgb(fromHex: hex)
            if jsonOut {
                printJSON(["input": hex, "format": "rgb", "r": c.r, "g": c.g, "b": c.b,
                           "string": "rgb(\(ColorMath.clampByte(c.r)),\(ColorMath.clampByte(c.g)),\(ColorMath.clampByte(c.b)))"])
            }
            print("rgb(\(ColorMath.clampByte(c.r)),\(ColorMath.clampByte(c.g)),\(ColorMath.clampByte(c.b)))")
        case "hsl":
            let c = ColorMath.hsl(fromHex: hex)
            if jsonOut { printJSON(["input": hex, "format": "hsl", "h": c.h, "s": c.s, "l": c.l]) }
            print(String(format: "hsl(%.1f, %.1f%%, %.1f%%)", c.h, c.s, c.l))
        case "oklab":
            let c = ColorMath.oklab(fromHex: hex)
            if jsonOut { printJSON(["input": hex, "format": "oklab", "l": c.l, "a": c.a, "b": c.b]) }
            print(String(format: "oklab(%.4f, %.4f, %.4f)", c.l, c.a, c.b))
        case "oklch":
            let c = ColorMath.oklch(fromHex: hex)
            if jsonOut { printJSON(["input": hex, "format": "oklch", "l": c.l, "c": c.c, "h": c.h]) }
            print(String(format: "oklch(%.4f, %.4f, %.1f)", c.l, c.c, c.h))
        default:
            fail("unknown format: \(target) (valid: rgb, hsl, oklab, oklch)")
        }
        exit(0)

    case "contrast":
        guard args.count == 2 else { usage() }
        let a = normalizedHex(args[0]), b = normalizedHex(args[1])
        let ratio = ColorMath.contrastRatio(a, b)
        let aaLarge = ratio >= 3.0, aa = ratio >= 4.5, aaaLarge = ratio >= 4.5, aaa = ratio >= 7.0
        if jsonOut {
            printJSON(["color1": a, "color2": b, "ratio": ratio,
                       "wcag": ["aa_large": aaLarge, "aa": aa, "aaa_large": aaaLarge, "aaa": aaa]])
        }
        print(String(format: "Contrast ratio: %.2f:1", ratio))
        print("  AA large text:  \(aaLarge ? "PASS" : "FAIL")")
        print("  AA normal text: \(aa ? "PASS" : "FAIL")")
        print("  AAA large text: \(aaaLarge ? "PASS" : "FAIL")")
        print("  AAA normal text: \(aaa ? "PASS" : "FAIL")")
        exit(0)

    case "adjust":
        let a = takeAdjustments()
        let hex = hexArgument("hex")
        noExtraArguments()
        let out = adjustColor(hex, a)
        if jsonOut { printJSON(["input": hex, "output": out]) }
        print(out)
        exit(0)

    case "darken", "lighten":
        let hex = hexArgument("hex")
        guard let raw = args.first else { usage() }
        args.removeFirst()
        guard let percent = Double(raw) else { fail("percent: not a number: \(raw)") }
        noExtraArguments()
        let out = sub == "darken" ? ColorMath.darkened(hex, percent)
                                  : ColorMath.lightened(hex, percent)
        if jsonOut { printJSON(["input": hex, "percent": percent, "output": out]) }
        print(out)
        exit(0)

    case "gradient":
        guard args.count >= 2 else { usage() }
        let start = normalizedHex(args[0]), end = normalizedHex(args[1])
        args.removeFirst(2)
        var steps = 16
        if let raw = takeFlag("--steps") {
            guard let n = Int(raw), n >= 2, n <= 256 else {
                fail("--steps must be a whole number between 2 and 256")
            }
            steps = n
        }
        noExtraArguments()
        let colors = ColorMath.gradient(from: start, to: end, steps: steps)
        if jsonOut { printJSON(["start": start, "end": end, "steps": steps, "colors": colors]) }
        colors.forEach { print($0) }
        exit(0)

    case "from-color":
        let hex = hexArgument("hex")
        noExtraArguments()
        let colors = ColorMath.paletteFromColor(hex)
        if jsonOut { printJSON(["input": hex, "colors": colors]) }
        colors.forEach { print($0) }
        exit(0)

    case "roundtrip":
        let hex = hexArgument("hex")
        noExtraArguments()
        let oklabHex = ColorMath.hex(fromOKLab: ColorMath.oklab(fromHex: hex))
        let oklchHex = ColorMath.hex(fromOKLCH: ColorMath.oklch(fromHex: hex))
        let hslHex = ColorMath.hex(fromHSL: ColorMath.hsl(fromHex: hex))
        if jsonOut { printJSON(["input": hex, "oklab": oklabHex, "oklch": oklchHex, "hsl": hslHex]) }
        print(oklabHex); print(oklchHex); print(hslHex)
        exit(0)

    default:
        usage()
    }

case "curve":
    guard let sub = args.first else { usage() }
    args.removeFirst()

    switch sub {
    case "lut":
        let points = curvePointsArgument(takeFlag("--points") ?? "")
        noExtraArguments()
        let lut = ToneCurve.lut(points) ?? ToneCurve.identity
        if jsonOut { printJSON(["lut": lut.map { Int($0) }]) }
        lut.forEach { print($0) }
        exit(0)

    default:
        usage()
    }

case "presets":
    noExtraArguments()
    if jsonOut {
        printJSON(Presets.all.map { ["name": $0.name, "mode": $0.mode, "colors": $0.colors] })
    }
    for preset in Presets.all { print(preset.name) }
    exit(0)

case "modes":
    noExtraArguments()
    if jsonOut {
        let groups: [[String: Any]] = Modes.groups.map { group in
            [
                "id": group.id,
                "label": group.label,
                "defaultOpen": group.defaultOpen,
                "modes": Modes.all.filter { $0.group == group.id }.map {
                    ["value": $0.value, "label": $0.label, "description": $0.description]
                },
            ]
        }
        printJSON(["count": Modes.all.count, "default": Modes.defaultMode, "groups": groups])
    }
    print("\(Modes.defaultMode) (the default; Omacosy's bridge, built in Phase 2)")
    for group in Modes.groups {
        print(group.label)
        for mode in Modes.all where mode.group == group.id {
            print("  \(padded(mode.value, 22))  \(mode.label)")
        }
    }
    exit(0)

case "template":
    guard let sub = args.first else { usage() }
    args.removeFirst()
    switch sub {
    case "apps":
        noExtraArguments()
        if jsonOut {
            let payload: [[String: Any]] = Templates.apps.map { app in
                ["id": app.id, "name": app.name,
                 "roles": app.roles.map { ["key": $0.key, "label": $0.label, "source": $0.source] }]
            }
            printJSON(["apps": payload])
        }
        for app in Templates.apps { print("\(app.id)\t\(app.name)\t\(app.roles.count) roles") }
        exit(0)

    // The Aether variable map for a palette — the export path's building
    // block and the fixture door for it. `--recompute` applies Aether's
    // mergeTemplateVariables semantics to `--overrides` (a per-app merge);
    // without it the overrides win last, as BuildVariables does.
    case "vars":
        let extended = templateExtended(takeFlag("--colors"))
        let light = takeBool("--light")
        let includeSyntax = takeBool("--syntax")
        var overrides = takeFlag("--overrides").map { jsonStringMap($0, label: "--overrides") } ?? [:]
        let recompute = takeBool("--recompute")
        noExtraArguments()
        var vars = ThemeVariables.build(colors: extended.colors, extended: extended.extended, light: light)
        if includeSyntax {
            ThemeVariables.addSyntaxRoles(&vars, colors: extended.colors,
                                          extended: extended.extended,
                                          variety: extended.syntax)
        }
        if let pin = extended.extended.operatorPin, overrides["operator"] == nil {
            overrides["operator"] = pin
        }
        for (key, value) in overrides where !value.isEmpty { vars[key] = value }
        if recompute {
            ThemeVariables.recomputeDerived(&vars, overrides: overrides,
                                            variety: extended.syntax)
        }
        if jsonOut { printJSON(vars) }
        for key in vars.keys.sorted() { print("\(key)=\(vars[key]!)") }
        exit(0)

    // Render one template with the Aether variable map. The exporter passes
    // --file; tests pass --text.
    case "render":
        let extended = templateExtended(takeFlag("--colors"))
        let light = takeBool("--light")
        var overrides = takeFlag("--overrides").map { jsonStringMap($0, label: "--overrides") } ?? [:]
        let recompute = takeBool("--recompute")
        let text = takeFlag("--text")
        let file = takeFlag("--file")
        let out = takeFlag("--out")
        noExtraArguments()
        var vars = ThemeVariables.build(colors: extended.colors, extended: extended.extended, light: light)
        ThemeVariables.addSyntaxRoles(&vars, colors: extended.colors,
                                      extended: extended.extended,
                                      variety: extended.syntax)
        if let pin = extended.extended.operatorPin, overrides["operator"] == nil {
            overrides["operator"] = pin
        }
        for (key, value) in overrides where !value.isEmpty { vars[key] = value }
        if recompute {
            ThemeVariables.recomputeDerived(&vars, overrides: overrides,
                                            variety: extended.syntax)
        }
        let template: String
        if let text {
            template = text
        } else if let file, let contents = try? String(contentsOfFile: Wallpapers.resolved(file),
                                                       encoding: .utf8) {
            template = contents
        } else {
            fail("template render needs --file PATH or --text STRING")
        }
        let rendered = TemplateEngine.process(template, vars)
        guard let out else {
            FileHandle.standardOutput.write(rendered.data(using: .utf8)!)
            if !rendered.hasSuffix("\n") { print("") }
            exit(0)
        }
        let target = Wallpapers.resolved(out)
        do { try rendered.write(toFile: target, atomically: true, encoding: .utf8) }
        catch { fail("cannot write \(target): \(error.localizedDescription)") }
        if jsonOut { printJSON(["out": target, "bytes": rendered.utf8.count]) }
        print(target)
        exit(0)

    default:
        usage()
    }

case "theme":
    guard let sub = args.first else { usage() }
    args.removeFirst()
    let library = ThemeLibrary()

    switch sub {
    case "list":
        noExtraArguments()
        var warnings: [String] = []
        let themes = library.loadAll(warnings: &warnings)
        for warning in warnings { warn(warning) }
        if jsonOut { printJSON(themes.map { $0.canonicalObject() }) }
        let idWidth = themes.map { $0.id.count }.max() ?? 0
        for theme in themes {
            var flags: [String] = []
            if theme.primary { flags.append("primary") }
            if theme.favorite { flags.append("favorite") }
            let suffix = flags.isEmpty ? "" : "  (\(flags.joined(separator: ", ")))"
            print(padded(theme.id, idWidth) + "  " + theme.name + suffix)
        }
        exit(0)

    case "show":
        do {
            guard let id = args.first else { throw ThemeError(message: "theme show needs an id") }
            args.removeFirst()
            noExtraArguments()
            let theme = try library.load(id: id)
            // The record's own bytes (TOML for anything this build wrote),
            // or the object as JSON when the caller asks -- the dashboard
            // reads it that way.
            if jsonOut { printJSON(theme.canonicalObject()) }
            else { FileHandle.standardOutput.write(try theme.canonicalData()) }
            exit(0)
        } catch { themeError(error) }

    case "materialize":
        do {
            let wallpaperFlag = takeFlag("--wallpaper")
            let raw = args.first
            if raw != nil { args.removeFirst() }
            noExtraArguments()
            let theme: Theme
            if let path = wallpaperFlag {
                // The routing query omacosy-custom-theme asks: the primary
                // edition for a wallpaper, or the earliest remaining one as
                // the defensive fallback when no primary is flagged.
                // Both sides resolve through symlinks so a /tmp spelling and
                // a /private/tmp spelling of one file still match.
                let resolved = URL(fileURLWithPath: Wallpapers.resolved(path))
                    .resolvingSymlinksInPath().path
                var warnings: [String] = []
                let group = library.loadAll(warnings: &warnings).filter { theme in
                    guard let recorded = theme.wallpaper.path else { return false }
                    return URL(fileURLWithPath: Wallpapers.resolved(recorded))
                        .resolvingSymlinksInPath().path == resolved
                }
                for warning in warnings { warn(warning) }
                let pick = group.first(where: { $0.primary })
                    ?? group.sorted { ($0.created ?? "", $0.id) < ($1.created ?? "", $1.id) }.first
                guard let found = pick else {
                    throw ThemeError(message: "no theme is recorded for \(resolved)")
                }
                theme = found
            } else if let raw {
                theme = try loadThemeArgument(raw, library: library)
            } else {
                throw ThemeError(message: "theme materialize needs an id, a JSON file or --wallpaper <image>")
            }
            let image = try Materialise.liveImage(of: theme, library: library)
            let dir = try Materialise.materialize(theme, library: library)
            let dirPath = dir.path
            if jsonOut {
                let payload: [String: Any] = ["id": theme.id, "dir": dirPath,
                                              "rev": Materialise.revision(of: theme),
                                              "wallpaper": image.path,
                                              "source": theme.wallpaper.path ?? NSNull()]
                printJSON(payload)
            } else {
                print(dirPath)
            }
            exit(0)
        } catch { themeError(error) }

    case "wallpaper":
        do {
            let sourceFlag = takeBool("--source")
            guard let raw = args.first else {
                throw ThemeError(message: "theme wallpaper needs an id or a JSON file")
            }
            args.removeFirst()
            noExtraArguments()
            let theme = try loadThemeArgument(raw, library: library)
            if sourceFlag {
                guard let path = theme.wallpaper.path, !path.isEmpty else {
                    throw ThemeError(message: "theme \"\(theme.id)\" records no source path")
                }
                print(Wallpapers.resolved(path))
                exit(0)
            }
            let image = try Materialise.liveImage(of: theme, library: library)
            if jsonOut {
                let payload: [String: Any] = ["id": theme.id, "path": image.path,
                                              "source": theme.wallpaper.path ?? NSNull()]
                printJSON(payload)
            }
            print(image.path)
            exit(0)
        } catch { themeError(error) }

    case "save":
        do {
            let idFlag = takeFlag("--id")
            let nameFlag = takeFlag("--name")
            let replace = takeBool("--replace")
            let mediaFromFlag = takeFlag("--media-from")
            let editedFlag = takeBool("--edited")
            let input = args.first
            if input != nil { args.removeFirst() }
            noExtraArguments()

            let data: Data
            let label: String
            if let input, input != "-" {
                let path = Wallpapers.resolved(input)
                guard let contents = FileManager.default.contents(atPath: path) else {
                    throw ThemeError(message: "cannot read \(path)")
                }
                data = contents
                label = (path as NSString).lastPathComponent
            } else {
                data = FileHandle.standardInput.readDataToEndOfFile()
                label = "stdin"
            }
            var top = try themeTopLevel(data, label: label)
            let hadID = top["id"] != nil || idFlag != nil
            if let idFlag { top["id"] = idFlag }
            if let nameFlag { top["name"] = nameFlag }
            if top["id"] == nil {
                guard let name = JSONField.string(top["name"]), !name.isEmpty else {
                    throw ThemeError(message: "\(label): needs \"id\" or a \"name\" to derive one from")
                }
                top["id"] = slugify(name)
            }
            var theme = try Theme.parse(top, label: label)
            // An explicit --media-from captures a generated render (the picture
            // editor's output) as the edition's own image, content-addressed
            // like a first-save source capture. --edited records that the
            // media is an edit of the provenance source.
            if let mediaFromFlag {
                let resolved = Wallpapers.resolved(mediaFromFlag)
                guard FileManager.default.fileExists(atPath: resolved) else {
                    throw ThemeError(message: "cannot read \(resolved)")
                }
                theme.wallpaper.media = try library.captureMedia(from: resolved)
                theme.wallpaper.edited = editedFlag
            } else if theme.wallpaper.media == nil, let path = theme.wallpaper.path, !path.isEmpty {
                // First save captures the source into the edition's own image
                // store (content-addressed, shared between editions). A source
                // that no longer exists is left alone; an unreadable one fails.
                let resolved = Wallpapers.resolved(path)
                if FileManager.default.fileExists(atPath: resolved) {
                    theme.wallpaper.media = try library.captureMedia(from: resolved)
                }
            }
            let exists = library.exists(id: theme.id)
            if exists && !hadID && !replace {
                throw ThemeError(message: "theme \"\(theme.id)\" already exists — pass --replace to overwrite it, or --name to save under another name")
            }
            if library.nameExists(theme.name, excluding: theme.id) {
                throw ThemeError(message: "a theme named \"\(theme.name)\" already exists — choose another name")
            }
            let old = exists ? (try? library.load(id: theme.id)) : nil
            let previousPath = old?.wallpaper.path
            if let existing = old {
                theme.created = existing.created ?? theme.created
                // An unchanged record is not rewritten: Save twice is a
                // no-op, and show -> save round-trips byte for byte.
                if let stored = try? Data(contentsOf: library.fileURL(id: theme.id)),
                   let candidate = try? theme.canonicalData(),
                   stored == candidate {
                    if jsonOut {
                        let payload: [String: Any] = ["saved": true, "id": theme.id, "name": theme.name,
                                                      "primary": existing.primary,
                                                      "path": library.fileURL(id: theme.id).path,
                                                      "unchanged": true,
                                                      "record": existing.canonicalObject()]
                        printJSON(payload)
                    }
                    print("saved \(theme.id) (unchanged)")
                    exit(0)
                }
            } else if theme.created == nil {
                theme.created = isoNow()
            }
            theme.updated = isoNow()
            if theme.primary, let path = theme.wallpaper.path {
                var warnings: [String] = []
                for var other in library.loadAll(warnings: &warnings)
                where other.id != theme.id && other.wallpaper.path == path && other.primary {
                    other.primary = false
                    other.updated = isoNow()
                    try library.write(other)
                }
            }
            _ = try library.write(theme)
            if let path = theme.wallpaper.path { try library.normalizePrimary(forPath: path) }
            if let previousPath, previousPath != theme.wallpaper.path {
                // the record moved to another source: keep that source's primary correct too
                try library.normalizePrimary(forPath: previousPath)
            }
            let saved = (try? library.load(id: theme.id)) ?? theme
            if jsonOut {
                printJSON(["saved": true, "id": saved.id, "name": saved.name,
                           "primary": saved.primary, "path": library.fileURL(id: saved.id).path,
                           "record": saved.canonicalObject()])
            }
            print("saved \(saved.id) (\(library.fileURL(id: saved.id).path))")
            exit(0)
        } catch { themeError(error) }

    case "delete":
        do {
            guard let id = args.first else { throw ThemeError(message: "theme delete needs an id") }
            args.removeFirst()
            noExtraArguments()
            let theme = try library.load(id: id)
            try library.removeRecord(id: id)
            library.pruneUnreferencedMedia(theme.wallpaper.media)
            library.removeMaterialised(id: id)
            var promoted: String?
            if theme.primary, let path = theme.wallpaper.path {
                try library.normalizePrimary(forPath: path)
                var warnings: [String] = []
                promoted = library.loadAll(warnings: &warnings)
                    .first { $0.wallpaper.path == path && $0.primary }?.id
            }
            if jsonOut {
                let payload: [String: Any] = ["deleted": id,
                                              "promoted": promoted ?? NSNull(),
                                              "media": theme.wallpaper.media ?? NSNull()]
                printJSON(payload)
            }
            print("deleted \(id)")
            if let promoted { print("promoted \(promoted) as primary") }
            exit(0)
        } catch { themeError(error) }

    case "migrate":
        do {
            let dryRun = takeBool("--dry-run")
            noExtraArguments()
            var migrated: [String] = []
            var trashed: [String] = []
            var warnings: [String] = []
            // Every legacy record becomes its TOML self; the JSON original
            // goes to the Finder Trash once the new file is written.
            for url in library.recordFiles() where url.pathExtension.lowercased() == "json" {
                let id = url.deletingPathExtension().lastPathComponent
                do {
                    let theme = try library.load(url: url)
                    guard theme.id == id else {
                        warnings.append("\(url.lastPathComponent): holds id \"\(theme.id)\"; leaving it alone")
                        continue
                    }
                    if !dryRun {
                        // The TOML first, the Trash after: a failure at
                        // either step never loses the record.
                        try ThemeLibrary.writeAtomically(try theme.canonicalData(),
                                                        to: library.fileURL(id: id))
                        if let gone = library.removeLegacyRecord(id: id) {
                            trashed.append(gone.path)
                        }
                    }
                    migrated.append(id)
                } catch let e as ThemeError {
                    warnings.append(e.message)
                }
            }
            for warning in warnings { warn(warning) }
            if jsonOut { printJSON(["migrated": migrated, "trashed": trashed, "dryRun": dryRun]) }
            for id in migrated { print(dryRun ? "would migrate \(id)" : "migrated \(id)") }
            if migrated.isEmpty { print("nothing to migrate") }
            exit(0)
        } catch { themeError(error) }

    case "rename":
        do {
            guard args.count == 2 else {
                throw ThemeError(message: "theme rename needs <id> and a name")
            }
            let id = args[0], newName = args[1]
            var theme = try library.load(id: id)
            if library.nameExists(newName, excluding: id) {
                throw ThemeError(message: "a theme named \"\(newName)\" already exists — choose another name")
            }
            theme.name = newName
            theme.updated = isoNow()
            try library.write(theme)
            if jsonOut { printJSON(["id": id, "name": newName]) }
            print("renamed \(id) to \"\(newName)\"")
            exit(0)
        } catch { themeError(error) }

    case "favorite":
        do {
            guard let id = args.first else {
                throw ThemeError(message: "theme favorite needs an id")
            }
            args.removeFirst()
            let off = takeBool("--off")
            let onFlag = takeBool("--on")
            noExtraArguments()
            if off && onFlag {
                throw ThemeError(message: "--on and --off cannot be combined")
            }
            var theme = try library.load(id: id)
            let want = !off
            if theme.favorite != want {
                theme.favorite = want
                theme.updated = isoNow()
                try library.write(theme)
            }
            if jsonOut { printJSON(["id": id, "favorite": want]) }
            print("\(want ? "favorited" : "unfavorited") \(id)")
            exit(0)
        } catch { themeError(error) }

    case "duplicate":
        do {
            guard let id = args.first else { throw ThemeError(message: "theme duplicate needs an id") }
            args.removeFirst()
            let nameFlag = takeFlag("--name")
            let idFlag = takeFlag("--id")
            noExtraArguments()
            let original = try library.load(id: id)
            var copy = original
            if let nameFlag {
                copy.name = nameFlag
            } else {
                // "X Copy", then "X Copy 2", … so repeated duplicates stay
                // uniquely named (names are unique across the library)
                copy.name = "\(original.name) Copy"
                var n = 2
                while library.nameExists(copy.name, excluding: nil) {
                    copy.name = "\(original.name) Copy \(n)"
                    n += 1
                }
            }
            if library.nameExists(copy.name, excluding: nil) {
                throw ThemeError(message: "a theme named \"\(copy.name)\" already exists — choose another name")
            }
            let base = idFlag ?? slugify(copy.name)
            guard isThemeID(base) else {
                throw ThemeError(message: "--id must match [a-z0-9-]+")
            }
            copy.id = idFlag ?? library.nextFreeId(base)
            if library.exists(id: copy.id) {
                throw ThemeError(message: "theme \"\(copy.id)\" already exists")
            }
            copy.created = isoNow()
            copy.updated = copy.created
            copy.primary = false
            // The star is the user's mark on the original, not part of the
            // theme's look, so it does not come along with a copy.
            copy.favorite = false
            try library.write(copy)
            if let path = copy.wallpaper.path { try library.normalizePrimary(forPath: path) }
            if jsonOut { printJSON(["duplicated": id, "id": copy.id, "name": copy.name]) }
            print("duplicated \(id) as \(copy.id)")
            exit(0)
        } catch { themeError(error) }

    case "import":
        do {
            guard let file = args.first else { throw ThemeError(message: "theme import needs a file") }
            args.removeFirst()
            let idFlag = takeFlag("--id")
            let nameFlag = takeFlag("--name")
            let formatFlag = takeFlag("--format")
            let replace = takeBool("--replace")
            let renameInstead = takeBool("--rename")
            noExtraArguments()
            if replace && renameInstead {
                throw ThemeError(message: "--replace and --rename cannot be combined")
            }
            let path = file == "-" ? nil : Wallpapers.resolved(file)
            let data: Data
            if let path {
                guard let contents = FileManager.default.contents(atPath: path) else {
                    throw ThemeError(message: "cannot read \(path)")
                }
                data = contents
            } else {
                data = FileHandle.standardInput.readDataToEndOfFile()
            }
            let label = path.map { ($0 as NSString).lastPathComponent } ?? "stdin"
            let format = try importFormat(formatFlag, path: path, data: data)
            var theme: Theme
            if format == "json" || format == "toml" {
                var top = format == "toml"
                    ? try tomlTopLevel(data, label: label)
                    : try jsonTopLevel(data, label: label)
                if let idFlag { top["id"] = idFlag }
                if let nameFlag { top["name"] = nameFlag }
                if top["id"] == nil {
                    guard let name = JSONField.string(top["name"]), !name.isEmpty else {
                        throw ThemeError(message: "\(label): needs \"id\" or a \"name\" to derive one from")
                    }
                    top["id"] = slugify(name)
                }
                theme = try Theme.parse(top, label: label)
            } else {
                let palette = format == "base16"
                    ? try parseBase16(data, label: label)
                    : try parseColorsToml(data, label: label)
                let base = path.map { file -> String in
                    let stem = ((file as NSString).lastPathComponent as NSString).deletingPathExtension
                    // A theme dir's colors.toml names the theme by its folder.
                    if stem == "colors" {
                        let folder = ((file as NSString).deletingLastPathComponent as NSString).lastPathComponent
                        if !folder.isEmpty { return folder }
                    }
                    return stem
                } ?? "imported"
                let name = nameFlag ?? base
                let id = idFlag ?? slugify(name)
                guard isThemeID(id) else {
                    throw ThemeError(message: "the derived id \"\(id)\" is not valid; pass --id")
                }
                theme = themeFromPalette(palette, id: id, name: name)
            }
            var replaced: Theme?
            if library.exists(id: theme.id) {
                if replace {
                    replaced = try? library.load(id: theme.id)
                } else if renameInstead {
                    theme.id = library.nextFreeId(theme.id)
                } else {
                    throw ThemeError(message: "theme \"\(theme.id)\" already exists — pass --replace to overwrite it, or --rename to keep both")
                }
            }
            if library.nameExists(theme.name, excluding: theme.id) {
                throw ThemeError(message: "a theme named \"\(theme.name)\" already exists — choose another name")
            }
            if theme.created == nil { theme.created = isoNow() }
            theme.updated = isoNow()
            try library.write(theme)
            if let path = theme.wallpaper.path { try library.normalizePrimary(forPath: path) }
            if let old = replaced {
                if let oldPath = old.wallpaper.path, oldPath != theme.wallpaper.path {
                    try library.normalizePrimary(forPath: oldPath)
                }
                library.pruneUnreferencedMedia(old.wallpaper.media)
            }
            if jsonOut {
                let payload: [String: Any] = ["imported": true, "id": theme.id, "name": theme.name,
                                              "replaced": replaced?.id ?? NSNull()]
                printJSON(payload)
            }
            print("imported \(theme.id)")
            exit(0)
        } catch { themeError(error) }

    case "export":
        do {
            guard let id = args.first else { throw ThemeError(message: "theme export needs an id") }
            args.removeFirst()
            let out = takeFlag("--out")
            let bundle = takeFlag("--bundle")
            let templatesFlag = takeFlag("--templates")
            noExtraArguments()
            let theme = try library.load(id: id)
            if let bundle {
                let dir = try exportBundle(theme, to: bundle, templates: templatesFlag)
                if jsonOut { printJSON(["id": id, "bundle": dir]) }
                print(dir)
                exit(0)
            }
            let data = try theme.canonicalData()
            guard let out else {
                if jsonOut { printJSON(theme.canonicalObject()) }
                FileHandle.standardOutput.write(data)
                exit(0)
            }
            let target = Wallpapers.resolved(out)
            let parent = (target as NSString).deletingLastPathComponent
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: parent, isDirectory: &isDir), isDir.boolValue else {
                throw ThemeError(message: "no such directory: \(parent)")
            }
            try ThemeLibrary.writeAtomically(data, to: URL(fileURLWithPath: target))
            if jsonOut { printJSON(["id": id, "path": target, "bytes": data.count]) }
            print("exported \(id) to \(target)")
            exit(0)
        } catch { themeError(error) }

    default:
        usage()
    }

case "wallpaper":
    guard let sub = args.first else { usage() }
    args.removeFirst()

    switch sub {
    case "list":
        do {
            let dirFlag = takeFlag("--dir")
            noExtraArguments()
            let dir = dirFlag.map { Wallpapers.resolved($0) } ?? Wallpapers.resolved(Wallpapers.configuredDir())
            let entries = try Wallpapers.list(dir: dir)
            if jsonOut {
                let objects: [[String: Any]] = entries.enumerated().map { index, entry in
                    var obj: [String: Any] = [
                        "index": index + 1,
                        "name": entry.name,
                        "path": entry.path,
                        "key": Wallpapers.derivedKey(for: entry.path),
                    ]
                    if let size = fileSize(entry.path) { obj["bytes"] = size }
                    return obj
                }
                printJSON(objects)
            }
            for (index, entry) in entries.enumerated() {
                let size = fileSize(entry.path).map(humanSize) ?? "-"
                print("\(String(format: "%3d", index + 1))  \(entry.name)  \(size)")
            }
            exit(0)
        } catch { themeError(error) }

    case "scan":
        do {
            let dirFlag = takeFlag("--dir")
            noExtraArguments()
            let dir = dirFlag.map { Wallpapers.resolved($0) } ?? Wallpapers.resolved(Wallpapers.configuredDir())
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
                throw ThemeError(message: "wallpaper directory does not exist: \(dir)")
            }
            let entries = Wallpapers.scan(dir: dir)
            if jsonOut {
                printJSON(entries.map { entry in
                    ["name": entry.name, "path": entry.path, "bytes": entry.size,
                     "modTime": entry.modTime, "key": entry.key] as [String: Any]
                })
            }
            for entry in entries { print(entry.name) }
            exit(0)
        } catch { themeError(error) }

    case "info":
        do {
            guard let raw = args.first else { throw ThemeError(message: "wallpaper info needs a path") }
            args.removeFirst()
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such wallpaper: \(path)")
            }
            let size = fileSize(path)
            let pixels = Wallpapers.pixelSize(path)
            let key = Wallpapers.derivedKey(for: path)
            let derived = "\(Wallpapers.derivedDir)/\(key)"
            let derivedCached = FileManager.default.fileExists(atPath: derived)
            var warnings: [String] = []
            let referencing = ThemeLibrary().loadAll(warnings: &warnings).filter {
                ($0.wallpaper.path.map { Wallpapers.resolved($0) } ?? "") == path
            }.map { $0.id }
            for warning in warnings { warn(warning) }
            if jsonOut {
                var obj: [String: Any] = [
                    "path": path,
                    "name": (path as NSString).lastPathComponent,
                    "key": key,
                    "derived": derived,
                    "derivedCached": derivedCached,
                    "themes": referencing,
                ]
                if let size { obj["bytes"] = size }
                if let pixels { obj["width"] = pixels.width; obj["height"] = pixels.height }
                printJSON(obj)
            }
            print(path)
            if let size { print("  size       \(humanSize(size))") }
            if let pixels { print("  pixels     \(pixels.width)x\(pixels.height)") }
            print("  key        \(key)")
            print("  derived    \(derivedCached ? "cached" : "not built") (\(derived))")
            print("  themes     \(referencing.isEmpty ? "none" : referencing.joined(separator: ", "))")
            exit(0)
        } catch { themeError(error) }

    case "rename":
        do {
            guard args.count == 2 else {
                throw ThemeError(message: "wallpaper rename needs <old> and <new>")
            }
            let outcome = try Wallpapers.rename(old: args[0], new: args[1])
            if jsonOut {
                printJSON([
                    "old": outcome.oldPath,
                    "new": outcome.newPath,
                    "indexUpdated": outcome.indexUpdated,
                    "confUpdated": outcome.confUpdated,
                    "derivedMoved": outcome.derivedMoved,
                    "themes": outcome.themeIDs,
                ])
            }
            if outcome.oldPath == outcome.newPath {
                print("already named \((outcome.oldPath as NSString).lastPathComponent)")
                exit(0)
            }
            print("renamed \((outcome.oldPath as NSString).lastPathComponent) -> \((outcome.newPath as NSString).lastPathComponent)")
            if outcome.indexUpdated { print("updated custom-index") }
            if outcome.confUpdated { print("updated themes.conf (day/night)") }
            if outcome.derivedMoved { print("moved the derived theme cache") }
            for id in outcome.themeIDs { print("updated theme \(id)") }
            for warning in outcome.warnings { warn(warning) }
            exit(0)
        } catch { themeError(error) }

    case "trash":
        do {
            guard let raw = args.first else { throw ThemeError(message: "wallpaper trash needs a path") }
            args.removeFirst()
            noExtraArguments()
            let outcome = try Wallpapers.trash(raw)
            if jsonOut {
                printJSON(["path": outcome.path, "trashed": outcome.trashedTo,
                           "derivedRemoved": outcome.derivedRemoved,
                           "indexCleared": outcome.indexCleared])
            }
            print("moved to Trash: \((outcome.path as NSString).lastPathComponent) -> \(outcome.trashedTo)")
            if outcome.derivedRemoved { print("removed the derived theme cache") }
            if outcome.indexCleared { print("cleared custom-index") }
            exit(0)
        } catch { themeError(error) }

    default:
        usage()
    }

case "palette":
    guard let sub = args.first else { usage() }
    args.removeFirst()

    switch sub {
    case "extract":
        do {
            guard let raw = args.first else { throw ThemeError(message: "palette extract needs an image path") }
            args.removeFirst()
            let mode = takeFlag("--mode") ?? "normal"
            let light = takeBool("--light")
            let noCache = takeBool("--no-cache")
            let canonical = takeBool("--canonical")
            noExtraArguments()
            guard extractionModeExists(mode) else { fail("unknown extraction mode: \(mode)") }
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let palette = try extractColors(url: URL(fileURLWithPath: path), light: light,
                                            mode: mode, useCache: !noCache,
                                            canonicalOrder: canonical)
            if jsonOut {
                printJSON(["path": path, "mode": mode, "light": light, "colors": palette])
            }
            palette.forEach { print($0) }
            exit(0)
        } catch { themeError(error) }

    case "dominant":
        do {
            guard let raw = args.first else {
                throw ThemeError(message: "palette dominant needs an image path")
            }
            args.removeFirst()
            var count = 24
            if let rawCount = takeFlag("--count") {
                guard let n = Int(rawCount), n >= 1, n <= Extract.dominantColorsToExtract else {
                    fail("--count must be a whole number from 1 to \(Extract.dominantColorsToExtract)")
                }
                count = n
            }
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir),
                  !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let extracted = try extractDominantColors(
                url: URL(fileURLWithPath: path), count: Extract.dominantColorsToExtract)
            let total = Double(extracted.counts.reduce(0, +))
            let colors = Array(extracted.colors.prefix(count))
            let weights = extracted.counts.prefix(count).map {
                total > 0 ? Double($0) / total : 0
            }
            if jsonOut {
                printJSON(["path": path, "colors": colors, "weights": weights])
            }
            for (i, color) in colors.enumerated() {
                print("\(color) \(String(format: "%.4f", weights[i]))")
            }
            exit(0)
        } catch { themeError(error) }

    case "strips":
        do {
            guard let raw = args.first else { throw ThemeError(message: "palette strips needs an image path") }
            args.removeFirst()
            let light = takeBool("--light")
            let noCache = takeBool("--no-cache")
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let palettes = try extractModePalettes(url: URL(fileURLWithPath: path),
                                                   light: light, useCache: !noCache)
            var modes: [String: [String]] = [:]
            for (mode, colors) in palettes { modes[mode] = colors }
            if jsonOut {
                printJSON(["path": path, "light": light, "modes": modes])
            }
            for (mode, colors) in palettes {
                print("\(mode) \(colors.joined(separator: " "))")
            }
            exit(0)
        } catch { themeError(error) }

    case "magic":
        do {
            guard let raw = args.first else { throw ThemeError(message: "palette magic needs an image path") }
            args.removeFirst()
            let rolesOnly = takeBool("--roles")
            let noCache = takeBool("--no-cache")
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let url = URL(fileURLWithPath: path)
            if rolesOnly {
                let roles = try magicRoles(url: url, useCache: !noCache)
                // The editor needs the 16-colour seed as well as the roles.
                // Returning both here saves a second six-pass extraction: the
                // palette hangs off the roles we just read/computed.
                let colors = noCache
                    ? TermFormula.themePalette(accent: roles.accent.hex,
                                               surface: roles.surface.hex,
                                               label: roles.label.hex)
                    : try magicPalette(url: url, useCache: true)
                let low = roles.isLowChroma ? "+lowchroma" : ""
                if jsonOut {
                    printJSON([
                        "bar": roles.bar.hex, "pill": roles.pill.hex, "muted": roles.muted.hex,
                        "label": roles.label.hex, "accent": roles.accent.hex, "ring": roles.ring.hex,
                        "surface": roles.surface.hex, "ladder": roles.ladder,
                        "lowChroma": roles.isLowChroma, "colors": colors,
                    ])
                }
                print("\(roles.bar.hex) \(roles.pill.hex) \(roles.muted.hex) \(roles.label.hex) "
                    + "\(roles.accent.hex) \(roles.ring.hex) \(roles.surface.hex) \(roles.ladder)\(low) "
                    + (path as NSString).lastPathComponent)
                exit(0)
            }
            let palette = try magicPalette(url: url, useCache: !noCache)
            if jsonOut {
                printJSON(["path": path, "mode": "magic", "colors": palette])
            }
            palette.forEach { print($0) }
            exit(0)
        } catch { themeError(error) }

    case "roles":
        do {
            let colorsRaw = takeFlag("--colors")
            let imageRaw = takeFlag("--image")
            let mode = takeFlag("--mode") ?? "normal"
            let light = takeBool("--light")
            let accentRaw = takeFlag("--accent")
            let backgroundRaw = takeFlag("--background")
            let uiRaw = takeFlag("--ui-json")
            noExtraArguments()
            if colorsRaw != nil && imageRaw != nil {
                fail("use either --colors or --image, not both")
            }
            guard extractionModeExists(mode) else { fail("unknown extraction mode: \(mode)") }
            let colors: [String]
            if let imageRaw {
                let path = Wallpapers.resolved(imageRaw)
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                    throw ThemeError(message: "no such image: \(path)")
                }
                colors = try extractColors(url: URL(fileURLWithPath: path), light: light, mode: mode)
            } else if let colorsRaw {
                colors = hexListArgument(colorsRaw)
                guard colors.count == 16 else { fail("bar roles need exactly 16 colours") }
            } else {
                fail("palette roles needs --colors CSV or --image PATH")
            }
            let accent = normalizedHex(accentRaw ?? colors[4])
            var ui: [String: String] = [:]
            if let backgroundRaw { ui["background"] = backgroundRaw }
            if let uiRaw, let d = uiRaw.data(using: .utf8),
               let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: String] {
                for (k, v) in obj { ui[k] = v }
            }
            let roles = barRoles(colors, accent: accent, ui: ui)
            if jsonOut {
                printJSON(["bar": roles.bar, "pill": roles.pill, "muted": roles.muted,
                           "label": roles.label, "accent": roles.accent, "ring": roles.ring])
            }
            print("bar    \(roles.bar)")
            print("pill   \(roles.pill)")
            print("muted  \(roles.muted)")
            print("label  \(roles.label)")
            print("accent \(roles.accent)")
            print("ring   \(roles.ring)")
            exit(0)
        } catch { themeError(error) }

    case "suggest-mode":
        do {
            guard let raw = args.first else { throw ThemeError(message: "palette suggest-mode needs an image path") }
            args.removeFirst()
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let mode = try suggestMode(url: URL(fileURLWithPath: path))
            if jsonOut { printJSON(["path": path, "suggested": mode]) }
            print(mode)
            exit(0)
        } catch { themeError(error) }

    // Aether's derived shade variables (template.BuildVariables): the ramps
    // behind the semantic colour groups. Pure composition of the already
    // fixture-pinned darken/lighten maths.
    case "shades":
        guard let colorsRaw = takeFlag("--colors") else {
            fail("palette shades needs --colors (#rrggbb,#rrggbb,...)")
        }
        let colors = hexListArgument(colorsRaw)
        guard colors.count == 16 else { fail("palette shades needs exactly 16 colours") }
        noExtraArguments()
        let orange = ColorMath.lightened(colors[1], 15)
        let shades: [(String, String)] = [
            ("darker_bg", ColorMath.darkened(colors[0], 50)),
            ("dark_bg", ColorMath.darkened(colors[0], 75)),
            ("lighter_bg", ColorMath.lightened(colors[0], 10)),
            ("dark_fg", ColorMath.darkened(colors[7], 75)),
            ("light_fg", ColorMath.lightened(colors[7], 15)),
            ("bright_fg", ColorMath.lightened(colors[7], 25)),
            ("orange", orange),
            ("brown", ColorMath.darkened(orange, 60)),
        ]
        if jsonOut { printJSON(Dictionary(uniqueKeysWithValues: shades)) }
        for (key, hex) in shades { print("\(key) \(hex)") }
        exit(0)

    // Omacosy's syntax operator role: derived from the palette, kept clear of
    // the variable foreground and the number colour, legible on the
    // background. The Theme Studio reads it for its Operator swatch.
    case "operator":
        guard let colorsRaw = takeFlag("--colors") else {
            fail("palette operator needs --colors (#rrggbb,#rrggbb,...)")
        }
        let colors = hexListArgument(colorsRaw)
        guard colors.count == 16 else { fail("palette operator needs exactly 16 colours") }
        noExtraArguments()
        let hex = ColorMath.syntaxOperator(colors: colors)
        if jsonOut { printJSON(["operator": hex]) }
        print(hex)
        exit(0)

    // The whole syntax token map for a variety: base roles, collapsed variants
    // (grouped), or bounded neighbouring shades. `classic` is the shipped
    // bindings, byte for byte.
    case "syntax":
        guard let colorsRaw = takeFlag("--colors") else {
            fail("palette syntax needs --colors (#rrggbb,#rrggbb,...)")
        }
        let colors = hexListArgument(colorsRaw)
        guard colors.count == 16 else { fail("palette syntax needs exactly 16 colours") }
        let variety = takeFlag("--variety") ?? "classic"
        guard ["classic", "grouped", "neighboring", "expressive"].contains(variety) else {
            fail("--variety must be classic, grouped, neighboring or expressive")
        }
        let operatorPin = takeFlag("--operator").map { normalizedHex($0) }
        let pins = takeFlag("--syntax-json").map {
            jsonStringMap($0, label: "--syntax-json")
        } ?? [:]
        noExtraArguments()
        let map = ThemeVariables.syntaxColors(colors: colors, variety: variety,
                                              operatorPin: operatorPin, pins: pins)
        if jsonOut { printJSON(map) }
        for key in map.keys.sorted() { print("\(key) \(map[key]!)") }
        exit(0)

    case "render":
        guard let colorsRaw = takeFlag("--colors") else {
            fail("palette render needs --colors (#rrggbb,#rrggbb,...)")
        }
        let colors = hexListArgument(colorsRaw)
        guard colors.count == 16 else { fail("palette render needs exactly 16 colours") }
        var extended = Extended.defaults(for: colors)
        if let v = takeFlag("--accent") { extended.accent = normalizedHex(v) }
        if let v = takeFlag("--cursor") { extended.cursor = normalizedHex(v) }
        if let v = takeFlag("--selection-foreground") {
            extended.selectionForeground = normalizedHex(v)
        }
        if let v = takeFlag("--selection-background") {
            extended.selectionBackground = normalizedHex(v)
        }
        let adjustments = takeAdjustments()
        let curve = curvePointsArgument(takeFlag("--curve") ?? "")
        noExtraArguments()
        let palette = Palette16(method: "render", colors: colors, extended: extended,
                                adjustments: adjustments, curve: curve)
        let out = palette.rendered()
        if jsonOut {
            printJSON([
                "colors": out.colors,
                "extended": ["accent": out.extended.accent,
                             "cursor": out.extended.cursor,
                             "selection_foreground": out.extended.selectionForeground,
                             "selection_background": out.extended.selectionBackground],
            ])
        }
        out.colors.forEach { print($0) }
        print(out.extended.accent)
        print(out.extended.cursor)
        print(out.extended.selectionForeground)
        print(out.extended.selectionBackground)
        exit(0)

    case "generate":
        guard let colorsRaw = takeFlag("--colors") else {
            fail("palette generate needs --colors (#rrggbb,#rrggbb,...)")
        }
        let colors = hexListArgument(colorsRaw)
        let mode = takeFlag("--mode") ?? "normal"
        let light = takeBool("--light")
        let normalize = takeBool("--normalize")
        let countsRaw = takeFlag("--counts")
        let weightsRaw = takeFlag("--weights")
        noExtraArguments()
        guard extractionModeExists(mode) else { fail("unknown extraction mode: \(mode)") }
        if countsRaw != nil && weightsRaw != nil {
            fail("--counts and --weights cannot be combined")
        }
        var weights: [Double]? = nil
        if let countsRaw {
            let counts = intListArgument(countsRaw)
            guard counts.count == colors.count else { fail("--counts must have one value per colour") }
            weights = normalizeCounts(counts)
        } else if let weightsRaw {
            let values = doubleListArgument(weightsRaw)
            guard values.count == colors.count else { fail("--weights must have one value per colour") }
            weights = values
        }
        if mode == "chromatic" && colors.count < 8 {
            fail("chromatic needs at least 8 dominant colours")
        }
        var palette = generatePaletteByMode(colors, weights, light, mode)
        if normalize { palette = normalizeBrightness(palette) }
        if jsonOut {
            printJSON(["mode": mode, "light": light, "colors": palette])
        }
        palette.forEach { print($0) }
        exit(0)

    case "quantize":
        var count = Extract.dominantColorsToExtract
        if let raw = takeFlag("--count") {
            guard let n = Int(raw), n >= 1, n <= 256 else {
                fail("--count must be a whole number between 1 and 256")
            }
            count = n
        }
        let fileRaw = takeFlag("--pixels-file")
        let inlineRaw = takeFlag("--pixels")
        noExtraArguments()
        let hexes: [String]
        if let fileRaw {
            if fileRaw == "-" {
                let data = FileHandle.standardInput.readDataToEndOfFile()
                hexes = String(data: data, encoding: .utf8)?
                    .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " || $0 == "\t" })
                    .map(String.init) ?? []
            } else {
                let path = Wallpapers.resolved(fileRaw)
                guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                    fail("cannot read \(path)")
                }
                hexes = text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " || $0 == "\t" })
                    .map(String.init)
            }
        } else if let inlineRaw {
            hexes = inlineRaw.split(separator: ",").map(String.init)
        } else {
            fail("palette quantize needs --pixels-file or --pixels")
        }
        let pixels = hexes.map { raw -> RGB in
            guard let v = ColorMath.hexUInt32(raw) else { fail("invalid pixel colour \"\(raw)\"") }
            return RGB(r: Double((v >> 16) & 0xff), g: Double((v >> 8) & 0xff), b: Double(v & 0xff))
        }
        do {
            let (colors, counts) = try extractDominantColorsFromPixels(pixels, count: count)
            if jsonOut {
                printJSON(zip(colors, counts).map { ["hex": $0.0, "count": $0.1] })
            }
            for (hex, n) in zip(colors, counts) { print("\(hex) \(n)") }
            exit(0)
        } catch { themeError(error) }

    case "analyze":
        guard let op = args.first else { fail("palette analyze needs an operation") }
        args.removeFirst()
        switch op {
        case "dark":
            let hex = hexArgument("hex")
            noExtraArguments()
            print(isDarkColor(hex) ? "true" : "false")

        case "hue-distance":
            guard args.count >= 2, let a = Double(args[0]), let b = Double(args[1]) else {
                fail("hue-distance needs two numbers")
            }
            args.removeFirst(2)
            noExtraArguments()
            print(String(format: "%.9f", hueDistance(a, b)))

        case "is-monochrome":
            guard let raw = args.first else { fail("is-monochrome needs a colour list") }
            args.removeFirst()
            noExtraArguments()
            print(isMonochromeImage(hexListArgument(raw)) ? "true" : "false")

        case "weighted":
            guard args.count >= 2 else { fail("weighted needs colours and counts") }
            let colors = hexListArgument(args[0])
            let counts = args[1] == "-" ? nil : intListArgument(args[1])
            args.removeFirst(2)
            noExtraArguments()
            print(isMonochromeWeighted(colors, counts.flatMap(normalizeCounts)) ? "true" : "false")

        case "tint":
            guard let raw = args.first else { fail("tint needs a colour list") }
            args.removeFirst()
            noExtraArguments()
            let (hue, hasTint, strength) = detectMonochromeTint(hexListArgument(raw))
            print(String(format: "%@ %.9f %.9f", hasTint ? "true" : "false", hue, strength))

        case "salient":
            guard let raw = args.first else { fail("salient needs a colour list") }
            args.removeFirst()
            noExtraArguments()
            print(String(format: "%.9f", salientChroma(hexListArgument(raw))))

        case "bright":
            let hex = hexArgument("hex")
            noExtraArguments()
            print(generateBrightVersion(hex))

        case "sort":
            guard let raw = args.first else { fail("sort needs a colour list") }
            args.removeFirst()
            noExtraArguments()
            print(sortColorsByLightness(hexListArgument(raw)).map { $0.color }.joined(separator: ","))

        case "bg":
            guard args.count >= 3 else { fail("bg needs colours, counts and dark|light") }
            let colors = hexListArgument(args[0])
            let weights = args[1] == "-" ? nil : normalizeCounts(intListArgument(args[1]))
            guard args[2] == "dark" || args[2] == "light" else { fail("bg needs dark|light") }
            let light = args[2] == "light"
            args.removeFirst(3)
            noExtraArguments()
            let (hex, index) = findBackgroundColor(colors, weights, light)
            print("\(hex) \(index)")

        case "fg":
            guard args.count >= 4 else { fail("fg needs colours, counts, dark|light and a background hex") }
            let colors = hexListArgument(args[0])
            let weights = args[1] == "-" ? nil : normalizeCounts(intListArgument(args[1]))
            guard args[2] == "dark" || args[2] == "light" else { fail("fg needs dark|light") }
            let light = args[2] == "light"
            let bg = normalizedHex(args[3])
            args.removeFirst(4)
            noExtraArguments()
            let (hex, index) = findForegroundColor(colors, weights, light, bg, [])
            print("\(hex) \(index)")

        case "assign":
            guard args.count >= 3 else { fail("assign needs colours, counts and dark|light") }
            let colors = hexListArgument(args[0])
            guard args[2] == "dark" || args[2] == "light" else { fail("assign needs dark|light") }
            let light = args[2] == "light"
            args.removeFirst(3)
            noExtraArguments()
            let assignments = findOptimalAnsiAssignment(colors, [], light)
            print(assignments.map { $0.map { String($0.poolIndex) } ?? "-1" }.joined(separator: ","))

        default:
            usage()
        }
        exit(0)

    default:
        usage()
    }

case "image":
    guard let sub = args.first else { usage() }
    args.removeFirst()

    switch sub {
    case "info":
        do {
            guard let raw = args.first else { throw ThemeError(message: "image info needs a path") }
            args.removeFirst()
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let sample = try sampleImage(url: URL(fileURLWithPath: path))
            let meanR = (sample.mean.r * 100).rounded() / 100
            let meanG = (sample.mean.g * 100).rounded() / 100
            let meanB = (sample.mean.b * 100).rounded() / 100
            if jsonOut {
                printJSON([
                    "path": path,
                    "name": (path as NSString).lastPathComponent,
                    "format": sample.format,
                    "width": sample.width,
                    "height": sample.height,
                    "hasAlpha": sample.hasAlpha,
                    "sampledPixels": sample.pixels.count,
                    "sampleMean": [sample.mean.r, sample.mean.g, sample.mean.b],
                    "sampleDigest": sample.digest,
                ])
            }
            print(path)
            print("  format      \(sample.format)")
            print("  pixels      \(sample.width)x\(sample.height)")
            print("  alpha       \(sample.hasAlpha ? "yes" : "no")")
            print("  samples     \(sample.pixels.count)")
            print("  sample mean \(meanR), \(meanG), \(meanB)")
            exit(0)
        } catch { themeError(error) }

    case "histogram":
        do {
            guard let raw = args.first else { throw ThemeError(message: "image histogram needs a path") }
            args.removeFirst()
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let bins = try imageHistogram(url: URL(fileURLWithPath: path))
            if jsonOut { printJSON(["path": path, "bins": bins]) }
            bins.forEach { print($0) }
            exit(0)
        } catch { themeError(error) }

    // The export verb: one full-resolution render through the engine, the
    // single implementation of record. --max caps the long side (the
    // dashboard's 960 px preview door); --out is required so nothing is ever
    // written beside the source by accident.
    case "render":
        do {
            guard let raw = args.first else { throw ThemeError(message: "image render needs a path") }
            args.removeFirst()
            let presetName = takeFlag("--preset")
            let filtersRaw = takeFlag("--filters")
            let maxRaw = takeFlag("--max")
            let outRaw = takeFlag("--out")
            let quality = takeNumber("--quality") ?? 0.92
            var filters = ImageFilters()
            if let presetName {
                guard let preset = ImagePresets.named(presetName) else {
                    throw ThemeError(message: "unknown preset: \(presetName)")
                }
                filters = ImageFilters(json: preset.values)
            }
            if let filtersRaw {
                filters = ImageFilters(json: imageFiltersJSON(filtersRaw))
            }
            takeImageFilterFlags(&filters)
            noExtraArguments()
            guard let outRaw else { throw ThemeError(message: "image render needs --out FILE") }
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let maxSize = maxRaw.flatMap { Int($0) } ?? 0
            let image = try ImagePipeline.render(url: URL(fileURLWithPath: path), filters: filters, maxSize: maxSize)
            let out = Wallpapers.resolved(outRaw)
            try ImagePipeline.encode(image, to: URL(fileURLWithPath: out), jpegQuality: quality)
            if jsonOut {
                printJSON(["source": path, "out": out, "width": image.width, "height": image.height,
                           "bytes": (try? FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0])
            }
            print(out)
            exit(0)
        } catch { themeError(error) }

    // Write a downscaled copy of an image. The source is never modified;
    // --out is required, as with `render`.
    case "downscale":
        do {
            guard let raw = args.first else { throw ThemeError(message: "image downscale needs a path") }
            args.removeFirst()
            let outRaw = takeFlag("--out")
            let maxRaw = takeFlag("--max")
            let quality = takeNumber("--quality") ?? 0.92
            noExtraArguments()
            guard let outRaw else { throw ThemeError(message: "image downscale needs --out FILE") }
            let maxPixel = maxRaw.flatMap { Int($0) } ?? 3840
            guard maxPixel > 0 else { fail("--max must be greater than zero") }
            guard quality > 0, quality <= 1 else { fail("--quality must be between 0 and 1") }
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let out = Wallpapers.resolved(outRaw)
            let size = try ImagePipeline.downscale(url: URL(fileURLWithPath: path),
                                                   to: URL(fileURLWithPath: out),
                                                   maxPixel: maxPixel,
                                                   jpegQuality: quality)
            if jsonOut {
                printJSON(["source": path, "out": out, "width": size.width, "height": size.height,
                           "bytes": (try? FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0])
            }
            print(out)
            exit(0)
        } catch { themeError(error) }

    // The histogram's three one-click corrections, as filter fragments.
    case "auto":
        do {
            guard let op = args.first else { throw ThemeError(message: "image auto needs levels|contrast|white-balance") }
            args.removeFirst()
            guard let raw = args.first else { throw ThemeError(message: "image auto \(op) needs a path") }
            args.removeFirst()
            noExtraArguments()
            let path = Wallpapers.resolved(raw)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                throw ThemeError(message: "no such image: \(path)")
            }
            let url = URL(fileURLWithPath: path)
            switch op {
            case "levels":
                let points = autoLevelsCurve(try imageHistogram(url: url))
                if jsonOut { printJSON(["path": path, "curvePoints": points]) }
                for p in points { print("\(p[0]),\(p[1])") }
                exit(0)
            case "contrast":
                let points = autoContrastCurve()
                if jsonOut { printJSON(["path": path, "curvePoints": points]) }
                for p in points { print("\(p[0]),\(p[1])") }
                exit(0)
            case "white-balance":
                let h = try channelHistograms(url: url)
                let wb = autoWhiteBalance(r: h.r, g: h.g, b: h.b)
                if jsonOut { printJSON(["path": path, "temperature": wb.temperature, "tint": wb.tint]) }
                print("temperature \(Int(wb.temperature))")
                print("tint \(Int(wb.tint))")
                exit(0)
            default:
                throw ThemeError(message: "image auto op must be levels|contrast|white-balance, not \(op)")
            }
        } catch { themeError(error) }

    case "presets":
        // `image presets custom …` manages the user's own presets; plain
        // `image presets` still lists the eighteen built-ins.
        if args.first == "custom" {
            args.removeFirst()
            guard let action = args.first else {
                fail("image presets custom needs list|save|delete|import|export")
            }
            args.removeFirst()
            do {
                switch action {
                case "list":
                    noExtraArguments()
                    let list = try CustomPresets.load()
                    if jsonOut { printJSON(list) }
                    for entry in list { print(entry["name"] as? String ?? "?") }
                    exit(0)

                case "save":
                    guard let rawName = takeFlag("--name") else {
                        throw ThemeError(message: "image presets custom save needs --name NAME")
                    }
                    let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else {
                        throw ThemeError(message: "image presets custom save needs a name")
                    }
                    var filters = ImageFilters()
                    if let raw = takeFlag("--filters") { filters = ImageFilters(json: imageFiltersJSON(raw)) }
                    takeImageFilterFlags(&filters)
                    noExtraArguments()
                    let values = filters.diffFromDefaults()
                    guard !values.isEmpty else {
                        throw ThemeError(message: "No adjustments to save.")
                    }
                    let entry: [String: Any] = ["name": name, "values": values]
                    var list = try CustomPresets.load().filter { ($0["name"] as? String) != name }
                    list.append(entry)
                    try CustomPresets.write(list)
                    if jsonOut { printJSON(entry) }
                    print(name)
                    exit(0)

                case "delete":
                    guard let name = takeFlag("--name") else {
                        throw ThemeError(message: "image presets custom delete needs --name NAME")
                    }
                    noExtraArguments()
                    var list = try CustomPresets.load()
                    let before = list.count
                    list.removeAll { ($0["name"] as? String) == name }
                    guard list.count != before else {
                        throw ThemeError(message: "No custom preset named \"\(name)\".")
                    }
                    try CustomPresets.write(list)
                    if jsonOut { printJSON(["deleted": name, "count": list.count]) }
                    print("deleted \(name)")
                    exit(0)

                case "import":
                    guard let raw = args.first else {
                        throw ThemeError(message: "image presets custom import needs a file")
                    }
                    args.removeFirst()
                    noExtraArguments()
                    let path = Wallpapers.resolved(raw)
                    let data: Data
                    do { data = try Data(contentsOf: URL(fileURLWithPath: path)) }
                    catch { throw ThemeError(message: "\(path): cannot read (\(error.localizedDescription))") }
                    guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
                        throw ThemeError(message: "\(path): expected a JSON array of {name, values}")
                    }
                    let incoming = parsed.compactMap(CustomPresets.validEntry)
                    guard !incoming.isEmpty else {
                        throw ThemeError(message: "\(path): no presets found")
                    }
                    var list = try CustomPresets.load()
                    var index: [String: Int] = [:]
                    for (i, entry) in list.enumerated() {
                        if let n = entry["name"] as? String { index[n] = i }
                    }
                    for entry in incoming {
                        let n = entry["name"] as! String
                        if let i = index[n] { list[i] = entry } else { index[n] = list.count; list.append(entry) }
                    }
                    try CustomPresets.write(list)
                    if jsonOut { printJSON(["imported": incoming.count, "count": list.count]) }
                    print("imported \(incoming.count) preset(s)")
                    exit(0)

                case "export":
                    guard let raw = args.first else {
                        throw ThemeError(message: "image presets custom export needs a file")
                    }
                    args.removeFirst()
                    noExtraArguments()
                    let out = Wallpapers.resolved(raw)
                    let list = try CustomPresets.load()
                    let data = try JSONSerialization.data(withJSONObject: list,
                                                          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                    try ThemeLibrary.writeAtomically(data, to: URL(fileURLWithPath: out))
                    if jsonOut { printJSON(["exported": list.count, "path": out]) }
                    print(out)
                    exit(0)

                default:
                    fail("image presets custom needs list|save|delete|import|export")
                }
            } catch { themeError(error) }
        }
        noExtraArguments()
        if jsonOut {
            printJSON(ImagePresets.all.map { ["name": $0.name, "values": $0.values] })
        }
        for preset in ImagePresets.all {
            print(preset.name)
            for key in preset.values.keys.sorted() {
                print("  \(key) \(preset.values[key]!)")
            }
        }
        exit(0)

    default:
        usage()
    }

default:
    usage()
}
