import AppKit
import Foundation

enum AlertTone {
    case warning      // Approaching end of phase (soft chime)
    case phaseChange  // Transition to next subphase (crisp pop)
    case enterRoom    // Guest/reviewer enter cue (bright ping)
    case roomSwitch   // Urgent room change / exit / hard deadline (clear glass chime)
    case overtime     // Exceeded hard deadline (deep alert)
}

final class SoundManager {
    static let shared = SoundManager()

    var isMuted: Bool = false

    private init() {}

    func play(_ tone: AlertTone) {
        guard !isMuted else { return }
        let name: NSSound.Name
        let volume: Float

        switch tone {
        case .warning:
            name = NSSound.Name("Tink")
            volume = 0.6
        case .phaseChange:
            name = NSSound.Name("Pop")
            volume = 0.65
        case .enterRoom:
            name = NSSound.Name("Ping")
            volume = 0.72
        case .roomSwitch:
            name = NSSound.Name("Glass")
            volume = 0.8
        case .overtime:
            name = NSSound.Name("Submarine")
            volume = 0.85
        }

        if let sound = NSSound(named: name) {
            sound.volume = volume
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}
