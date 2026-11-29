import XCTest
import AVFoundation
@testable import AudioCap

final class AudioMetadataWriterTests: TemporaryDirectoryTestCase {
    func testExportWithAlbumAndTrackTagsPreservesDurationAndWritesTags() async throws {
        let frames = 10_000
        let caf = url("src.caf")
        try Synth.writeCAF(Synth.buffer(frames: frames), to: caf)
        let tags = AudioTags(album: "Late Night Mix", trackNumber: 7)

        for format in RecordingSettings.OutputFormat.allCases {
            let out = url("tagged-\(format.rawValue).\(format.fileExtension)")
            let result = try AudioExporter.export(from: caf, to: out, format: format,
                                                  expectedFrames: AVAudioFramePosition(frames), tags: tags)
            XCTAssertEqual(result.frameCount, AVAudioFramePosition(frames), "\(format)")

            switch format {
            case .alac, .aac:
                let asset = AVURLAsset(url: out)
                let metadata = try await asset.load(.metadata)
                let albumItem = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierAlbumName).first
                    ?? AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .iTunesMetadataAlbum).first
                let albumValue = try await albumItem?.load(.stringValue)
                XCTAssertEqual(albumValue, "Late Night Mix", "\(format)")

                let trackItem = metadata.first { $0.identifier == .iTunesMetadataTrackNumber }
                let trackData = try await trackItem?.load(.dataValue)
                XCTAssertNotNil(trackData, "\(format)")
                if let trackData, trackData.count >= 4 {
                    let trackNumber = (UInt16(trackData[2]) << 8) | UInt16(trackData[3])
                    XCTAssertEqual(Int(trackNumber), 7, "\(format)")
                }

            case .flac:
                let data = try Data(contentsOf: out)
                XCTAssertNotNil(data.range(of: Data("ALBUM=Late Night Mix".utf8)))
                XCTAssertNotNil(data.range(of: Data("TRACKNUMBER=7".utf8)))
                XCTAssertEqual(try AVAudioFile(forReading: out).length, AVAudioFramePosition(frames))

            case .wav:
                let data = try Data(contentsOf: out)
                XCTAssertNotNil(data.range(of: Data("LIST".utf8)))
                XCTAssertNotNil(data.range(of: Data("IPRD".utf8)))
                XCTAssertNotNil(data.range(of: Data("Late Night Mix".utf8)))
                XCTAssertNotNil(data.range(of: Data("ITRK".utf8)))
                XCTAssertEqual(AudioFileInspector.pcmPayloadFrames(of: out), Int64(frames))
            }
        }
    }
}
