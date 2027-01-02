import Darwin
import Domain
import Foundation
import Testing
@testable import Infrastructure

/// The transport owns a long-lived child: closing it must leave no process behind.
@Suite("ProcessRPCTransport")
struct ProcessRPCTransportTests {
    private func transport(_ script: String) throws -> ProcessRPCTransport {
        try ProcessRPCTransport(executable: "/bin/sh", arguments: ["-c", script])
    }

    private func pid(from transport: ProcessRPCTransport) async throws -> pid_t {
        let line = try await transport.receive()
        return try #require(pid_t(String(decoding: line, as: UTF8.self)))
    }

    /// Gone and reaped: a zombie still answers signal 0.
    private func isReaped(_ child: pid_t) -> Bool { kill(child, 0) == -1 && errno == ESRCH }

    @Test("close() stops a child that never reads its input, and reaps it")
    func closeReapsTheChild() async throws {
        let transport = try transport("echo $$; exec sleep 30")
        let child = try await pid(from: transport)
        #expect(kill(child, 0) == 0)
        transport.close()
        #expect(isReaped(child))
    }

    @Test("a child that ignores SIGTERM is killed, then reaped")
    func closeKillsAStubbornChild() async throws {
        let transport = try transport("trap '' TERM; echo $$; exec sleep 30")
        let child = try await pid(from: transport)
        transport.close()
        #expect(isReaped(child))
    }

    /// A close that never returns would block the whole run: it is watched from outside.
    @Test("close() always returns, however the child ends")
    func closeAlwaysReturns() async throws {
        let rounds = 40
        let done = LockedCounter()
        Task.detached {
            for _ in 0 ..< rounds {
                let transport = try ProcessRPCTransport(
                    executable: "/bin/sh", arguments: ["-c", "trap '' TERM; echo $$; exec sleep 30"], termGrace: 0.01)
                _ = try await transport.receive()
                transport.close()
                done.add()
            }
        }
        for _ in 0 ..< 600 where done.value < rounds { try await Task.sleep(for: .milliseconds(100)) }
        #expect(done.value == rounds, "close() did not return after round \(done.value)")
    }

    @Test("an ended child is an error to the reader, and a send after close throws")
    func endedChild() async throws {
        let transport = try transport("exit 0")
        await #expect(throws: ProbeError.self) { _ = try await transport.receive() }
        transport.close()
        #expect(throws: ProbeError.self) { try transport.send(Data("{}".utf8)) }
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
