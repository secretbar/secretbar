// Live updates (045): FSEvents tells that the command changed the store or wrote to a log.
import CoreServices
import Foundation

final class Watcher {
    private var stream: FSEventStreamRef?
    private let onChange: @MainActor (Set<String>) -> Void
    static let files: Set<String> = ["vault", "store", "access.log", "agent.log"]

    init?(paths: [String], onChange: @escaping @MainActor (Set<String>) -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info, let list = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            let watcher = Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue()
            let changed = Set(list.map { ($0 as NSString).lastPathComponent }).intersection(Watcher.files)
            if !changed.isEmpty { MainActor.assumeIsolated { watcher.onChange(changed) } }
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        guard let s = FSEventStreamCreate(nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                          0.3, FSEventStreamCreateFlags(flags)) else { return nil }
        stream = s
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
    }

    deinit {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
    }
}
