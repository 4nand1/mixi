import SwiftUI

let mongolian = Locale.preferredLanguages.first?.hasPrefix("mn") == true
func text(_ mn: String, _ en: String) -> String { mongolian ? mn : en }

final class Mixer: ObservableObject {
    @Published var apps: [AudioApp] = []
    @Published var volumes: [String: Float] = [:]
    @Published var muted: Set<String> = []
    @Published var error: String?
    private var taps: [String: AppTap] = [:]
    private var output = defaultOutputUID()

    /// Sample rows for the README screenshot; touches no audio.
    init(sample: [AudioApp]) {
        apps = sample
        volumes = [sample.first?.name ?? "": 0.3]
    }

    init() {
        refresh()
        // ponytail: 1s polling covers new processes and device switches; use property listeners if the lag shows.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
    }

    func refresh() {
        let current = defaultOutputUID()
        if current != output { output = current; taps = [:] }
        let all = audioApps()
        apps = all.filter { $0.playing || volumes[$0.name] != nil || muted.contains($0.name) }
        for name in taps.keys where !apps.contains(where: { $0.name == name }) { taps[name] = nil }
        apps.forEach(apply)
    }

    /// An app at 100% and not muted is left alone: no tap, original playback.
    func apply(_ app: AudioApp) {
        let gain = muted.contains(app.name) ? 0 : volumes[app.name] ?? 1
        guard gain < 1, let output else { taps[app.name] = nil; return }
        if let tap = taps[app.name], tap.processes == app.processes {
            tap.gain.pointee = gain
            return
        }
        taps[app.name] = nil
        do {
            taps[app.name] = try AppTap(processes: app.processes, output: output, gain: gain)
            error = nil
        } catch let failure as AudioError {
            error = "\(app.name): \(failure.step) (\(failure.status))"
        } catch {}
    }
}

struct Panel: View {
    @ObservedObject var mixer: Mixer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mixer.apps.isEmpty {
                Text(text("Дуу гаргаж буй app алга", "No app is playing audio")).foregroundStyle(.secondary)
            }
            ForEach(mixer.apps, id: \.name) { app in row(app) }
            if let error = mixer.error { Text(error).font(.caption).foregroundStyle(.red) }
            Divider()
            Button(text("Гарах", "Quit")) { NSApp.terminate(nil) }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func row(_ app: AudioApp) -> some View {
        let isMuted = mixer.muted.contains(app.name)
        let volume = Binding<Float>(
            get: { mixer.volumes[app.name] ?? 1 },
            set: { mixer.volumes[app.name] = $0 < 1 ? $0 : nil; mixer.apply(app) })
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(app.name).lineLimit(1)
                Spacer()
                Text("\(Int((volume.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    if isMuted { mixer.muted.remove(app.name) } else { mixer.muted.insert(app.name) }
                    mixer.apply(app)
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(text("Дууг хаах", "Mute"))
                Slider(value: volume, in: 0 ... 1).disabled(isMuted)
                    .accessibilityLabel(app.name)
            }
        }
    }
}

struct MixiApp: App {
    @StateObject private var mixer = Mixer()

    var body: some Scene {
        MenuBarExtra("Mixi", systemImage: "speaker.wave.2") { Panel(mixer: mixer) }
            .menuBarExtraStyle(.window)
    }
}

/// Renders the panel to a PNG without ever putting a window on screen.
@MainActor func snapshot(to path: String) {
    _ = NSApplication.shared
    NSApp.appearance = NSAppearance(named: .aqua)
    let sample = ["Google Chrome", "Music", "Zoom"].map { AudioApp(name: $0, processes: [], playing: true) }
    let view = NSHostingView(rootView: Panel(mixer: Mixer(sample: sample)).background(Color(nsColor: .windowBackgroundColor)))
    view.frame.size = view.fittingSize
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: image)
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
