import AVFoundation
import Foundation

/// Short bundled peak cues. Missing files are a silent no-op — overlays must not block on audio.
enum HuntPeakAudio {
    private static var activePlayer: AVAudioPlayer?

    static func resourceURL(named name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "caf")
    }

    /// Silent no-op if missing. Uses `.ambient` so the hardware silent switch mutes playback.
    static func play(resourceName: String) {
        guard let url = resourceURL(named: resourceName) else { return }
        // TODO: if in-app mute lands later, gate here.
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, options: [])
            try session.setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            activePlayer = player
            player.play()
        } catch {
            activePlayer = nil
        }
    }
}