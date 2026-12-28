import Foundation
import CryptoKit

/// Paths and settings. The WORLDSWITCH_* variables let a test run use its own folder and ports.
enum Config {
    static let env = ProcessInfo.processInfo.environment
    static let home = URL(fileURLWithPath: env["WORLDSWITCH_HOME"] ?? NSHomeDirectory() + "/Library/Application Support/Worldswitch")
    static let label = env["WORLDSWITCH_LABEL"] ?? "app.worldswitch.server"
    static let javaPort = Int(env["WORLDSWITCH_JAVA_PORT"] ?? "") ?? 25565
    static let bedrockPort = Int(env["WORLDSWITCH_BEDROCK_PORT"] ?? "") ?? 19132
    static let server = home.appendingPathComponent("server")
    static let runtime = home.appendingPathComponent("runtime")
    static let marker = home.appendingPathComponent("installed.json")
    static let console = server.appendingPathComponent("console")
    static let log = server.appendingPathComponent("logs/latest.log")
    static let whitelist = server.appendingPathComponent("whitelist.json")
    static let agent = URL(fileURLWithPath: NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist")
    static let domain = "gui/\(getuid())"
    static var isInstalled: Bool { FileManager.default.fileExists(atPath: marker.path) }
}

struct Problem: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

@discardableResult
func run(_ tool: String, _ args: String...) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return -1 }
    p.waitUntilExit()
    return p.terminationStatus
}

func sha256(of file: URL) throws -> String {
    let h = try FileHandle(forReadingFrom: file)
    defer { try? h.close() }
    var hash = SHA256()
    while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { hash.update(data: d) }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
}

func isListening(_ port: Int) -> Bool {
    let s = socket(AF_INET, SOCK_STREAM, 0)
    guard s >= 0 else { return false }
    defer { close(s) }
    var a = sockaddr_in()
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = UInt16(port).bigEndian
    a.sin_addr.s_addr = inet_addr("127.0.0.1")
    return withUnsafePointer(to: &a) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
    }
}

/// This Mac's local network address, and its Tailscale address (100.64.0.0/10) if it has one.
func addresses() -> (local: String?, tailscale: String?) {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return (nil, nil) }
    defer { freeifaddrs(list) }
    var local: String?, tail: String?
    var next = list
    while let i = next?.pointee {
        next = i.ifa_next
        guard let sa = i.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
        let ip = String(cString: host), name = String(cString: i.ifa_name)
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { continue }
        if name.hasPrefix("utun"), parts[0] == 100, (64...127).contains(parts[1]) { tail = ip }
        if name.hasPrefix("en"), parts[0] != 169, local == nil { local = ip }
    }
    return (local, tail)
}
