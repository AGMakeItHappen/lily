import AppKit
import SwiftUI

// How every Lily window looks. Controls are drawn here because macOS colors its own with the accent color from System Settings.

struct Look: Equatable {
    var theme: Theme
    var flower: Flower
    var scale: Double
    var opacity: Double
    var rounded: Bool
    var showsFlower: Bool

    init(_ s: Settings) {
        theme = s.theme(); flower = s.flower(); scale = s.textSize.scale; opacity = s.windowOpacity; rounded = s.roundedCorners; showsFlower = s.backgroundFlower
    }
    func font(_ size: Double, _ weight: Font.Weight = .regular, _ design: Font.Design = .default) -> Font { .system(size: (size * scale).rounded(), weight: weight, design: design) }
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: rounded ? 8 : 0, style: .continuous) }

    /// Colors a window and its title bar. The appearance decides how macOS draws what is left to it, such as menus and scroll bars.
    @MainActor
    func dress(_ w: NSWindow, solid: Bool = false) {
        let clear = solid ? 1 : opacity
        w.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        w.titlebarAppearsTransparent = true
        w.titlebarSeparatorStyle = .none
        w.isOpaque = clear >= 1
        w.backgroundColor = NSColor(theme.surfaceColor).withAlphaComponent(clear)
    }
}

private struct LookKey: EnvironmentKey { static let defaultValue = Look(.standard) }
extension EnvironmentValues {
    var look: Look { get { self[LookKey.self] } set { self[LookKey.self] = newValue } }
}

extension View {
    /// Everything inside takes the theme's colors and controls.
    func themed(_ look: Look) -> some View {
        self.environment(\.look, look).environment(\.colorScheme, look.theme.isDark ? .dark : .light)
            .font(look.font(13)).foregroundStyle(look.theme.textColor).tint(look.theme.accentColor)
            .buttonStyle(ThemedButton()).toggleStyle(ThemedToggle()).textFieldStyle(ThemedField())
    }

    /// A large, faint flower growing in from the bottom corner.
    func flowerBehind(_ look: Look) -> some View {
        background(alignment: .bottomTrailing) {
            if look.showsFlower {
                FlowerPicture(flower: look.flower, theme: look.theme, pixels: 640).frame(width: 380, height: 380).offset(x: 110, y: 120)
                    .opacity(look.flower == .aster ? 0.16 : 0.07).allowsHitTesting(false)
            }
        }
        .clipped()
    }
}

struct ThemedButton: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View { Face(main: main, configuration: configuration) }

    private struct Face: View {
        let main: Bool
        let configuration: Configuration
        @Environment(\.look) private var look
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let t = look.theme
            configuration.label.font(look.font(13)).lineLimit(1).foregroundStyle(main ? t.onAccentColor : t.textColor)
                .padding(.horizontal, 12 * look.scale).padding(.vertical, 5 * look.scale).frame(minHeight: 26 * look.scale)
                .background(look.shape.fill(main ? t.accentColor : t.buttonColor))
                .overlay(look.shape.strokeBorder(t.accentColor.opacity(main ? 0 : 0.35)))
                .contentShape(Rectangle()).opacity(!enabled ? 0.5 : configuration.isPressed ? 0.75 : 1)
        }
    }
}

struct ThemedToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.look) private var look
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let t = look.theme, box = RoundedRectangle(cornerRadius: look.rounded ? 4 : 0)
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 8) {
                    box.fill(configuration.isOn ? t.accentColor : t.fieldColor).frame(width: 16 * look.scale, height: 16 * look.scale)
                        .overlay(box.strokeBorder(configuration.isOn ? t.accentColor : t.quietColor))
                        .overlay { if configuration.isOn { Image(systemName: "checkmark").font(look.font(10, .bold)).foregroundStyle(t.onAccentColor) } }
                    configuration.label.multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).opacity(enabled ? 1 : 0.5)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox) }
        }
    }
}

struct ThemedField: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View { configuration.textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 5).fieldBox() }
}

private struct FieldBox: ViewModifier {
    @Environment(\.look) private var look
    func body(content: Content) -> some View {
        content.foregroundStyle(look.theme.textColor).background(look.shape.fill(look.theme.fieldColor)).overlay(look.shape.strokeBorder(look.theme.accentColor.opacity(0.35)))
    }
}
extension View { func fieldBox() -> some View { modifier(FieldBox()) } }

/// One choice from a few, side by side. Also the row of tabs.
struct ThemedTabs<T: Hashable>: View {
    let title: String
    let options: [(T, String)]
    @Binding var selection: T
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                let on = value == selection
                Button { selection = value } label: { face(name, on) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(look.shape.fill(look.theme.buttonColor)).overlay(look.shape.strokeBorder(look.theme.accentColor.opacity(0.35)))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private func face(_ name: String, _ on: Bool) -> some View {
        let ink: Color = on ? look.theme.onAccentColor : look.theme.textColor, ground: Color = on ? look.theme.accentColor : .clear
        return Text(name).font(look.font(13, on ? .semibold : .regular)).lineLimit(1).fixedSize().foregroundStyle(ink)
            .padding(.horizontal, 13 * look.scale).padding(.vertical, 5 * look.scale).background(look.shape.fill(ground)).contentShape(Rectangle())
    }
}

/// One choice from many. The button is ours; the list that opens is a macOS menu in the theme's light or dark.
struct ThemedPicker<T: Hashable>: View {
    let title: String
    let options: [(T, String)]
    @Binding var selection: T
    var width: Double
    @Environment(\.look) private var look

    var body: some View {
        Menu {
            ForEach(options, id: \.0) { value, name in
                Button { selection = value } label: { if value == selection { Label(name, systemImage: "checkmark") } else { Text(name) } }
            }
        } label: { MenuFace(text: options.first { $0.0 == selection }?.1 ?? "Choose", width: width * look.scale) }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(title)
    }
}

struct MenuFace: View {
    let text: String
    var width: Double?
    @Environment(\.look) private var look
    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(1)
            if width != nil { Spacer(minLength: 0) }
            Image(systemName: "chevron.down").font(look.font(9, .semibold))
        }
        .font(look.font(13)).foregroundStyle(look.theme.textColor).padding(.horizontal, 10 * look.scale).frame(width: width.map { CGFloat($0) }, height: 26 * look.scale)
        .background(look.shape.fill(look.theme.buttonColor)).overlay(look.shape.strokeBorder(look.theme.accentColor.opacity(0.35))).contentShape(Rectangle())
    }
}

struct ThemedSlider: View {
    let title: String
    let low: String
    let high: String
    let range: ClosedRange<Double>
    let step: Double
    @Binding var value: Double
    @Environment(\.look) private var look

    private func set(_ v: Double) {
        let new = min(max((v / step).rounded() * step, range.lowerBound), range.upperBound)
        if abs(new - value) > step / 10 { value = new }
    }

    var body: some View {
        let share = min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1), t = look.theme
        HStack(spacing: 10) {
            Text(low).font(look.font(11)).foregroundStyle(t.quietColor)
            GeometryReader { g in
                let reach = g.size.width - 16
                ZStack(alignment: .leading) {
                    Capsule().fill(t.fieldColor).overlay(Capsule().strokeBorder(t.quietColor.opacity(0.6))).frame(height: 6)
                    Capsule().fill(t.accentColor).frame(width: 8 + reach * share, height: 6)
                    Circle().fill(t.accentColor).overlay(Circle().strokeBorder(t.textColor, lineWidth: 1.5)).frame(width: 16, height: 16).offset(x: reach * share)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in set(range.lowerBound + (d.location.x - 8) / reach * (range.upperBound - range.lowerBound)) })
            }
            .frame(width: 240 * look.scale, height: 22)
            .focusable().onMoveCommand { d in if d == .left || d == .down { set(value - step) } else { set(value + step) } }
            Text(high).font(look.font(11)).foregroundStyle(t.quietColor)
        }
        .accessibilityRepresentation { Slider(value: $value, in: range, step: step) { Text(title) } }
    }
}

/// Yes-or-no questions in the theme's colors. Anything but the button that agrees counts as no.
@MainActor
enum ThemedQuestion {
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { NSApp.stopModal(withCode: .cancel) }
    }

    /// Answers instead of showing a window, in tests.
    static var stand: ((String, String) -> Bool)?

    static func ask(_ title: String, _ text: String, button: String) -> Bool {
        if let stand { return stand(title, text) }
        let look = Look(BarModel.shared.settings)
        let w = Window(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        look.dress(w, solid: true)
        let host = NSHostingView(rootView: QuestionView(title: title, text: text, button: button) { NSApp.stopModal(withCode: $0 ? .OK : .cancel) }.themed(look))
        w.contentView = host
        w.setContentSize(host.fittingSize)
        w.level = .modalPanel
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        let answer = NSApp.runModal(for: w)
        w.orderOut(nil)
        return answer == .OK
    }
}

struct QuestionView: View {
    let title: String
    let text: String
    let button: String
    let done: (Bool) -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                FlowerPicture(flower: look.flower, theme: look.theme).frame(width: 40, height: 40)
                Text(title).font(look.font(15, .semibold)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            }
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
            }
            .frame(maxHeight: 280)
            HStack {
                Spacer()
                Button("Cancel") { done(false) }.keyboardShortcut(.cancelAction)
                Button(button) { done(true) }.buttonStyle(ThemedButton(main: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).padding(.top, 8).frame(width: 420 * look.scale)
    }
    private var words: some View { Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}
