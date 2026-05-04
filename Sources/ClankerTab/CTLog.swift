import Foundation

/// Minimal append-only file logger so we can diagnose issues from a built .app
/// (where stdout isn't visible). Tail with: `tail -f /tmp/clankertab.log`.
enum CTLog {
    private static let path = "/tmp/clankertab.log"
    private static let queue = DispatchQueue(label: "ct.log")
    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func write(_ message: String) {
        let line = "\(dateFormat.string(from: Date())) \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path)) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
