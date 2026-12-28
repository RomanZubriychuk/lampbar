import Foundation
import LampKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard let reply = try ControlSocket.send(arguments) else {
        fail("LampBar is not running. Start it with: open -b local.lampbar")
    }
    guard reply.isOK else { fail(reply.text) }
    print(reply.text)
} catch {
    fail("LampBar did not answer: \(error.localizedDescription)")
}
