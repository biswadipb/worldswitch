import Foundation

struct Player: Identifiable, Equatable { let id: String; let name: String
    var display: String { name.hasPrefix(".") ? String(name.dropFirst()) : name } }

enum Status: Equatable {
    case off, starting, on, stopping, blocked, failed
    var text: String {
        switch self {
        case .off: return "Off"
        case .starting: return "Starting…"
        case .on: return "On"
        case .stopping: return "Saving and stopping…"
        case .blocked: return "Another server is running"
        case .failed: return "Didn't work. Try again."
        }
    }
}

/// Finds people who tried to join but aren't on the players list.
func joinRequests(log: String, allowed: [Player]) -> [Player] {
    var ids: [String: String] = [:], found: [Player] = []
    for line in log.split(separator: "\n") {
        if let r = line.range(of: "UUID of player "), let i = line.range(of: " is ", options: .backwards), r.upperBound < i.lowerBound {
            let id = line[i.upperBound...].trimmingCharacters(in: .whitespaces)
            if UUID(uuidString: id) != nil { ids[String(line[r.upperBound..<i.lowerBound])] = id }
        } else if line.contains("Disconnecting "), line.localizedCaseInsensitiveContains("whitelist"),
                  let r = line.range(of: "Disconnecting "), let e = line.range(of: " (", range: r.upperBound..<line.endIndex) {
            let name = String(line[r.upperBound..<e.lowerBound])
            if let id = ids[name] { found.removeAll { $0.id == id }; found.append(Player(id: id, name: name)) }
        }
    }
    return found.filter { p in !allowed.contains { $0.id == p.id } }
}

@MainActor
final class Server: ObservableObject {
    @Published var installed = Config.isInstalled
    @Published var steps: Set<Installer.Step> = []
    @Published var installing = false
    @Published var installError: String?
    @Published var wanted = false
    @Published var status: Status = .off
    @Published var players: [Player] = []
    @Published var requests: [Player] = []
    @Published var local: String?
    @Published var tailscale: String?
    @Published var message: String?
    @Published var adding = false
    private var busy = false
    private var dismissed: Set<String> = []
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }

    func install() {
        installing = true; installError = nil; steps = []
        Task {
            do {
                try await Installer(done: { s in await MainActor.run { _ = self.steps.insert(s) } }).install()
                installed = true
            } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost].contains(e.code) {
                installError = "Your Mac seems to be offline. Check your connection and try again."
            } catch { installError = error.localizedDescription }
            installing = false
        }
    }

    nonisolated static func isLoaded() -> Bool { run("/bin/launchctl", "print", "\(Config.domain)/\(Config.label)") == 0 }

    nonisolated static func readLog() -> String {
        guard let h = try? FileHandle(forReadingFrom: Config.log) else { return "" }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: end > 2_000_000 ? end - 2_000_000 : 0)
        return String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
    }

    nonisolated static func readPlayers() -> [Player] {
        guard let d = try? Data(contentsOf: Config.whitelist), let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return l.compactMap { e in (e["uuid"] as? String).map { Player(id: $0, name: e["name"] as? String ?? "Unknown") } }
    }

    func refresh() {
        guard installed else { return }
        Task.detached {
            let loaded = Self.isLoaded()
            let state = (try? String(contentsOf: Config.server.appendingPathComponent("state"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            let log = Self.readLog()
            let ready = loaded && state == "running" && isListening(Config.javaPort) && log.contains("For help, type")
            let players = Self.readPlayers(), asks = joinRequests(log: log, allowed: players), ip = addresses()
            await MainActor.run {
                (self.local, self.tailscale) = ip
                self.players = players
                self.requests = asks.filter { !self.dismissed.contains($0.id) }
                guard !self.busy else { return }
                self.wanted = loaded
                self.status = !loaded ? .off : ready ? .on : state == "blocked" ? .blocked : .starting
            }
        }
    }

    func set(_ on: Bool) {
        guard !busy, on != wanted else { return }
        busy = true; wanted = on; status = on ? .starting : .stopping; message = nil
        Task.detached {
            let job = "\(Config.domain)/\(Config.label)"
            if on {
                try? FileManager.default.removeItem(at: Config.server.appendingPathComponent("state"))
                run("/bin/launchctl", "enable", job)
                run("/bin/launchctl", "bootstrap", Config.domain, Config.agent.path)
            } else {
                run("/bin/launchctl", "disable", job)
                run("/bin/launchctl", "bootout", job)
                for _ in 0..<140 { if !Self.isLoaded() { break }; try? await Task.sleep(for: .milliseconds(500)) }
            }
            let ok = Self.isLoaded() == on
            if !ok {
                await MainActor.run { self.status = .failed; self.wanted = !on }
                try? await Task.sleep(for: .seconds(4))
            }
            await MainActor.run { self.busy = false; self.refresh() }
        }
    }

    /// Sends one command to the running server.
    nonisolated static func send(_ command: String) -> Bool {
        let fd = open(Config.console.path, O_WRONLY | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let bytes = Array((command + "\n").utf8)
        return write(fd, bytes, bytes.count) == bytes.count
    }

    func add(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        // Letters, digits, spaces and underscores only, so nothing else can reach the server's console.
        let ok = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _"))
        guard (1...16).contains(name.count), name.unicodeScalars.allSatisfy(ok.contains) else { message = "That doesn't look like a player name."; return }
        guard status == .on else { message = "Switch the server on first."; return }
        adding = true; message = nil
        Task.detached {
            let before = Self.readLog().count
            var result = "The server didn't answer. Try again."
            if Self.send("fwhitelist add " + (name.contains(" ") ? "\"\(name)\"" : name)) {
                for _ in 0..<30 {
                    try? await Task.sleep(for: .milliseconds(500))
                    let new = Self.readLog().dropFirst(before)
                    if new.contains("has been added to the whitelist") { result = ""; break }
                    if new.contains("already whitelisted") || new.contains("was already") { result = "\(name) is already on the list."; break }
                    if new.contains("unable to find any existing account") { result = "No account found yet. Ask \(name) to try joining, then press Allow here."; break }
                    if new.contains("temporarily unavailable") { result = "The lookup service is down. Ask \(name) to try joining, then press Allow here."; break }
                }
            }
            let text = result
            await MainActor.run { self.adding = false; self.message = text.isEmpty ? nil : text; self.refresh() }
        }
    }

    private func save(_ list: [Player]) {
        do {
            let d = try JSONSerialization.data(withJSONObject: list.map { ["uuid": $0.id, "name": $0.name] }, options: .prettyPrinted)
            try d.write(to: Config.whitelist, options: .atomic)
            _ = Self.send("whitelist reload")
            players = list; message = nil
        } catch { message = "The players list couldn't be saved." }
    }
    func allow(_ p: Player) { save(Self.readPlayers().filter { $0.id != p.id } + [p]); requests.removeAll { $0.id == p.id } }
    func remove(_ p: Player) { dismissed.insert(p.id); save(Self.readPlayers().filter { $0.id != p.id }) }
    func dismiss(_ p: Player) { dismissed.insert(p.id); requests.removeAll { $0.id == p.id } }
}
