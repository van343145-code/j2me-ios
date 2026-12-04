//
//  DecadeBackgroundKeeper.swift
//  J2MEEmulator
//
//  Pure audio background keepalive matching J2ME NST (`J2me.iOS.Platform.BackgroundAudio`):
//  - Uses AVAudioPlayer looping `background-loop.wav` (352,844 bytes) with numberOfLoops = -1, volume = 0.0
//  - Single AVAudioSession category `.playback` with `[.mixWithOthers]`
//  - Repeating monitor timer (5.0s, .common RunLoop) to auto-recover if stopped/interrupted
//  - UIApplication.beginBackgroundTask / endBackgroundTask on background transitions
//  - UIApplication.shared.isIdleTimerDisabled controlled with keepalive/active play state
//  - Zero location keepalive, zero HTTP keepalive polling, zero notifications, zero PiP/RAM timers
//

import UIKit
import AVFoundation

final class DecadeBackgroundKeeper: NSObject, AVAudioPlayerDelegate {
    static let shared = DecadeBackgroundKeeper()

    /// Defaults to TRUE on fresh install & remembers user choice across launches.
    private static let stickyOffKey = "jarno1_treo_247_v7_off"

    private var player: AVAudioPlayer?
    private var monitorTimer: Timer?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var bgTaskTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    private var wanted = false
    private var interrupted = false
    private var interruptedAt: Date?
    private var isInBackground = false

    private(set) var status: String = "stopped"
    private(set) var lastAudioError: String = ""

    var isRunning: Bool {
        return wanted && player?.isPlaying == true
    }

    var isAudioPlaying: Bool {
        return player?.isPlaying == true
    }

    var isFullyActive: Bool {
        return isAudioPlaying
    }

    private var hasActiveGame: Bool {
        guard let vc = GameViewController.currentActiveGameVC else { return false }
        return !vc.isShuttingDown
    }

    var isTreoActive: Bool {
        get { !UserDefaults.standard.bool(forKey: Self.stickyOffKey) }
        set { setTreoActive(newValue) }
    }

    private override init() {
        super.init()
        observe()
    }

    deinit {
        let nc = NotificationCenter.default
        for token in observers {
            nc.removeObserver(token)
        }
        observers.removeAll()
    }

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    // MARK: - Observers

    private func observe() {
        let nc = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        observers.append(nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let self = self else { return }
            guard let userInfo = notification.userInfo,
                  let typeVal = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }

            switch type {
            case .began:
                self.interrupted = true
                self.interruptedAt = Date()
                self.status = "interrupted"
                if self.isInBackground {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                        guard let self = self, self.wanted, self.isInBackground, self.player?.isPlaying != true else { return }
                        self.interrupted = false
                        self.interruptedAt = nil
                        self.ensurePlaying()
                    }
                }
            case .ended:
                self.interrupted = false
                self.interruptedAt = nil
                if self.wanted {
                    self.ensurePlaying()
                }
            @unknown default:
                break
            }
        })

        observers.append(nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.wanted, !self.interrupted else { return }
            if self.player?.isPlaying != true {
                self.ensurePlaying()
            }
        })

        observers.append(nc.addObserver(
            forName: AVAudioSession.mediaServicesWereLostNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.status = "error"
            self.player?.stop()
            self.player = nil
        })

        observers.append(nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.player = nil
            self.interrupted = false
            if self.wanted {
                self.ensurePlaying()
            }
        })

        observers.append(nc.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDidEnterBackground()
        })

        observers.append(nc.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.foreground()
        })
    }

    // MARK: - Public Lifecycle (1:1 BackgroundAudio)

    func setTreoActive(_ active: Bool) {
        UserDefaults.standard.set(!active, forKey: Self.stickyOffKey)
        UserDefaults.standard.synchronize()
        onMain { [weak self] in
            guard let self = self else { return }
            if active {
                if self.hasActiveGame {
                    self.start()
                    UIApplication.shared.isIdleTimerDisabled = true
                }
            } else {
                self.stop()
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
    }

    func start() {
        onMain { [weak self] in
            guard let self = self else { return }
            self.wanted = true
            self.interrupted = false
            UIApplication.shared.isIdleTimerDisabled = true
            if self.monitorTimer == nil {
                let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
                    guard let self = self, self.wanted else { return }
                    if self.interrupted {
                        if let at = self.interruptedAt, Date().timeIntervalSince(at) >= 3.0 {
                            self.interrupted = false
                            self.interruptedAt = nil
                        }
                    }
                    if !self.interrupted && self.player?.isPlaying != true {
                        self.ensurePlaying()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                self.monitorTimer = timer
            }
            self.ensurePlaying()
        }
    }

    func stop() {
        onMain { [weak self] in
            guard let self = self else { return }
            self.wanted = false
            self.interrupted = false
            self.monitorTimer?.invalidate()
            self.monitorTimer = nil
            self.endBackgroundTask()
            self.player?.stop()
            self.player = nil
            self.status = "stopped"
            self.lastAudioError = ""
            UIApplication.shared.isIdleTimerDisabled = false
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    func foreground() {
        onMain { [weak self] in
            guard let self = self else { return }
            self.isInBackground = false
            self.endBackgroundTask()
            if !GameViewController.isOledSleepingActive {
                j2me_render_set_background(0)
            }
            if self.wanted || (self.isTreoActive && self.hasActiveGame) {
                self.wanted = true
                self.interrupted = false
                UIApplication.shared.isIdleTimerDisabled = true
                if self.player?.isPlaying != true {
                    self.ensurePlaying()
                }
            }
        }
    }

    // Convenience wrappers preserved for view controllers
    func startKeepalive() { start() }
    func stopKeepalive() { stop() }
    func onSceneDidBecomeActive() { foreground() }
    func onSceneWillEnterForeground() { foreground() }
    func onSceneWillResignActive() {
        onMain { [weak self] in
            guard let self = self else { return }
            if self.isTreoActive && self.hasActiveGame && (!self.wanted || !self.isAudioPlaying) {
                self.start()
            }
        }
    }
    func onSceneDidEnterBackground() { handleDidEnterBackground() }

    private func handleDidEnterBackground() {
        onMain { [weak self] in
            guard let self = self else { return }
            self.isInBackground = true
            self.beginBackgroundTaskHandoff()
            if !DecadePiPManager.shared.isPiPActiveOrStarting {
                j2me_render_set_background(1)
                j2me_input_wake_all()
            }
            if self.isTreoActive && self.hasActiveGame && !self.isAudioPlaying {
                self.wanted = true
                self.interrupted = false
                self.ensurePlaying()
            }
        }
    }

    private func beginBackgroundTaskHandoff() {
        endBackgroundTask()
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "jarNO1-BackgroundAudio") { [weak self] in
            guard let self = self else { return }
            self.endBackgroundTask()
            if self.wanted && !self.interrupted && self.player?.isPlaying != true {
                self.ensurePlaying()
            }
        }
        let timer = Timer(timeInterval: 15.0, repeats: false) { [weak self] _ in
            self?.endBackgroundTask()
        }
        RunLoop.main.add(timer, forMode: .common)
        bgTaskTimer = timer
    }

    private func endBackgroundTask() {
        bgTaskTimer?.invalidate()
        bgTaskTimer = nil
        if bgTaskID != .invalid {
            let tid = bgTaskID
            bgTaskID = .invalid
            UIApplication.shared.endBackgroundTask(tid)
        }
    }

    private func ensurePlaying() {
        guard wanted, !interrupted else { return }
        if let existing = player, existing.isPlaying {
            status = "playing"
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            let nsErr = error as NSError
            lastAudioError = "AVAudioPlayer: session error \(nsErr.code)"
            status = "error"
            return
        }

        if player == nil {
            guard let url = Bundle.main.url(forResource: "background-loop", withExtension: "wav") else {
                lastAudioError = "AVAudioPlayer: missing background-loop.wav"
                status = "error"
                return
            }
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.delegate = self
                p.numberOfLoops = -1
                // Non-zero gain (~-61 dBFS with background-loop.wav) stays inaudible while
                // keeping iOS 16-26 audiomxd/mediaserverd background assertion alive.
                p.volume = 0.05
                player = p
            } catch {
                let nsErr = error as NSError
                lastAudioError = "AVAudioPlayer: init error \(nsErr.code)"
                status = "error"
                return
            }
        }

        guard let activePlayer = player else { return }
        guard activePlayer.prepareToPlay(), activePlayer.play() else {
            lastAudioError = "AVAudioPlayer: play failed"
            status = "error"
            return
        }
        lastAudioError = ""
        status = "playing"
    }

    // Manual one-shot RAM cleanup (when user explicitly taps "Dọn Dẹp RAM")
    func performRamCleanup(completion: ((Double, Double) -> Void)? = nil) {
        let beforeMB = Double(jvm_bridge_get_used_ram_kb()) / 1024.0
        URLCache.shared.removeAllCachedResponses()
        GameViewController.purgeInactiveSlotFrames()
        DecadePiPManager.shared.purgeBuffers()
        DispatchQueue.global(qos: .utility).async {
            jvm_bridge_clean_ram()
            let afterMB = Double(jvm_bridge_get_used_ram_kb()) / 1024.0
            if let cb = completion {
                DispatchQueue.main.async {
                    cb(beforeMB, afterMB)
                }
            }
        }
    }

    // MARK: - AVAudioPlayerDelegate

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onMain { [weak self] in
            guard let self = self, self.wanted else { return }
            self.interrupted = false
            if !player.play() {
                self.ensurePlaying()
            }
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onMain { [weak self] in
            guard let self = self, self.wanted else { return }
            self.player = nil
            self.interrupted = false
            self.ensurePlaying()
        }
    }
}
