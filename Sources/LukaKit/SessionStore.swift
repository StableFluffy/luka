import Foundation
import LukaCore

/// Sessions live as one JSON file each in Application Support/Luka/Sessions.
@MainActor
@Observable
public final class SessionStore {
    public struct Summary: Identifiable, Equatable {
        public let id: UUID
        public var title: String
        public let createdAt: Date
        public var updatedAt: Date
        public var preview: String
    }

    public private(set) var summaries: [Summary] = []
    @ObservationIgnored private var cache: [UUID: Transcript] = [:]
    @ObservationIgnored private var savedRevision: [UUID: Int] = [:]
    /// Deleted sessions stay out for good, even if a closing view asks to save them afterwards.
    @ObservationIgnored private var deleted: Set<UUID> = []
    @ObservationIgnored private let directory: URL

    /// `base` holds the Luka folder; Application Support by default. `--sessions-dir` overrides both.
    public init(base: URL? = nil) {
        let base = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--sessions-dir"), args.indices.contains(i + 1) {
            directory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        } else {
            directory = base.appendingPathComponent("Luka/Sessions", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let decoder = JSONDecoder()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let snapshot = try? decoder.decode(TranscriptSnapshot.self, from: data) else { continue }
            summaries.append(Self.summary(of: snapshot))
        }
        summaries.sort { $0.createdAt > $1.createdAt }
    }

    public func transcript(_ id: UUID) -> Transcript? {
        if let cached = cache[id] { return cached }
        guard let data = try? Data(contentsOf: url(id)),
              let snapshot = try? JSONDecoder().decode(TranscriptSnapshot.self, from: data) else { return nil }
        let transcript = Transcript(snapshot: snapshot)
        cache[id] = transcript
        savedRevision[id] = transcript.revision
        return transcript
    }

    public func track(_ transcript: Transcript) {
        guard !deleted.contains(transcript.id) else { return }
        cache[transcript.id] = transcript
    }

    public func isSaved(_ id: UUID) -> Bool {
        summaries.contains { $0.id == id }
    }

    /// Writes the session if it changed. Brand-new sessions with nothing said are never written,
    /// while edits (including deleting the last line) on an already-saved session are persisted.
    public func save(_ transcript: Transcript) {
        guard !deleted.contains(transcript.id) else { return }
        cache[transcript.id] = transcript
        let alreadySaved = isSaved(transcript.id)
        guard (!transcript.lines.isEmpty || alreadySaved), savedRevision[transcript.id] != transcript.revision else { return }
        let snapshot = transcript.snapshot
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url(transcript.id), options: .atomic)
        savedRevision[transcript.id] = transcript.revision
        let summary = Self.summary(of: snapshot)
        if let i = summaries.firstIndex(where: { $0.id == transcript.id }) {
            summaries[i] = summary
        } else {
            summaries.insert(summary, at: 0)
            summaries.sort { $0.createdAt > $1.createdAt }
        }
    }

    public func delete(_ id: UUID) {
        deleted.insert(id)
        try? FileManager.default.removeItem(at: url(id))
        cache[id] = nil
        savedRevision[id] = nil
        summaries.removeAll { $0.id == id }
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    private static func summary(of s: TranscriptSnapshot) -> Summary {
        let first = s.lines.first.map { $0.expectsTranslation && !$0.translatedText.isEmpty ? $0.translatedText : $0.original } ?? ""
        return Summary(id: s.id, title: s.title, createdAt: s.createdAt, updatedAt: s.updatedAt, preview: String(first.prefix(120)))
    }
}
