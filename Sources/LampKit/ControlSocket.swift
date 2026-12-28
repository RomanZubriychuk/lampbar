import Foundation

/// A Unix socket between the `lamp` tool and the app. Only the current user can open it.
public enum ControlSocket {
    private static var path: String { AppFolder.url.appending(path: "control.sock").path }

    public static func serve(_ handler: @escaping @Sendable ([String]) async -> CommandReply) throws {
        try FileManager.default.createDirectory(at: AppFolder.url, withIntermediateDirectories: true)
        unlink(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0,
              withAddress({ bind(listener, $0, $1) }) == 0,
              chmod(path, 0o600) == 0,
              listen(listener, 4) == 0
        else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }

        Thread.detachNewThread {
            while true {
                let client = accept(listener, nil, nil)
                guard client >= 0 else { continue }
                Task.detached {
                    configure(client, timeout: 5)
                    let file = FileHandle(fileDescriptor: client, closeOnDealloc: true)
                    guard let request = try? file.readToEnd(),
                          let arguments = try? JSONDecoder().decode([String].self, from: request)
                    else { return }
                    let reply = await handler(arguments)
                    if let data = try? JSONEncoder().encode(reply) { try? file.write(contentsOf: data) }
                }
            }
        }
    }

    /// Returns nil when the app is not running.
    public static func send(_ arguments: [String]) throws -> CommandReply? {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: client, closeOnDealloc: true)
        guard withAddress({ connect(client, $0, $1) }) == 0 else { return nil }
        configure(client, timeout: 30)
        try file.write(contentsOf: JSONEncoder().encode(arguments))
        shutdown(client, SHUT_WR)
        return try JSONDecoder().decode(CommandReply.self, from: file.readToEnd() ?? Data())
    }

    private static func configure(_ descriptor: Int32, timeout: Int) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: timeout, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    }

    private static func withAddress(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            errno = ENAMETOOLONG
            return -1
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}
