import SwiftUI

struct ReceiveScreen: View {
    @Environment(Receiver.self) private var receiver
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        VStack(spacing: 0) {
            ScreenHead(title: "Receive") { IconButton("left", "Back to Home", buzz: nil) { shell.go(.home) } } right: {
                IconButton("dots", "Help") { shell.sheet = .help }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    card
                    if receiver.arrivals.isEmpty { steps } else { arriving }
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(.white)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(receiver.problem == nil ? "Open this in your Mac's browser" : "Not ready").font(.inter(14)).foregroundStyle(Color.mist)
            if let problem = receiver.problem {
                Text(problem).font(.inter(17, .semibold)).lineSpacing(4).padding(.top, 10)
                Button("Try again") { Buzz.tap.play(); receiver.refresh() }.font(.inter(15, .semibold)).frame(minHeight: 44).padding(.top, 8)
            } else {
                Text(receiver.address ?? "One moment").font(.inter(32, .bold)).tracking(-1.1).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 10).textSelection(.enabled)
                Rectangle().fill(Color(red: 53 / 255, green: 59 / 255, blue: 74 / 255)).frame(height: 1).padding(.top, 20).padding(.bottom, 16)
                HStack {
                    Text("Then type this code").font(.inter(14)).foregroundStyle(Color.mist)
                    Spacer()
                    Text(receiver.code).font(.inter(22, .semibold)).tracking(3.5).monospacedDigit().padding(.trailing, -3.5)
                        .accessibilityLabel(receiver.code.map(String.init).joined(separator: " "))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(EdgeInsets(top: 24, leading: 24, bottom: 20, trailing: 24))
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Squircle(45), .ink, .big)
        .padding(.horizontal, 20).padding(.top, 10)
    }

    private var steps: some View {
        Text("Your Mac and iPhone need to be on the same Wi-Fi. Drop songs or whole folders on the page, and keep Deadwax open until they are in.")
            .font(.inter(15)).lineSpacing(5).foregroundStyle(Color.grey).padding(.horizontal, 24).padding(.top, 30)
    }

    private var arriving: some View {
        VStack(alignment: .leading, spacing: 0) {
            let all = max(receiver.expected, receiver.arrivals.count)
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(receiver.idle ? "All in" : "Arriving")
                Spacer()
                Text("\(receiver.settled) of \(all)").font(.inter(14)).monospacedDigit().foregroundStyle(Color.grey)
            }
            .padding(.top, 28)
            Capsule().fill(Color.track).frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(Color.ink).frame(width: g.size.width * CGFloat(receiver.settled) / CGFloat(max(all, 1))) }
                }
                .padding(.top, 14).padding(.bottom, 8)
                .animation(.smooth, value: receiver.settled).accessibilityHidden(true)
            LazyVStack(spacing: 0) { ForEach(receiver.arrivals) { row($0).transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .animation(.smooth(duration: 0.3), value: receiver.arrivals.count)
            if !receiver.idle {
                Text("Titles are tidied as songs land. Keep Deadwax open until all \(all) are in.")
                    .font(.inter(13)).lineSpacing(3).foregroundStyle(Color.grey).padding(.top, 14)
            }
        }
        .padding(.horizontal, 22)
    }

    private func row(_ a: Receiver.Arrival) -> some View {
        let song = library.song(a.song)
        return HStack(spacing: 14) {
            Cover(song: song?.id, size: 48, radius: 21, lift: .thumb)
            VStack(alignment: .leading, spacing: 4) {
                Text(song?.title ?? (a.name as NSString).deletingPathExtension).font(.inter(15.5, .semibold))
                Text(under(a)).font(.inter(13)).foregroundStyle(Color.grey)
            }
            .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            switch a.state {
            case .coming(let p): Text("\(Int(p * 100))%").font(.inter(14, .semibold)).monospacedDigit()
            case .tidying: ProgressView()
            case .done: Icon("check", 22).accessibilityLabel("Arrived")
            case .refused: Icon("x", 20).foregroundStyle(Color.grey).accessibilityLabel("Left out")
            }
        }
        .frame(minHeight: 65)
        .contentShape(.rect)
        .onTapGesture { if let song { Buzz.firm.play(); player.playNow(song) } }
    }

    private func under(_ a: Receiver.Arrival) -> String {
        if case .refused(let why) = a.state { why } else { a.name }
    }
}
