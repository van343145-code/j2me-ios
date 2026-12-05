import Foundation
import Combine
import AVFoundation

/// Keeps TCP sockets and Rust headless sessions alive in background / lock screen
/// via a silent mix-with-others AVAudioPlayer loop (UIBackgroundModes = audio).
final class BackgroundKeeper: ObservableObject {
    @Published var isActive: Bool = false
    private var player: AVAudioPlayer?

    func setEnabled(_ enabled: Bool) {
        if enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard !isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            if let url = Bundle.main.url(forResource: "silent-keepalive", withExtension: "wav", subdirectory: "nso_assets") {
                let p = try AVAudioPlayer(contentsOf: url)
                p.numberOfLoops = -1
                p.volume = 0.0
                p.prepareToPlay()
                p.play()
                self.player = p
                self.isActive = true
            }
        } catch {
            self.isActive = false
        }
    }

    func stop() {
        player?.stop()
        player = nil
        isActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
