import CryptoKit
import Foundation
import MurmurCore
import Network
import os

/// The secret both devices hold. renew.command makes it and puts it on the iPhone, so
/// nothing has to be typed or scanned. Without it nobody can connect or read along.
struct SyncKey {
    private let secret: SymmetricKey
    init?(file: URL) {
        guard let s = try? String(contentsOf: file, encoding: .utf8), let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)), d.count == 32 else { return nil }
        secret = SymmetricKey(data: d)
    }
    private func derive(_ use: String, _ n: Int) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, info: Data("murmur sync 1 \(use)".utf8), outputByteCount: n).withUnsafeBytes { Data($0) }
    }
    static let type = "_murmur-sync._tcp"
    /// What the network sees: a made-up name, not the computer's.
    var name: String { "murmur-" + derive("name", 6).map { String(format: "%02x", $0) }.joined() }
    var parameters: NWParameters {
        let tls = NWProtocolTLS.Options(), o = tls.securityProtocolOptions
        func bytes(_ d: Data) -> dispatch_data_t { d.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t }
        sec_protocol_options_add_pre_shared_key(o, bytes(derive("tls", 32)), bytes(Data("murmur".utf8)))
        sec_protocol_options_append_tls_ciphersuite(o, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(o, .TLSv12); sec_protocol_options_set_max_tls_protocol_version(o, .TLSv12)
        let tcp = NWProtocolTCP.Options(); tcp.connectionTimeout = 10
        let p = NWParameters(tls: tls, tcp: tcp); p.prohibitedInterfaceTypes = [.cellular]
        return p
    }
}

enum SyncProblem: Error {
    /// Off, asleep, or on another network.
    case notFound
    /// Local Network is switched off for Murmur.
    case notAllowed
    case otherVersion, broken
    static func isDenied(_ e: NWError) -> Bool { if case .dns(let c) = e { return c == -65570 }; return false }
}

/// One connection that carries whole states, and gives up after `limit` seconds.
private final class Wire: @unchecked Sendable {
    private let c: NWConnection, queue = DispatchQueue(label: "murmur.sync")
    private var ready = false, denied = false
    init(_ c: NWConnection, limit: Double) {
        self.c = c
        c.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready: self?.ready = true
            case .waiting(let e): if SyncProblem.isDenied(e) { self?.denied = true; self?.c.cancel() }
            case .failed: self?.c.cancel()
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + limit) { c.cancel() }
    }
    func close() { c.cancel() }
    private var problem: SyncProblem { queue.sync { denied ? .notAllowed : ready ? .broken : .notFound } }
    func send(_ s: SyncState) async throws {
        let d = try SyncFrame.pack(s)
        let ok = await withCheckedContinuation { k in c.send(content: d, completion: .contentProcessed { k.resume(returning: $0 == nil) }) }
        if !ok { throw problem }
    }
    func receive() async throws -> SyncState {
        guard let n = SyncFrame.length(try await read(4)) else { throw SyncProblem.broken }
        let s = try SyncFrame.unpack(try await read(n))
        guard s.version == SyncState.version else { throw SyncProblem.otherVersion }
        return s
    }
    private func read(_ n: Int) async throws -> Data {
        let d = await withCheckedContinuation { k in c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, _ in k.resume(returning: d) } }
        guard let d, d.count == n else { throw problem }
        return d
    }
}

/// The iPhone asks: here is everything I have, what do you have?
enum SyncClient {
    static func exchange(_ s: SyncState, _ key: SyncKey, at address: NWEndpoint? = nil, limit: Double = 6) async throws -> SyncState {
        let w = Wire(NWConnection(to: address ?? .service(name: key.name, type: SyncKey.type, domain: "local.", interface: nil), using: key.parameters), limit: limit)
        defer { w.close() }
        try await w.send(s)
        return try await w.receive()
    }
}

/// The Mac answers, for as long as Murmur is open.
final class SyncServer: @unchecked Sendable {
    enum State: Sendable { case on, denied, off }
    private let key: SyncKey, queue = DispatchQueue(label: "murmur.sync.server")
    private let answer: @Sendable (SyncState) async -> SyncState, changed: @Sendable (State) -> Void
    private var listener: NWListener?, stopped = false
    init(_ key: SyncKey, changed: @escaping @Sendable (State) -> Void, answer: @escaping @Sendable (SyncState) async -> SyncState) { self.key = key; self.answer = answer; self.changed = changed }
    func start() { queue.async { self.stopped = false; self.open() } }
    func stop() { queue.async { self.stopped = true; self.listener?.cancel(); self.listener = nil; self.changed(.off) } }
    private func open() {
        guard !stopped, listener == nil else { return }
        guard let l = try? NWListener(using: key.parameters) else { again(); return }
        listener = l
        l.service = .init(name: key.name, type: SyncKey.type)
        l.newConnectionLimit = 200
        l.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready: self.changed(.on)
            case .waiting(let e): self.changed(SyncProblem.isDenied(e) ? .denied : .off)
            case .failed(let e): self.changed(SyncProblem.isDenied(e) ? .denied : .off); self.listener?.cancel(); self.listener = nil; self.again()
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in
            guard let self else { c.cancel(); return }
            l.newConnectionLimit = 200
            let answer = self.answer
            Task {
                let w = Wire(c, limit: 15); defer { w.close() }
                do { try await w.send(await answer(try await w.receive())) } catch { Logger(subsystem: "app.murmur", category: "sync").info("Sync refused: \(String(describing: error))") }
            }
        }
        l.start(queue: queue)
    }
    private func again() { queue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.open() } }
}
