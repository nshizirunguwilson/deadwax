import Foundation
import Observation
import UIKit

/// Joins the server, the importer and the library for the Receive screen.
@Observable
final class Receiver {
    struct Arrival: Identifiable {
        enum State: Equatable { case coming(Double), tidying, done, refused(String) }
        let id: UUID
        var name: String
        var state: State
        var song: UUID?
    }

    private(set) var address: String?
    private(set) var code = TransferServer.randomCode()
    private(set) var arrivals: [Arrival] = []
    private(set) var expected = 0
    private(set) var settled = 0
    private(set) var problem: String?
    private(set) var on = false

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var server: TransferServer?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var importing: Task<Void, Never>?
    @ObservationIgnored private var waiting: [(id: UUID, name: String, file: URL)] = []

    init(library: Library) {
        self.library = library
        // Half uploads left from a crash or a closed app.
        let temp = FileManager.default.temporaryDirectory
        for f in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? []
        where f.lastPathComponent.hasPrefix("arriving-") { try? FileManager.default.removeItem(at: f) }
    }

    var busy: Bool {
        arrivals.contains { a in
            if case .coming = a.state { return true }
            return a.state == .tidying
        }
    }

    /// Nothing on its way and nothing promised.
    var idle: Bool { !busy && settled >= expected }

    /// The phone slept or changed Wi-Fi: open the door again unless a song is coming through it.
    func refresh() {
        guard on, !busy else { return }
        stop()
        start()
    }

    func start() {
        guard !on else { return }
        on = true
        problem = nil
        if !busy { settled = 0; expected = 0; arrivals = [] }
        guard let url = Bundle.main.url(forResource: "send", withExtension: "html"), let page = try? Data(contentsOf: url) else {
            problem = "The page for your Mac is missing from the app."
            return
        }
        let library = self.library
        let s = TransferServer(code: code, page: page) { name, bytes in
            await MainActor.run { library.has(name: name, bytes: bytes) }
        }
        server = s
        listening = Task { [weak self] in
            for await event in s.events { self?.handle(event) }
        }
        s.start()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func stop() {
        guard on else { return }
        on = false
        server?.stop()
        server = nil
        address = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func handle(_ event: TransferServer.Event) {
        switch event {
        case .ready(let port):
            guard on else { return }
            if let ip = WiFi.address() { address = "\(ip):\(port)"; problem = nil }
            else { problem = "This iPhone is not on Wi-Fi. Join the same network as your Mac." }
        case .failed(let why): problem = why
        case .newCode(let c): code = c
        case .expecting(let n):
            if settled >= expected { settled = 0; expected = 0 }
            expected += n
        case .began(let id, let name, _):
            arrivals.insert(Arrival(id: id, name: name, state: .coming(0)), at: 0)
        case .progress(let id, let p): set(id, .coming(p))
        case .arrived(let id, let name, _, let file):
            set(id, .tidying)
            waiting.append((id, name, file))
            importNext()
        case .dropped(let id):
            set(id, .refused("The connection stopped"))
            settle()
        case .refused(let name, let why):
            arrivals.insert(Arrival(id: UUID(), name: name, state: .refused(why)), at: 0)
            settle()
        }
    }

    /// One song at a time, so the phone stays cool and the order stays right.
    private func importNext() {
        guard importing == nil, !waiting.isEmpty else { return }
        let item = waiting.removeFirst()
        importing = Task {
            do {
                let song = try await Importer.take(item.file, named: item.name, knownArtists: library.artistKeys)
                library.add(song)
                if let i = arrivals.firstIndex(where: { $0.id == item.id }) { arrivals[i].song = song.id }
                set(item.id, .done)
            } catch {
                try? FileManager.default.removeItem(at: item.file)
                set(item.id, .refused("This file could not be read as a song"))
            }
            settle()
            importing = nil
            importNext()
        }
    }

    private func settle() {
        settled += 1
        expected = max(expected, settled)
    }

    private func set(_ id: UUID, _ state: Arrival.State) {
        if let i = arrivals.firstIndex(where: { $0.id == id }) { arrivals[i].state = state }
    }
}
