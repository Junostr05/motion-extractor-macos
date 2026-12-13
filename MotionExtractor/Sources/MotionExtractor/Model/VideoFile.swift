import UniformTypeIdentifiers

enum VideoFile {
    static let extensions = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "mpg", "mpeg", "wmv", "flv", "mts", "m2ts", "ts", "3gp", "gif"]

    static var contentTypes: [UTType] {
        [.movie, .video, .mpeg4Movie, .quickTimeMovie] + ["mkv", "webm"].compactMap { UTType(filenameExtension: $0) }
    }

    static func accepts(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
            || UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }
}
