import Foundation
import AVFoundation
import CoreMedia

/// Album and track-number tags written to exported audio files.
struct AudioTags: Equatable, Sendable {
    var album: String
    var trackNumber: Int
}

/// Writes `AudioTags` into exported `.m4a` (ALAC/AAC), `.flac`, and `.wav` files without re-encoding audio.
enum AudioMetadataWriter {
    static func write(_ tags: AudioTags, to url: URL, format: RecordingSettings.OutputFormat) throws {
        let trimmedAlbum = tags.album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAlbum.isEmpty, tags.trackNumber > 0 else { return }
        let normalized = AudioTags(album: trimmedAlbum, trackNumber: tags.trackNumber)

        switch format {
        case .alac, .aac:
            try writeMP4Tags(normalized, to: url)
        case .flac:
            try writeFLACVorbisComment(normalized, to: url)
        case .wav:
            try writeWAVInfoChunk(normalized, to: url)
        }
    }

    // MARK: - M4A (ALAC / AAC)

    private static func writeMP4Tags(_ tags: AudioTags, to url: URL) throws {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let tempURL = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let albumItem = AVMutableMetadataItem()
        albumItem.identifier = .iTunesMetadataAlbum
        albumItem.value = tags.album as NSString

        let trackItem = AVMutableMetadataItem()
        trackItem.identifier = .iTunesMetadataTrackNumber
        // MP4 `trkn` atom is 8 bytes: 2 reserved, 2 track number (BE), 2 total tracks (BE), 2 reserved.
        let track = UInt16(clamping: tags.trackNumber).bigEndian
        var trknBytes = [UInt8](repeating: 0, count: 8)
        withUnsafeBytes(of: track) {
            trknBytes[2] = $0[0]
            trknBytes[3] = $0[1]
        }
        trackItem.dataType = kCMMetadataBaseDataType_RawData as String
        trackItem.value = Data(trknBytes) as NSData

        session.outputURL = tempURL
        session.outputFileType = .m4a
        session.metadata = [albumItem, trackItem]

        let semaphore = DispatchSemaphore(value: 0)
        session.exportAsynchronously { semaphore.signal() }
        semaphore.wait()

        if let error = session.error { throw error }
        guard session.status == .completed else { throw CocoaError(.fileWriteUnknown) }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
    }

    // MARK: - FLAC (Vorbis Comment block)

    private static func writeFLACVorbisComment(_ tags: AudioTags, to url: URL) throws {
        var data = try Data(contentsOf: url)
        guard data.count >= 8, data.prefix(4) == Data("fLaC".utf8) else { return }

        var offset = 4
        var lastBlockHeaderOffset: Int?
        var insertOffset: Int?

        while offset + 4 <= data.count {
            let header = data[offset]
            let isLast = (header & 0x80) != 0
            let length = (Int(data[offset + 1]) << 16) | (Int(data[offset + 2]) << 8) | Int(data[offset + 3])
            let next = offset + 4 + length
            guard next <= data.count else { return }
            lastBlockHeaderOffset = offset
            if isLast {
                insertOffset = next
                break
            }
            offset = next
        }

        guard let headerOffset = lastBlockHeaderOffset, let bodyOffset = insertOffset else { return }

        var payload = Data()
        appendVorbisString("AudioCap", to: &payload)
        appendUInt32LE(2, to: &payload)
        appendVorbisString("ALBUM=\(tags.album)", to: &payload)
        appendVorbisString("TRACKNUMBER=\(tags.trackNumber)", to: &payload)

        guard payload.count <= 0xFF_FFFF else { return }
        var block = Data(capacity: 4 + payload.count)
        block.append(0x84) // last-metadata-block = 1, type = 4 (VORBIS_COMMENT)
        block.append(UInt8((payload.count >> 16) & 0xFF))
        block.append(UInt8((payload.count >> 8) & 0xFF))
        block.append(UInt8(payload.count & 0xFF))
        block.append(payload)

        data[headerOffset] &= 0x7F
        data.insert(contentsOf: block, at: bodyOffset)
        try data.write(to: url, options: .atomic)
    }

    private static func appendVorbisString(_ string: String, to data: inout Data) {
        let utf8 = Data(string.utf8)
        appendUInt32LE(UInt32(utf8.count), to: &data)
        data.append(utf8)
    }

    // MARK: - WAV (LIST / INFO chunk)

    private static func writeWAVInfoChunk(_ tags: AudioTags, to url: URL) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        guard let head = try handle.read(upToCount: 12),
              head.count == 12,
              String(decoding: head.prefix(4), as: UTF8.self) == "RIFF",
              String(decoding: head[8..<12], as: UTF8.self) == "WAVE" else { return }

        var infoSubchunks = Data()
        appendInfoSubchunk(id: "IPRD", value: tags.album, to: &infoSubchunks)
        appendInfoSubchunk(id: "ITRK", value: String(tags.trackNumber), to: &infoSubchunks)

        var listChunk = Data("LIST".utf8)
        appendUInt32LE(UInt32(4 + infoSubchunks.count), to: &listChunk)
        listChunk.append(Data("INFO".utf8))
        listChunk.append(infoSubchunks)

        let endOffset = try handle.seekToEnd()
        var totalSize = endOffset + UInt64(listChunk.count)
        if endOffset & 1 == 1 {
            try handle.write(contentsOf: Data([0]))
            totalSize += 1
        }
        guard totalSize >= 8, totalSize - 8 <= UInt64(UInt32.max) else { return }
        try handle.write(contentsOf: listChunk)

        try handle.seek(toOffset: 4)
        var riffSize = Data()
        appendUInt32LE(UInt32(totalSize - 8), to: &riffSize)
        try handle.write(contentsOf: riffSize)
    }

    private static func appendInfoSubchunk(id: String, value: String, to data: inout Data) {
        var bytes = Data(value.utf8)
        bytes.append(0)
        data.append(Data(id.utf8))
        appendUInt32LE(UInt32(bytes.count), to: &data)
        data.append(bytes)
        if bytes.count & 1 == 1 {
            data.append(0)
        }
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
