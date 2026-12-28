import SwiftUI
import AppKit

struct SetupView: View {
    @ObservedObject var server: Server
    @State private var agreed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set up a Minecraft server").font(.title2.bold())
                Text("Friends can join from an iPhone, iPad, Android phone or Windows PC, anywhere.").foregroundStyle(.secondary)
            }
            if server.installing || !server.steps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Installer.Step.allCases, id: \.self) { s in
                        HStack(spacing: 8) {
                            if server.steps.contains(s) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 16) }
                            else if server.installing { ProgressView().controlSize(.small).frame(width: 16) }
                            else { Image(systemName: "circle").foregroundStyle(.secondary).frame(width: 16) }
                            Text(s.rawValue)
                        }
                    }
                }
            }
            if let e = server.installError { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            if !server.installing {
                HStack(spacing: 4) {
                    Toggle("I've read and agree to the", isOn: $agreed).toggleStyle(.checkbox)
                    Link("Minecraft EULA", destination: URL(string: "https://aka.ms/MinecraftEULA")!)
                }
                HStack {
                    Text("Downloads about 200 MB").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(server.installError == nil ? "Set Up" : "Try Again") { server.install() }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!agreed)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct AddressRow: View {
    let title: String, address: String
    @State private var copied = false
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(address).font(.body.monospaced()).textSelection(.enabled)
            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(address, forType: .string)
                copied = true; Task { try? await Task.sleep(for: .seconds(2)); copied = false }
            } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 16) }
                .buttonStyle(.borderless).help("Copy").accessibilityLabel("Copy \(title) address")
        }
    }
}

/// The whole app day to day: one toggle.
struct MainView: View {
    @ObservedObject var server: Server
    var color: Color {
        switch server.status { case .on: return .green; case .off: return .secondary; case .failed: return .red; default: return .orange }
    }
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Worldswitch").font(.headline)
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(server.status.text).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Server", isOn: Binding(get: { server.wanted }, set: { server.set($0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.large).disabled(server.status == .stopping)
        }
        .padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 8).frame(width: 300)
    }
}

/// Opened from the menu bar: the address to share and who may join.
struct PlayersView: View {
    @ObservedObject var server: Server
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("How to join").font(.headline)
                Text("In Minecraft, open Play → Servers → Add Server and enter:").font(.callout).foregroundStyle(.secondary)
                if let a = server.local { AddressRow(title: "On your Wi-Fi", address: a) }
                else { Label("This Mac isn't connected to a network.", systemImage: "wifi.slash").foregroundStyle(.orange) }
                if let t = server.tailscale { AddressRow(title: "From another home Wi-Fi", address: t) }
                else { HStack { Text("From another home Wi-Fi"); Spacer(); Link("Get Tailscale", destination: URL(string: "https://tailscale.com/download")!) } }
                AddressRow(title: "Port", address: String(Config.bedrockPort))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Players").font(.headline)
                ForEach(server.requests) { p in
                    HStack {
                        Label("\(p.display) wants to join", systemImage: "hand.raised.fill")
                        Spacer()
                        Button("Ignore") { server.dismiss(p) }
                        Button("Allow") { server.allow(p) }.buttonStyle(.borderedProminent)
                    }
                }
                ForEach(server.players) { p in
                    HStack {
                        Text(p.display); Spacer()
                        Button { server.remove(p) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Remove").accessibilityLabel("Remove \(p.display)")
                    }
                }
                HStack(spacing: 8) {
                    TextField("Minecraft player name", text: $name).textFieldStyle(.plain).onSubmit(add)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                    Button("Add", action: add).controlSize(.large).disabled(name.isEmpty || server.adding)
                }
                .padding(.top, 4)
                if let m = server.message { Text(m).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(width: 380)
    }
    func add() { server.add(name); name = "" }
}

struct RootView: View {
    @ObservedObject var server: Server
    var body: some View {
        if server.installed { MainView(server: server) }
        else { SetupView(server: server).padding(.horizontal, 24).padding(.bottom, 20).padding(.top, 8).frame(width: 380) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct WorldswitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var server = Server()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("Worldswitch", id: "main") { RootView(server: server) }
            .windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
            .commands { CommandMenu("Server") {
                Button("Players and Joining…") { openWindow(id: "players") }.keyboardShortcut("p").disabled(!server.installed)
                Divider()
                Button("Show Server Files") { NSWorkspace.shared.open(Config.home) }
                Button("Show Server Log") { NSWorkspace.shared.open(Config.log) }
            } }
        Window("Players and Joining", id: "players") { PlayersView(server: server) }
            .windowResizability(.contentSize)
    }
}
