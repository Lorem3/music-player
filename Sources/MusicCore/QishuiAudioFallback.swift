import AVFoundation
import Foundation

enum QishuiAudioFallback {
    static let standardSources: [MusicSource] = [.kuwo, .kugou, .netease, .migu]

    static var sources: [MusicSource] {
        let optionalSources: [MusicSource] = [.streetVoice, .jamendo, .gdstudio, .qqmp3]
        let enabled = AppPreferences.enabledSources
        return standardSources + optionalSources.filter { enabled.contains($0) }
    }

    static func firstMatch<Result>(
        for original: Song,
        sources: [MusicSource] = QishuiAudioFallback.sources,
        search: (MusicSource, String, Int) async throws -> [Song] = SearchService.searchOne,
        attempt: (Song, Int) async throws -> Result
    ) async -> Result? {
        guard let duration = original.durationSeconds, duration > 0 else { return nil }
        let title = normalize(original.songName)
        let artists = artistNames(original.singers)
        guard !title.isEmpty, !artists.isEmpty else { return nil }

        let firstArtist = original.singers.split(whereSeparator: artistSeparator).first ?? ""
        let keywords = ["\(original.songName) \(firstArtist)", original.songName]
        let album = normalize(original.album)
        for source in sources where source != original.source {
            var seen = Set<String>()
            var remaining = 4
            for keyword in keywords where remaining > 0 {
                guard !Task.isCancelled else { return nil }
                guard let songs = try? await search(source, keyword, 8) else { continue }
                let matches = songs.filter { song in
                    guard normalize(song.songName) == title, artistNames(song.singers) == artists else { return false }
                    guard let candidateDuration = song.durationSeconds, candidateDuration > 0 else { return true }
                    return matchesDuration(Double(candidateDuration), expected: duration)
                }
                let sameAlbum = matches.filter { !album.isEmpty && normalize($0.album) == album }
                for song in sameAlbum + matches {
                    guard !Task.isCancelled else { return nil }
                    let key = "\(song.payload.extra?["origin"] ?? "")|\(song.identifier)"
                    guard seen.insert(song.identifier.isEmpty ? song.id : key).inserted else { continue }
                    remaining -= 1
                    if let result = try? await attempt(song, duration) { return result }
                    if remaining == 0 { break }
                }
            }
        }
        return nil
    }

    static func matchesDuration(_ actual: Double, expected: Int) -> Bool {
        abs(actual - Double(expected)) <= min(8, max(2, Double(expected) * 0.05))
    }

    static func asset(for audio: ResolvedAudio) -> AVURLAsset {
        AVURLAsset(url: audio.url, options: ["AVURLAssetHTTPHeaderFieldsKey": audio.headers])
    }

    static func readDuration(_ asset: AVURLAsset) async throws -> Double {
        let actual: Double
        do {
            guard try await asset.load(.isPlayable),
                  try await asset.load(.hasProtectedContent) == false,
                  try await asset.loadTracks(withMediaType: .audio).isEmpty == false else {
                throw MusicError.noDownloadURL("音源未提供可直接播放的音轨")
            }
            actual = try await asset.load(.duration).seconds
        } catch let error as MusicError {
            throw error
        } catch {
            try Task.checkCancellation()
            throw MusicError.noDownloadURL("无法读取音轨或确认音频时长")
        }
        guard actual.isFinite, actual > 0 else {
            throw MusicError.noDownloadURL("无法确认音频时长")
        }
        return actual
    }

    static func validateAudio(_ asset: AVURLAsset, expected: Int?) async throws {
        let actual = try await readDuration(asset)
        if let expected, expected > 0, !matchesDuration(actual, expected: expected) {
            throw MusicError.noDownloadURL("音频时长与原曲不符（\(Int(actual)) 秒 / 共 \(expected) 秒），可能是试听片段或不同版本")
        }
    }

    private static func normalize(_ text: String) -> String {
        let decoded = TextUtils.decodeHTMLEntities(text)
        let folded = decoded.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    private static func artistNames(_ artists: String) -> Set<String> {
        let decoded = TextUtils.decodeHTMLEntities(artists)
        return Set(decoded.split(whereSeparator: artistSeparator).map { normalize(String($0)) }.filter { !$0.isEmpty })
    }

    private static func artistSeparator(_ character: Character) -> Bool {
        "/、&,，;；＆／".contains(character)
    }
}
