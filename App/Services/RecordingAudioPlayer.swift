import AVFoundation
import Combine
import Foundation

/// Plays a recording that has been imported into the iPhone store.
/// The player is owned by the detail view and stops when that view leaves
/// the screen, so audio never outlives the record it belongs to.
@MainActor
final class RecordingAudioPlayer: NSObject, ObservableObject {
    @Published private(set) var playingRecordingID: UUID?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var errorMessage: String?

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(recordingID: UUID, url: URL) {
        print("WristNotePlayer: toggle id=\(recordingID.uuidString) same=\(playingRecordingID == recordingID) playing=\(isPlaying)")
        if playingRecordingID == recordingID, let player {
            if player.isPlaying {
                player.pause()
                isPlaying = false
                stopTimer()
            } else {
                player.play()
                isPlaying = true
                startTimer()
            }
            return
        }

        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            let didStart = player.play()
            print("WristNotePlayer: start didStart=\(didStart) duration=\(player.duration)")
            guard didStart else {
                errorMessage = "无法播放这条录音。"
                return
            }
            self.player = player
            playingRecordingID = recordingID
            isPlaying = true
            currentTime = 0
            duration = player.duration
            errorMessage = nil
            startTimer()
        } catch {
            errorMessage = "无法播放这条录音：\(error.localizedDescription)"
        }
    }

    func stop() {
        stopTimer()
        player?.stop()
        player = nil
        isPlaying = false
        playingRecordingID = nil
        currentTime = 0
        duration = 0
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying, self.isPlaying {
                    print("WristNotePlayer: timer saw stopped at \(player.currentTime)")
                    self.isPlaying = false
                    self.stopTimer()
                }
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    fileprivate func didFinish() {
        print("WristNotePlayer: didFinish")
        isPlaying = false
        currentTime = 0
        stopTimer()
        player?.currentTime = 0
        player = nil
        playingRecordingID = nil
    }
}

extension RecordingAudioPlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.didFinish()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        print("WristNotePlayer: decode error \(error?.localizedDescription ?? "nil")")
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.currentTime = 0
            self?.errorMessage = "播放录音时出错：\(error?.localizedDescription ?? "未知错误")"
        }
    }
}
