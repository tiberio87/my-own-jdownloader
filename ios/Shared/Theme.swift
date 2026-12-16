import SwiftUI

// The look of the native screens (setup, lock, error page, share sheet): the dark ground and colours of the Android app.
enum Theme {
    static let accent = Color(hex: 0x10AC84)
    static let muted = Color(hex: 0x8B949E)
    static let error = Color(hex: 0xD14343)
    static let border = Color(hex: 0x30363D)
    static let base = Color(hex: 0x0D1117)
    static let card = Color(hex: 0x161B22).opacity(0.9)
    static let hint = Color(hex: 0x6E7681)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// A very quiet background: a few soft colour glows drift slowly over the dark base (periods of 20-40 seconds).
// Stands still if the system asks for reduced motion.
struct AmbientBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Glow {
        let color: UInt32, cx: Double, cy: Double, ax: Double, ay: Double, period: Double, phase: Double, radius: Double, alpha: Double
    }
    private static let glows = [
        Glow(color: 0x015866, cx: 0.25, cy: 0.20, ax: 0.20, ay: 0.12, period: 34, phase: 0, radius: 0.75, alpha: 0x90 / 255.0),
        Glow(color: 0x10AC84, cx: 0.80, cy: 0.75, ax: 0.18, ay: 0.14, period: 41, phase: 2, radius: 0.60, alpha: 0x48 / 255.0),
        Glow(color: 0xFECF02, cx: 0.70, cy: 0.15, ax: 0.15, ay: 0.10, period: 27, phase: 4, radius: 0.40, alpha: 0x14 / 255.0)
    ]
    private static let start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.base))
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSince(Self.start)
                for g in Self.glows {
                    let angle = 2 * Double.pi * t / g.period + g.phase
                    let center = CGPoint(x: size.width * (g.cx + g.ax * sin(angle)), y: size.height * (g.cy + g.ay * cos(angle)))
                    let r = max(size.width, size.height) * g.radius
                    let color = Color(hex: g.color)
                    ctx.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(Gradient(colors: [color.opacity(g.alpha), color.opacity(0)]), center: center, startRadius: 0, endRadius: r))
                }
            }
        }
        .ignoresSafeArea()
    }
}

// Logo, name and a line of text: the head of the setup and the lock screen.
struct Brand: View {
    let subtitle: String
    var floating = false
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Image("Logo").resizable().scaledToFit().frame(width: 96, height: 96)
                .offset(y: up ? -5 : 0)
                .onAppear {
                    guard floating, !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { up = true }
                }
            Text("My Own JD").font(.system(size: 26, weight: .bold)).foregroundStyle(.white).padding(.top, 12)
            Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.muted).padding(.top, 2).padding(.bottom, 28)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 10).fill(secondary ? Theme.base : Theme.accent))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(secondary ? Theme.border : .clear))
            .opacity(!isEnabled ? 0.6 : configuration.isPressed ? 0.8 : 1)
    }
}

// The card the forms sit on.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(20)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 15)).foregroundStyle(.white).tint(Theme.accent)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.base))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}
