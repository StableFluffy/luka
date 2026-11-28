import Foundation

/// A small rolling log at ~/Library/Logs/Luka/audio.log for diagnosing capture problems.
/// On iOS, the same path inside the app's container.
public enum AudioLog {
    private static let queue = DispatchQueue(label: "luka.audio-log")
    public static let url: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/Luka", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("audio.log")
    }()

    public static func write(_ message: String) {
        let line = "\(Date.now.formatted(.iso8601)) \(message)\n"
        queue.async {
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 512_000 {
                try? FileManager.default.removeItem(at: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
