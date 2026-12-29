import SwiftUI
import CoreText
import QistasCore

/// The look of the app: calm water. Every color has a light and a dark version, picked so
/// text on it stays easy to read.
enum Water {
    static let sky = Color(light: 0xE9F2F0, dark: 0x0D2024)
    static let skyLow = Color(light: 0xDCEBE9, dark: 0x10282D)
    static let ink = Color(light: 0x12343A, dark: 0xE6F2F1)
    static let soft = Color(light: 0x4A6A6E, dark: 0x9DB9BA)
    static let card = Color(light: 0xFFFFFF, dark: 0x16323A)
    static let line = Color(light: 0xC4D8D6, dark: 0x2A4A50)
    /// Words and icons that can be tapped.
    static let accent = Color(light: 0x1B6B73, dark: 0xA7DAD6)

    static let top = Color(light: 0x1D777D, dark: 0x1C6F76)
    static let deep = Color(light: 0x0F545F, dark: 0x0C3F49)
    static let crest = Color(light: 0x5DB3B1, dark: 0x2F8E92)
    static let foam = Color(light: 0xA5D5D0, dark: 0x1E5A60)
    static let drop = Color(light: 0xFFFFFF, dark: 0x1B3A40)

    /// The one main button of a screen.
    static let button = Color(light: 0x115A66, dark: 0xD9F1EE)
    static let onButton = Color(light: 0xFFFFFF, dark: 0x0C3F49)

    static let obligation = Color(light: 0xA85C74, dark: 0xB56B83)
    static let obligationDeep = Color(light: 0x8F465D, dark: 0x8F465D)
    static let obligationSoft = Color(light: 0xF1DDE3, dark: 0x40303A)
    static let savings = Color(light: 0x94680F, dark: 0xD9A94A)
    static let before = Color(light: 0x5C7376, dark: 0x8BA3A6)
    static let later = Color(light: 0x2F8A86, dark: 0x6DB5B1)
    /// A payment nobody planned, and what it took.
    static let surprise = Color(light: 0xA8431F, dark: 0xF0A183)
    static let surpriseFill = Color(light: 0xC9572F, dark: 0xB5502C)
    static let surpriseSoft = Color(light: 0xF6DED3, dark: 0x4A2E25)
    /// Money set aside for the next one.
    static let fund = Color(light: 0x5F56A0, dark: 0xB9B2EE)
    static let fundTop = Color(light: 0x7F76BF, dark: 0x6F66B0)
    static let fundDeep = Color(light: 0x554C94, dark: 0x4A4285)
    static let fundSoft = Color(light: 0xE4E1F3, dark: 0x2C2A45)
    static let good = Color(light: 0x2E7D5B, dark: 0x7FD3A6)
    static let warn = Color(light: 0xA85B00, dark: 0xF2B25C)

    static var body: LinearGradient { LinearGradient(colors: [top, deep], startPoint: .top, endPoint: .bottom) }
    /// Where the water was, once all of it is spent.
    static var dry: LinearGradient {
        LinearGradient(colors: [Color(light: 0x84663D, dark: 0x6B5331), Color(light: 0x67502F, dark: 0x453620)], startPoint: .top, endPoint: .bottom)
    }
    static var air: LinearGradient { LinearGradient(colors: [sky, skyLow], startPoint: .top, endPoint: .bottom) }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Type

enum AppFont {
    /// Makes the bundled fonts usable, and gives them to the parts of the system that only
    /// take a font this way.
    static func register() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for url in urls { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        let bar = UINavigationBar.appearance()
        let ink = UIColor(Water.ink)
        if let title = UIFont(name: name(.semibold), size: 18) { bar.titleTextAttributes = [.font: title, .foregroundColor: ink] }
        if let large = UIFont(name: name(.semibold), size: 29) { bar.largeTitleTextAttributes = [.font: large, .foregroundColor: ink] }
    }

    static func name(_ weight: Font.Weight) -> String {
        switch weight {
        case .bold: return "ReadexPro-Bold"
        case .semibold: return "ReadexPro-SemiBold"
        case .medium: return "ReadexPro-Medium"
        default: return "ReadexPro-Regular"
        }
    }

    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 29
        case .title: return 26
        case .title2: return 21
        case .title3: return 19
        case .headline, .body: return 16
        case .callout: return 15.5
        case .subheadline: return 14.5
        case .footnote: return 13.5
        case .caption: return 12.5
        default: return 12
        }
    }
}

extension Font {
    /// The app's font at a system style's size. It grows with the person's text size.
    static func app(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .custom(AppFont.name(weight), size: AppFont.size(style), relativeTo: style)
    }

    static func app(size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(AppFont.name(weight), size: size, relativeTo: style)
    }
}

// MARK: - Money

/// The Saudi riyal sign.
struct RiyalSign: Shape {
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        // Drawn on a box 15 wide and 17 high.
        let scale = min(rect.width / 15, rect.height / 17)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + (x - 4) * scale, y: rect.minY + (y - 2.98) * scale) }
        var path = Path()
        path.move(to: point(10, 2.98))
        path.addLine(to: point(10, 16.17))
        path.addQuadCurve(to: point(8.77, 18.01), control: point(10, 17.5))
        path.addLine(to: point(4, 20))
        path.move(to: point(14, 4))
        path.addLine(to: point(14, 13.52))
        path.addQuadCurve(to: point(15.37, 14.45), control: point(14, 15))
        path.addLine(to: point(19, 13))
        path.move(to: point(19, 18))
        path.addLine(to: point(14, 20))
        path.move(to: point(19, 8))
        path.addLine(to: point(4, 14))
        return path.strokedPath(StrokeStyle(lineWidth: 2.1 * scale, lineJoin: .round))
    }
}

/// An amount with the riyal sign on its left, the way it is written officially.
struct MoneyText: View {
    let amount: Money
    var size: CGFloat = 16
    var weight: Font.Weight = .semibold
    var sign = true
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ amount: Money, size: CGFloat = 16, weight: Font.Weight = .semibold, sign: Bool = true) {
        self.amount = amount
        self.size = size
        self.weight = weight
        self.sign = sign
    }

    var body: some View {
        // The big ones are big enough already.
        let size = size * min(scale, size > 30 ? 1.1 : 1.5)
        HStack(spacing: size * 0.13) {
            if sign {
                RiyalSign().frame(width: size * 0.67, height: size * 0.76)
            }
            Text(amount.formatted)
                .font(.custom(AppFont.name(weight), fixedSize: size))
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(amount.formatted + " ر.س")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Shapes

/// Water filled up to the top of its frame, with a moving edge.
struct Wave: Shape {
    var phase: Double
    var height: CGFloat = 5
    var count: Double = 1.4
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        while x < rect.maxX {
            path.addLine(to: CGPoint(x: x, y: edge(x, in: rect)))
            x += 3
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: edge(rect.maxX, in: rect)))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }

    private func edge(_ x: CGFloat, in rect: CGRect) -> CGFloat {
        guard rect.width > 0 else { return rect.minY }
        return rect.minY + height + sin(Double((x - rect.minX) / rect.width) * .pi * 2 * count + phase) * height
    }
}

/// Water that fills a part of its frame. Used to color it, and to show in white the words
/// it covers.
struct Level: Shape {
    /// From 0 (empty) to 1 (full).
    var part: Double
    var wave: CGFloat = 5
    var animatableData: Double {
        get { part }
        set { part = newValue }
    }
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        guard part > 0 else { return Path() }
        guard part < 1 else { return Path(rect) }
        let height = max(rect.height * part, wave * 2)
        return Wave(phase: 1.2, height: wave).path(in: CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height))
    }
}

/// A small glass with water in it, and a dotted line where the water stood before.
struct Glass: View {
    /// From 0 to 1.
    var part: Double
    var before: Double?
    var colors: [Color] = [Water.top, Water.deep]
    var symbol: String
    var radius: CGFloat = 16

    var body: some View {
        GeometryReader { space in
            let height = space.size.height
            ZStack(alignment: .bottom) {
                Water.sky
                if let before, before > part {
                    Water.surpriseSoft.frame(height: height * before)
                }
                Level(part: part, wave: 2.5).fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                if let before, abs(before - part) > 0.004 {
                    Line()
                        .stroke(before > part ? Water.surprise : .white, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 5]))
                        .frame(height: 2)
                        .padding(.horizontal, 6)
                        .offset(y: -height * before + 1)
                }
                Image(systemName: symbol)
                    .font(.system(size: min(space.size.width * 0.42, 26), weight: .semibold))
                    .foregroundStyle(part > 0.25 ? .white : colors[0])
                    .padding(.bottom, 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .animation(.easeOut(duration: 0.35), value: part)
        .accessibilityHidden(true)
    }
}

struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// Three layers of water. It settles once when it appears, then rests.
struct WaterFill: View {
    var isDry = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        let shift = settled || reduceMotion ? 0 : -2.4
        ZStack {
            if !isDry {
                Wave(phase: 2.2 + shift, height: 7).fill(Water.foam)
                Wave(phase: 0.4 - shift, height: 6).fill(Water.crest).padding(.top, 7)
            }
            Wave(phase: 3.6 + shift * 0.6, height: 5).fill(isDry ? Water.dry : Water.body).padding(.top, 14)
        }
        .onAppear { withAnimation(.easeOut(duration: 2.2)) { settled = true } }
        .accessibilityHidden(true)
    }
}

struct Droplet: Shape {
    func path(in rect: CGRect) -> Path {
        // As wide as twice the radius, and 2.55 radii high.
        let r = rect.width / 2, x = rect.midX, y = rect.maxY - r
        var path = Path()
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addCurve(to: CGPoint(x: x + r, y: y), control1: CGPoint(x: x + r * 0.35, y: y - r), control2: CGPoint(x: x + r, y: y - r * 0.62))
        path.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.addCurve(to: CGPoint(x: x, y: rect.minY), control1: CGPoint(x: x - r, y: y - r * 0.62), control2: CGPoint(x: x - r * 0.35, y: y - r))
        path.closeSubpath()
        return path
    }
}

// MARK: - Parts

struct MainButtonStyle: ButtonStyle {
    var fill = Water.button
    var ink = Water.onButton
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(size: 17.5, .semibold, relativeTo: .headline))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(fill, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

extension ButtonStyle where Self == MainButtonStyle {
    static var main: MainButtonStyle { MainButtonStyle() }
}

struct IconCircle: View {
    let symbol: String
    var tint = Water.accent
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Water.drop, in: Circle())
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
            .accessibilityHidden(true)
    }
}

/// A list whose rows have the app's card color, by day and by night.
struct WaterList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        List { Group(content: content).listRowBackground(Water.card) }
    }
}

struct WaterForm<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        Form { Group(content: content).listRowBackground(Water.card) }
    }
}

extension View {
    /// Puts a list or a form on the app's calm ground.
    func onWater() -> some View {
        scrollContentBackground(.hidden).background(Water.air.ignoresSafeArea())
    }
}

/// A picture for every word money is filed under, so a payment is known before it is read.
enum Symbols {
    private static let known: [(words: [String], symbol: String)] = [
        // Two bills with the same word in them should not look the same.
        (["فاتورة الجوال", "فاتورة جوال"], "phone.fill"),
        (["قهوة", "كوفي"], "cup.and.saucer.fill"),
        (["توصيل"], "takeoutbag.and.cup.and.straw.fill"),
        (["مطعم", "مطاعم", "اكل"], "fork.knife"),
        (["بقالة", "سوبرماركت", "تموينات"], "cart.fill"),
        (["صيدلية", "دواء", "علاج"], "pills.fill"),
        (["اسنان", "مستشفى", "عيادة", "طبيب", "دكتور"], "cross.case.fill"),
        (["صدقة", "تبرع", "زكاة"], "heart.fill"),
        (["سينما", "فلم", "تذاكر"], "ticket.fill"),
        (["بنزين", "وقود"], "fuelpump.fill"),
        (["ملابس"], "tshirt.fill"),
        (["ترفيه", "العاب"], "gamecontroller.fill"),
        (["اشتراك"], "arrow.triangle.2.circlepath"),
        (["سكن", "ايجار", "بيت", "شقة"], "house.fill"),
        // Before the phone, so "نت الجوال" is the internet and "قسط الجوال" is the phone.
        (["نت", "انترنت", "واي فاي", "الياف"], "wifi"),
        (["جوال", "هاتف"], "iphone"),
        (["نادي", "رياضة", "جيم"], "dumbbell.fill"),
        (["حلاق"], "scissors"),
        (["غسيل", "سيارة"], "car.fill"),
        (["تامين"], "shield.fill"),
        (["قسط", "اقساط"], "creditcard.fill"),
        (["كهرباء", "برق"], "bolt.fill"),
        (["ماء", "موية"], "drop.fill"),
        (["فاتورة", "فواتير"], "doc.text.fill"),
        (["اهل", "عائلة"], "figure.2"),
        (["الكترونيات"], "desktopcomputer"),
        (["سفر"], "airplane"),
        (["هدية", "هدايا"], "gift.fill"),
        (["رسوم"], "building.columns.fill"),
        (["راتب"], "wallet.pass.fill"),
        (["ادخار"], "banknote.fill"),
        (["حوالة", "حوالات", "تحويل"], "arrow.left.arrow.right"),
    ]

    static var all: [String] { known.map(\.symbol) }

    /// The first word that says something, looked for in the name and then the category.
    static func symbol(_ names: String..., fallback: String = "bag.fill") -> String {
        for name in names {
            // Whole words, with or without "ال", so "بنت" is never the internet.
            let words = LearningKey.normalize(name).split(separator: " ").map(String.init)
            for (keys, symbol) in known {
                for key in keys.map(LearningKey.normalize) {
                    if key.contains(" ") ? LearningKey.normalize(name).contains(key) : words.contains(where: { matches($0, key) }) { return symbol }
                }
            }
        }
        return fallback
    }

    private static func matches(_ word: String, _ key: String) -> Bool {
        let bare = word.hasPrefix("ال") && word.count >= 4 ? String(word.dropFirst(2)) : word
        return word == key || bare == key || (key.count >= 4 && bare.hasPrefix(key))
    }

    static func symbol(for item: TransactionItem) -> String {
        if item.needsReview { return "questionmark" }
        if item.bucket == .reimbursement { return "arrow.uturn.backward" }
        return symbol(item.category, fallback: item.direction == .inflow ? "arrow.down" : "bag.fill")
    }
}
