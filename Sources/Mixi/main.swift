import CoreAudio
import Foundation

func selftest() {
    func run(_ input: [Float], _ inCh: Int, _ outCh: Int, first: Int = 0, gain: Float) -> [Float] {
        var output = [Float](repeating: 9, count: input.count / inCh * outCh)
        input.withUnsafeBufferPointer { i in
            output.withUnsafeMutableBufferPointer { o in
                mix(i, inChannels: inCh, into: o, outChannels: outCh, firstChannel: first, gain: gain)
            }
        }
        return output
    }
    func expect(_ got: [Float], _ want: [Float], _ name: String) {
        guard got == want else { print("FAIL \(name): \(got) != \(want)"); exit(1) }
        print("PASS \(name)")
    }
    expect(run([1, -1, 0.5, 0.25], 2, 2, gain: 0.5), [0.5, -0.5, 0.25, 0.125], "gain")
    expect(run([1, -1], 2, 2, gain: 0), [0, -0, ], "zero gain is silent")
    expect(run([0.5, 0.25], 1, 2, gain: 1), [0.5, 0.5, 0.25, 0.25], "mono to stereo")
    expect(run([1, -1], 2, 4, gain: 1), [1, -1, 0, 0], "extra channels silent")
    expect(run([1, -1], 2, 1, first: 1, gain: 1), [-1], "non-interleaved right channel")
    let helper = "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/h"
    guard outermostApp(helper) == "Google Chrome", outermostApp("/usr/bin/afplay") == nil
    else { print("FAIL app name"); exit(1) }
    print("PASS app name")
    guard appBundle(helper) == "/Applications/Google Chrome.app", appBundle("/usr/bin/afplay") == nil
    else { print("FAIL app bundle"); exit(1) }
    print("PASS app bundle")
    guard displayName("Safari Graphics and Media") == "Safari", displayName("Music") == "Music"
    else { print("FAIL helper name"); exit(1) }
    print("PASS helper name")

    var app = AudioApp(name: "Player", processes: [1, 2], playing: true), tries = 0
    let mixer = Mixer(sample: [app], output: "none")
    mixer.makeTap = { _, _, _ in tries += 1; throw AudioError(step: "create tap", status: -1) }
    for _ in 0 ..< 3 { mixer.apply(app) }
    guard tries == 1, mixer.error != nil else { print("FAIL a failed tap is tried once: \(tries)"); exit(1) }
    print("PASS a failed tap is not tried every second")
    app.processes = [1, 2, 3]
    mixer.apply(app)
    guard tries == 2 else { print("FAIL new process retries: \(tries)"); exit(1) }
    mixer.change(app)
    guard tries == 3 else { print("FAIL slider retries: \(tries)"); exit(1) }
    print("PASS a new process or the slider tries again")
}

let arguments = CommandLine.arguments
if arguments.contains("--selftest") {
    selftest()
} else if arguments.contains("--list") {
    let apps = audioApps()
    for app in apps { print("\(app.playing ? "▶" : " ") \(app.name)  (\(app.processes.count))") }
    print("\(apps.count) apps, output: \(defaultOutputUID() ?? "none")")
} else if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
    MainActor.assumeIsolated { snapshot(to: arguments[flag + 1]) }
} else if let flag = arguments.firstIndex(of: "--probe"), arguments.count > flag + 1 {
    // End-to-end check: tap one playing app at 50% for two seconds. Needs audio capture permission.
    guard let app = audioApps().first(where: { $0.name == arguments[flag + 1] }), let output = defaultOutputUID()
    else { print("app or output not found"); exit(1) }
    do {
        let tap = try AppTap(processes: app.processes, output: output, gain: 0.5)
        Thread.sleep(forTimeInterval: 2)
        let peak = tap.inputPeak.pointee
        print(peak > 0 ? "PASS captured, input peak \(peak)" : "FAIL captured silence (permission?)")
        withExtendedLifetime(tap) {}
    } catch { print("FAIL \(error)"); exit(1) }
} else {
    MixiApp.main()
}
