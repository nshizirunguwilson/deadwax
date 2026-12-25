import SwiftUI
import UIKit

/// Everything the phone lets you feel. Small things feel small, finished things feel finished.
enum Buzz {
    /// A choice changed: tabs, shuffle, repeat, a tick in a list.
    case tick
    /// A button.
    case tap
    /// Sound starts or stops, a song is lifted.
    case firm
    /// A screen opens or closes.
    case soft
    /// Saved, added, placed, arrived.
    case done
    /// About to delete.
    case warn
    case fail

    private static let select = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let softly = UIImpactFeedbackGenerator(style: .soft)
    private static let note = UINotificationFeedbackGenerator()

    func play() {
        switch self {
        case .tick: Self.select.selectionChanged()
        case .tap: Self.light.impactOccurred(intensity: 0.7)
        case .firm: Self.rigid.impactOccurred(intensity: 0.8)
        case .soft: Self.softly.impactOccurred(intensity: 0.8)
        case .done: Self.note.notificationOccurred(.success)
        case .warn: Self.note.notificationOccurred(.warning)
        case .fail: Self.note.notificationOccurred(.error)
        }
    }
}

extension EnvironmentValues {
    /// 0 while Now Playing is still the mini player, 1 once it fills the screen.
    @Entry var rise: CGFloat = 1
    /// Joins a row's cover to the page it opens.
    @Entry var zoom: Namespace.ID?
}

/// The mini player grows into Now Playing. This hands every step on the way to the screen,
/// which decides what each part does. With Reduce Motion it only fades.
struct Rising: View, Animatable {
    var rise: CGFloat
    let foot: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    nonisolated var animatableData: CGFloat {
        get { rise }
        set { rise = newValue }
    }

    var body: some View {
        if rise > 0.001 {
            NowPlaying(foot: foot)
                .environment(\.rise, still ? 1 : min(rise, 1))
                .opacity(still ? rise : 1)
                .transition(.identity)
        }
    }
}

/// Song words and covers leave the way you are going: left for the next song, right for the one before.
struct Passing: Transition {
    var by: CGFloat = 26
    func body(content: Content, phase: TransitionPhase) -> some View { content.modifier(Shift(by: by, phase: phase)) }

    private struct Shift: ViewModifier {
        let by: CGFloat, phase: TransitionPhase
        // Read here, not passed in: a view on its way out no longer hears from its parent.
        @Environment(Player.self) private var player
        func body(content: Content) -> some View {
            content.offset(x: -phase.value * by * (player.forward ? 1 : -1)).opacity(phase.isIdentity ? 1 : 0)
        }
    }
}

/// Two icons in one place. One shrinks away while the other grows in.
struct Swap: View {
    let on: String, off: String
    let isOn: Bool
    let size: CGFloat
    var body: some View {
        ZStack {
            Icon(on, size).scaleEffect(isOn ? 1 : 0.5).opacity(isOn ? 1 : 0)
            Icon(off, size).scaleEffect(isOn ? 0.5 : 1).opacity(isOn ? 0 : 1)
        }
        .animation(.snappy(duration: 0.24), value: isOn)
    }
}

// MARK: Player buttons, the same in the mini player and Now Playing

struct PlayButton: View {
    let size: CGFloat, side: CGFloat
    let icon: Color, plate: Color
    var lift: Lift?
    @Environment(Player.self) private var player
    var body: some View {
        Button { Buzz.firm.play(); player.toggle() } label: {
            Swap(on: "pause", off: "play", isOn: player.playing, size: size).foregroundStyle(icon)
                .frame(width: side, height: side).plate(Squircle(circle: side), plate, lift)
        }
        .buttonStyle(Press())
        .accessibilityLabel(player.playing ? "Pause" : "Play")
    }
}

/// Previous and Next. The arrow jumps a little the way it points.
struct SkipButton: View {
    let forward: Bool
    let size: CGFloat
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var taps = 0
    var body: some View {
        Button {
            Buzz.tap.play()
            taps += 1
            forward ? player.skip() : player.back()
        } label: {
            Icon(forward ? "next" : "prev", size)
                .keyframeAnimator(initialValue: CGFloat(0), trigger: taps) { [still] icon, x in icon.offset(x: still ? 0 : x) } keyframes: { _ in
                    CubicKeyframe(forward ? 5 : -5, duration: 0.09)
                    SpringKeyframe(0, duration: 0.3, spring: .snappy)
                }
                .frame(width: 44, height: 44)
        }
        .buttonStyle(Press())
        .accessibilityLabel(forward ? "Next" : "Previous")
    }
}

struct ShuffleButton: View {
    let on: Color, off: Color
    var size: CGFloat = 23
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    var body: some View {
        let isOn = player.queue.shuffled
        Button {
            player.arrange { $0.setShuffled(!$0.shuffled) }
            shell.say(isOn ? "Shuffle off" : "Shuffle on", .tick)
        } label: {
            Icon("shuffle", size).foregroundStyle(isOn ? on : off).frame(width: 44, height: 44)
                .overlay(alignment: .bottom) { Dot(on: isOn, color: on) }
                .animation(.snappy(duration: 0.24), value: isOn)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Shuffle")
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// Tap to go round: off, all songs, this song. Hold to pick one from a list.
struct RepeatButton: View {
    let on: Color, off: Color
    var size: CGFloat = 23
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        let mode = player.queue.repeating
        Menu {
            Picker("Repeat", selection: Binding { mode } set: { set($0) }) {
                Text("Repeat off").tag(PlayQueue.Repeat.off)
                Text("Repeat all songs").tag(PlayQueue.Repeat.all)
                Text("Repeat this song").tag(PlayQueue.Repeat.one)
            }
        } label: {
            Icon("repeat", size)
                .overlay { Text("1").font(.inter(9, .bold)).scaleEffect(mode == .one ? 1 : 0.3).opacity(mode == .one ? 1 : 0) }
                .foregroundStyle(mode == .off ? off : on)
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottom) { Dot(on: mode != .off, color: on) }
                .contentShape(.rect)
                .animation(.snappy(duration: 0.24), value: mode)
        } primaryAction: {
            set(mode == .off ? .all : mode == .all ? .one : .off)
        }
        .dynamicTypeSize(.large)
        .accessibilityLabel("Repeat")
        .accessibilityValue(mode == .off ? "Off" : mode == .all ? "All songs" : "This song")
    }

    private func set(_ mode: PlayQueue.Repeat) {
        player.arrange { $0.repeating = mode }
        shell.say(mode == .off ? "Repeat off" : mode == .all ? "Repeating all songs" : "Repeating this song", .tick)
    }
}

private struct Dot: View {
    let on: Bool, color: Color
    var body: some View {
        Circle().fill(color).frame(width: 4, height: 4).scaleEffect(on ? 1 : 0.1).opacity(on ? 1 : 0).accessibilityHidden(true)
    }
}

struct HeartButton: View {
    let song: Song
    let on: Color, off: Color
    var size: CGFloat = 24
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button {
            (song.liked ? Buzz.tap : .firm).play()
            library.update(song.id) { $0.liked.toggle() }
        } label: {
            Swap(on: "heart-on", off: "heart", isOn: song.liked, size: size)
                .foregroundStyle(song.liked ? on : off)
                .keyframeAnimator(initialValue: CGFloat(1), trigger: song.liked) { [still] icon, s in icon.scaleEffect(still ? 1 : s) } keyframes: { _ in
                    CubicKeyframe(1.25, duration: 0.12)
                    SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                }
                .frame(width: 44, height: 44)
        }
        .buttonStyle(Press())
        .accessibilityLabel(song.liked ? "Unlike" : "Like")
    }
}

/// No dimming under the finger, for a button that moves as a whole once tapped.
struct Steady: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
