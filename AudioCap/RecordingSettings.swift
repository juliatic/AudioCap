import Foundation
import Observation
import UniformTypeIdentifiers

/// Global recording settings persisted via UserDefaults.
@Observable
final class RecordingSettings {
    static let shared = RecordingSettings()

    /// The format a take is exported to when recording stops. Capture always goes to a CAF intermediate first.
    enum OutputFormat: String, CaseIterable, Hashable, Sendable {
        /// Float32 WAV: the captured samples, unchanged ("raw").
        case wav
        /// FLAC, 24-bit.
        case flac
        /// Apple Lossless (ALAC, 24-bit) in an M4A container.
        case alac
        /// AAC 256 kbps in an M4A container. Lossy. The raw value keeps the setting stored by older versions.
        case aac = "m4a"

        var displayName: String {
            switch self {
            case .wav: String(localized: "WAV (Float32, raw)")
            case .flac: String(localized: "FLAC (24-bit)")
            case .alac: String(localized: "ALAC (24-bit)")
            case .aac: String(localized: "AAC 256 kbps (lossy)")
            }
        }

        var isLossy: Bool { self == .aac }

        var fileExtension: String {
            switch self {
            case .wav: "wav"
            case .flac: "flac"
            case .alac, .aac: "m4a"
            }
        }

        var utType: UTType {
            switch self {
            case .wav: .wav
            case .alac, .aac: .mpeg4Audio
            case .flac:
                // Some macOS versions do not provide UTType.flac; construct from extension and fallback
                UTType(filenameExtension: "flac") ?? .audio
            }
        }
    }

    // UserDefaults keys
    private let kAutoSplitEnabled = "AC_AutoSplitEnabled"
    private let kSilenceThresholdDb = "AC_SilenceThresholdDb"
    private let kMinSilenceDuration = "AC_MinSilenceDurationSec"
    private let kOutputFormat = "AC_OutputFormat"
    private let kDefaultsInitializedV1 = "AC_DefaultsInitializedV1"
    private let kAlbumName = "AC_AlbumName"
    private let kNextTrackNumber = "AC_NextTrackNumber"

    /// Toggle: auto-split on silence.
    var autoSplitOnSilence: Bool {
        didSet { UserDefaults.standard.set(autoSplitOnSilence, forKey: kAutoSplitEnabled) }
    }

    /// Threshold in dBFS below which audio is considered silent. Example: -40 dBFS.
    var silenceThresholdDb: Double {
        didSet { UserDefaults.standard.set(silenceThresholdDb, forKey: kSilenceThresholdDb) }
    }

    /// Minimum continuous silence duration (seconds) before triggering a split.
    var minSilenceDuration: Double {
        didSet { UserDefaults.standard.set(minSilenceDuration, forKey: kMinSilenceDuration) }
    }

    /// Output format for recorded files.
    var outputFormat: OutputFormat {
        didSet { UserDefaults.standard.set(outputFormat.rawValue, forKey: kOutputFormat) }
    }

    /// Optional album tag applied to exported takes; when non-empty, each take also gets `nextTrackNumber`.
    var albumName: String {
        didSet { UserDefaults.standard.set(albumName, forKey: kAlbumName) }
    }

    /// Track number assigned to the next exported take when `albumName` is set.
    var nextTrackNumber: Int {
        didSet {
            let clamped = max(1, min(999, nextTrackNumber))
            if nextTrackNumber != clamped { nextTrackNumber = clamped }
            UserDefaults.standard.set(clamped, forKey: kNextTrackNumber)
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        self.autoSplitOnSilence = defaults.object(forKey: kAutoSplitEnabled) as? Bool ?? false
        self.silenceThresholdDb = defaults.object(forKey: kSilenceThresholdDb) as? Double ?? -40.0
        self.minSilenceDuration = defaults.object(forKey: kMinSilenceDuration) as? Double ?? 2.0
        if let raw = defaults.string(forKey: kOutputFormat), let fmt = OutputFormat(rawValue: raw) {
            self.outputFormat = fmt
        } else {
            self.outputFormat = .wav
        }
        self.albumName = defaults.string(forKey: kAlbumName) ?? ""
        let storedTrack = defaults.integer(forKey: kNextTrackNumber)
        self.nextTrackNumber = storedTrack > 0 ? min(999, storedTrack) : 1

        // One-time baseline defaults reset for this version
        if defaults.bool(forKey: kDefaultsInitializedV1) == false {
            self.autoSplitOnSilence = false
            self.outputFormat = .wav
            defaults.set(true, forKey: kDefaultsInitializedV1)
            defaults.set(self.autoSplitOnSilence, forKey: kAutoSplitEnabled)
            defaults.set(self.outputFormat.rawValue, forKey: kOutputFormat)
        }
    }
}