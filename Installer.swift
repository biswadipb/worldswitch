import Foundation

struct Download { let name: String; let url: URL; let sha256: String; let to: URL }

/// Downloads everything from the projects' own sites, checks each file, and writes the settings.
struct Installer {
    enum Step: String, CaseIterable {
        case versions = "Finding versions that work together"
        case java = "Java"
        case paper = "Minecraft server (Paper)"
        case plugins = "Phone and tablet support"
        case settings = "Settings"
    }
    let done: @Sendable (Step) async -> Void

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "Worldswitch/0.1"]
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()

    func json(_ url: String) async throws -> Any {
        let (d, r) = try await Self.session.data(from: URL(string: url)!)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("A download site isn't responding. Try again in a few minutes.") }
        return try JSONSerialization.jsonObject(with: d)
    }

    func fetch(_ d: Download) async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: d.to.path), try sha256(of: d.to) == d.sha256 { return }
        let (tmp, r) = try await Self.session.download(from: d.url)
        defer { try? fm.removeItem(at: tmp) }
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Couldn't download \(d.name). Try again in a few minutes.") }
        guard try sha256(of: tmp) == d.sha256.lowercased() else { throw Problem("\(d.name) didn't match its official checksum, so it wasn't used. Try again.") }
        try? fm.removeItem(at: d.to)
        try fm.moveItem(at: tmp, to: d.to)
    }

    /// Newest Minecraft version that has a stable Paper build.
    func paper() async throws -> (version: String, java: Int, file: Download) {
        let api = "https://fill.papermc.io/v3/projects/paper"
        guard let root = try await json(api) as? [String: Any], let groups = root["versions"] as? [String: [String]] else { throw Problem("Paper's version list couldn't be read.") }
        let versions = groups.values.flatMap { $0 }
            .filter { $0.range(of: #"^\d+(\.\d+)+$"#, options: .regularExpression) != nil }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for v in versions.prefix(8) {
            guard let builds = try await json("\(api)/versions/\(v)/builds") as? [[String: Any]] else { continue }
            let stable = builds.filter { $0["channel"] as? String == "STABLE" }
            guard let b = stable.max(by: { ($0["id"] as? Int ?? 0) < ($1["id"] as? Int ?? 0) }),
                  let f = (b["downloads"] as? [String: [String: Any]])?["server:default"],
                  let link = f["url"] as? String, let url = URL(string: link),
                  let sum = (f["checksums"] as? [String: String])?["sha256"],
                  let info = try await json("\(api)/versions/\(v)") as? [String: Any],
                  let java = (((info["version"] as? [String: Any])?["java"] as? [String: Any])?["version"] as? [String: Any])?["minimum"] as? Int
            else { continue }
            return (v, java, Download(name: "Paper", url: url, sha256: sum, to: Config.server.appendingPathComponent("paper.jar")))
        }
        throw Problem("No stable server version is available right now.")
    }

    func java(_ major: Int) async throws -> Download {
        #if arch(arm64)
        let arch = "aarch64"
        #else
        let arch = "x64"
        #endif
        let list = try await json("https://api.adoptium.net/v3/assets/latest/\(major)/hotspot?os=mac&architecture=\(arch)&image_type=jre") as? [[String: Any]]
        guard let p = (list?.first?["binary"] as? [String: Any])?["package"] as? [String: Any],
              let link = p["link"] as? String, let url = URL(string: link), let sum = p["checksum"] as? String
        else { throw Problem("Java \(major) isn't available for this Mac.") }
        return Download(name: "Java", url: url, sha256: sum, to: Config.home.appendingPathComponent("java.tar.gz"))
    }

    func geyser(_ project: String, _ file: String) async throws -> Download {
        let api = "https://download.geysermc.org/v2/projects/\(project)/versions/latest/builds/latest"
        guard let b = try await json(api) as? [String: Any], let v = b["version"] as? String, let n = b["build"] as? Int,
              let sum = (b["downloads"] as? [String: [String: String]])?["spigot"]?["sha256"]
        else { throw Problem("Couldn't find the latest \(project).") }
        return Download(name: project.capitalized, url: URL(string: "https://download.geysermc.org/v2/projects/\(project)/versions/\(v)/builds/\(n)/downloads/spigot")!,
                        sha256: sum, to: Config.server.appendingPathComponent("plugins/\(file)"))
    }

    func viaVersion() async throws -> Download {
        let api = "https://hangar.papermc.io/api/v1/projects/ViaVersion"
        let (d, _) = try await Self.session.data(from: URL(string: api + "/latestrelease")!)
        let v = String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.range(of: #"^[0-9A-Za-z.\-]+$"#, options: .regularExpression) != nil,
              let info = try await json("\(api)/versions/\(v)") as? [String: Any],
              let p = (info["downloads"] as? [String: [String: Any]])?["PAPER"],
              let link = p["downloadUrl"] as? String, let url = URL(string: link),
              let sum = (p["fileInfo"] as? [String: Any])?["sha256Hash"] as? String
        else { throw Problem("Couldn't find the latest ViaVersion.") }
        return Download(name: "ViaVersion", url: url, sha256: sum, to: Config.server.appendingPathComponent("plugins/ViaVersion.jar"))
    }

    /// Only call this after the person has agreed to the Minecraft EULA.
    func install() async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Config.server.appendingPathComponent("plugins/Geyser-Spigot"), withIntermediateDirectories: true)
        async let g = geyser("geyser", "Geyser-Spigot.jar")
        async let f = geyser("floodgate", "floodgate-spigot.jar")
        async let v = viaVersion()
        let p = try await paper()
        let j = try await java(p.java)
        let plugins = try await [g, f, v]
        await done(.versions)

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await fetch(j)
                try? fm.removeItem(at: Config.runtime)
                try fm.createDirectory(at: Config.runtime, withIntermediateDirectories: true)
                guard run("/usr/bin/tar", "-xzf", j.to.path, "-C", Config.runtime.path, "--strip-components", "1") == 0 else { throw Problem("Java couldn't be unpacked. Check that your Mac has free space.") }
                try? fm.removeItem(at: j.to)
                await done(.java)
            }
            group.addTask { try await fetch(p.file); await done(.paper) }
            group.addTask {
                for d in plugins { try await fetch(d) }
                await done(.plugins)
            }
            try await group.waitForAll()
        }
        try writeSettings()
        try JSONSerialization.data(withJSONObject: ["minecraft": p.version, "java": p.java]).write(to: Config.marker)
        await done(.settings)
    }

    func writeSettings() throws {
        let s = Config.server
        func write(_ text: String, _ path: String, keep: Bool = true) throws {
            let u = s.appendingPathComponent(path)
            if keep, FileManager.default.fileExists(atPath: u.path) { return }
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("eula=true\n", "eula.txt", keep: false)
        try write("server-port=\(Config.javaPort)\nmotd=My Worldswitch world\nmax-players=10\nwhite-list=true\nenforce-whitelist=true\nonline-mode=true\n", "server.properties")
        try write("bedrock:\n  port: \(Config.bedrockPort)\njava:\n  auth-type: floodgate\n", "plugins/Geyser-Spigot/config.yml")
        try write("[]\n", "whitelist.json")
        let gb = ProcessInfo.processInfo.physicalMemory >> 30
        try write("""
        #!/bin/bash
        # Written by Worldswitch and started by launchd.
        cd "$(dirname "$0")" || exit 1
        in_use() { /usr/sbin/lsof -nP -tiTCP:\(Config.javaPort) -sTCP:LISTEN >/dev/null 2>&1 || /usr/sbin/lsof -nP -tiUDP:\(Config.bedrockPort) >/dev/null 2>&1; }
        while in_use; do echo blocked > state; sleep 2; done
        echo running > state
        rm -f console; mkfifo -m 600 console; exec 3<>console
        # Stops idle sleep while the server runs. Closing the lid still sleeps the Mac.
        /usr/bin/caffeinate -i -w $$ &
        exec "../runtime/Contents/Home/bin/java" -Xms\(gb > 8 ? 2048 : 1024)M -Xmx\(gb > 8 ? 2048 : 1536)M -jar paper.jar --nogui <&3

        """, "run.sh", keep: false)
        let plist: [String: Any] = [
            "Label": Config.label, "ProgramArguments": ["/bin/bash", s.appendingPathComponent("run.sh").path],
            "RunAtLoad": true, "KeepAlive": true, "ProcessType": "Interactive", "ExitTimeOut": 60,
            "StandardOutPath": "/dev/null", "StandardErrorPath": Config.home.appendingPathComponent("service.log").path,
        ]
        try FileManager.default.createDirectory(at: Config.agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Off until the person switches it on.
        run("/bin/launchctl", "disable", "\(Config.domain)/\(Config.label)")
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: Config.agent)
    }
}
