import CoreAudio
import ServiceManagement
import SwiftUI

let mongolian = Locale.preferredLanguages.first?.hasPrefix("mn") == true
func text(_ mn: String, _ en: String) -> String { mongolian ? mn : en }

final class Mixer: ObservableObject {
    @Published var apps: [AudioApp] = []
    @Published var volumes: [String: Float] = [:] { didSet { save() } }
    @Published var muted: Set<String> = [] { didSet { save() } }
    @Published var error: String?
    private var taps: [String: AppTap] = [:]
    private var output = defaultOutputUID()
    private var silentSeconds: [String: Int] = [:]
    /// Apps left alone after hearing nothing from them. Their saved volume stays; moving the slider retries.
    private var deaf: Set<String> = []
    /// The processes a tap could not be made for. Trying the same ones every second would only keep creating audio devices.
    private var failed: [String: [AudioObjectID]] = [:]
    /// Replaced by the self-test, which must not touch audio.
    var makeTap: ([AudioObjectID], String, Float) throws -> AppTap = { try AppTap(processes: $0, output: $1, gain: $2) }
    /// Set once any tap has heard sound, which proves the capture permission is granted.
    private var captureWorks = false
    private var persists = false

    /// Sample rows for the README screenshot; touches no audio.
    init(sample: [AudioApp], output: String? = nil) {
        if let output { self.output = output }
        apps = sample
        volumes = [sample.first?.name ?? "": 0.3]
    }

    init() {
        volumes = (UserDefaults.standard.dictionary(forKey: "volumes") as? [String: Double] ?? [:]).mapValues { Float($0) }
        muted = Set(UserDefaults.standard.stringArray(forKey: "muted") ?? [])
        persists = true
        refresh()
        // ponytail: 1s polling covers new processes and device switches; use property listeners if the lag shows.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func save() {
        guard persists else { return }
        UserDefaults.standard.set(volumes.mapValues { Double($0) }, forKey: "volumes")
        UserDefaults.standard.set(Array(muted), forKey: "muted")
    }

    /// Without the permission a tap mutes the app and hears nothing, so back off instead of leaving it silent.
    private func releaseDeafTaps() {
        for app in apps {
            guard !captureWorks, app.playing, !muted.contains(app.name), let tap = taps[app.name] else { continue }
            if tap.inputPeak.pointee > 0 { captureWorks = true; continue }
            silentSeconds[app.name, default: 0] += 1
            if silentSeconds[app.name]! >= 5 {
                silentSeconds[app.name] = 0
                deaf.insert(app.name)
                taps[app.name] = nil
                error = text("Дууг барьж чадсангүй. System Settings → Privacy & Security дотор Mixi-д аудио зөвшөөрөл өгнө үү.",
                             "No audio captured. Allow Mixi in System Settings → Privacy & Security (audio recording).")
            }
        }
    }

    func refresh() {
        let current = defaultOutputUID()
        if current != output {
            output = current
            taps = [:]
            failed = [:]
        }
        let all = audioApps()
        let shown = all.filter { $0.playing || volumes[$0.name] != nil || muted.contains($0.name) }
        // Publishing redraws the panel, so only when something changed.
        if shown != apps { apps = shown }
        for name in taps.keys where !apps.contains(where: { $0.name == name }) { taps[name] = nil }
        releaseDeafTaps()
        apps.forEach(apply)
    }

    /// The user touched this app's controls, so try again.
    func change(_ app: AudioApp) {
        deaf.remove(app.name)
        failed[app.name] = nil
        error = nil
        apply(app)
    }

    /// An app at 100% and not muted is left alone: no tap, original playback.
    func apply(_ app: AudioApp) {
        let gain = muted.contains(app.name) ? 0 : volumes[app.name] ?? 1
        guard gain < 1, !deaf.contains(app.name), let output else { taps[app.name] = nil; return }
        if let tap = taps[app.name], tap.processes == app.processes {
            tap.gain.pointee = gain
            return
        }
        taps[app.name] = nil
        guard failed[app.name] != app.processes else { return }
        do {
            taps[app.name] = try makeTap(app.processes, output, gain)
            if failed.removeValue(forKey: app.name) != nil { error = nil }
        } catch let failure as AudioError {
            failed[app.name] = app.processes
            error = "\(app.name): \(failure.step) (\(failure.status))"
        } catch {}
    }
}

struct Panel: View {
    @ObservedObject var mixer: Mixer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mixer.apps.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "speaker.slash").font(.title2)
                    Text(text("Дуу гаргаж буй app алга", "No app is playing audio"))
                    Text(text("Хөгжим эсвэл видео асаахад энд гарна", "Start music or a video and it shows up here")).font(.caption)
                }
                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            ForEach(mixer.apps, id: \.name) { app in row(app) }
            if let error = mixer.error {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Toggle(text("Mac асахад нээх", "Open at login"), isOn: openAtLogin).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Button(text("Гарах", "Quit")) { NSApp.terminate(nil) }.buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var openAtLogin: Binding<Bool> {
        Binding(get: { SMAppService.mainApp.status == .enabled },
                set: { on in try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() })
    }

    private func icon(_ app: AudioApp) -> NSImage {
        app.path.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSWorkspace.shared.icon(for: .application)
    }

    private func row(_ app: AudioApp) -> some View {
        let isMuted = mixer.muted.contains(app.name)
        let volume = Binding<Float>(
            get: { mixer.volumes[app.name] ?? 1 },
            set: { mixer.volumes[app.name] = $0 < 1 ? $0 : nil; mixer.change(app) })
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(nsImage: icon(app)).resizable().frame(width: 18, height: 18)
                Text(app.name).lineLimit(1)
                Spacer()
                Button("\(Int((volume.wrappedValue * 100).rounded()))%") { volume.wrappedValue = 1 }
                    .buttonStyle(.borderless).monospacedDigit().foregroundStyle(.secondary)
                    .help(text("100% болгох", "Reset to 100%"))
            }
            HStack {
                Button {
                    if isMuted { mixer.muted.remove(app.name) } else { mixer.muted.insert(app.name) }
                    mixer.change(app)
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
    let sample = [("Google Chrome", "/Applications/Google Chrome.app"), ("Music", "/System/Applications/Music.app"),
                  ("Podcasts", "/System/Applications/Podcasts.app")].map { AudioApp(name: $0.0, path: $0.1, processes: [], playing: true) }
    let view = NSHostingView(rootView: Panel(mixer: Mixer(sample: sample)).background(Color(nsColor: .windowBackgroundColor)))
    view.frame.size = view.fittingSize
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: image)
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
