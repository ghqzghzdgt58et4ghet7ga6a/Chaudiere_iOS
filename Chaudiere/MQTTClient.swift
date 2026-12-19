import Foundation
import Network

enum MQTTState {
    case connecting
    case connected
    case failed(String)
    case authRefused(String)
}

/// Client MQTT 3.1.1 minimal (TLS, QoS 0 en abonnement, QoS 1 en publication),
/// écrit avec Network.framework pour n'avoir aucune dépendance externe.
final class MQTTClient {
    struct Config {
        var host: String
        var port: UInt16
        var username: String
        var password: String
        var clientId: String
        var keepAlive: UInt16
    }

    // Appelés sur le thread principal.
    var onState: ((MQTTState) -> Void)?
    var onMessage: ((String, Data, Bool) -> Void)?
    var onLog: ((String) -> Void)?

    private let queue = DispatchQueue(label: "chaudiere.mqtt")
    private var connection: NWConnection?
    private var config: Config?
    private var subscriptions: [String] = []
    private var rx: [UInt8] = []
    private var generation = 0
    private var wantRun = false
    private var isConnected = false
    private var packetId: UInt16 = 0
    private var pingTimer: DispatchSourceTimer?
    private var reconnectWork: DispatchWorkItem?

    // MARK: API publique

    func start(config: Config, subscriptions: [String]) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.reconnectWork?.cancel()
            self.config = config
            self.subscriptions = subscriptions
            self.wantRun = true
            self.openConnection()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.wantRun = false
            self.reconnectWork?.cancel()
            self.teardown(sendDisconnect: true)
        }
    }

    func publish(topic: String, payload: String) {
        queue.async { [weak self] in
            guard let self = self, self.isConnected else { return }
            let pid = self.nextPacketId()
            var body = self.encodeString(topic)
            body += [UInt8(pid >> 8), UInt8(pid & 0xFF)]
            body += Array(payload.utf8)
            self.send([0x32] + self.encodeLength(body.count) + body)   // PUBLISH, QoS 1, sans retain
        }
    }

    // MARK: Connexion

    private func openConnection() {
        guard wantRun, let cfg = config else { return }
        teardown()
        guard let port = NWEndpoint.Port(rawValue: cfg.port) else {
            emit(.failed("Port invalide"))
            return
        }
        let gen = generation
        emit(.connecting)
        let params = NWParameters(tls: NWProtocolTLS.Options(), tcp: NWProtocolTCP.Options())
        let conn = NWConnection(host: NWEndpoint.Host(cfg.host), port: port, using: params)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            self?.handle(state: state, gen: gen, conn: conn)
        }
        conn.start(queue: queue)
    }

    private func handle(state: NWConnection.State, gen: Int, conn: NWConnection) {
        guard gen == generation else { return }
        switch state {
        case .ready:
            log("Connexion TLS établie, envoi des identifiants")
            sendConnect()
            receive(gen: gen, conn: conn)
        case .failed(let err):
            fail("Connexion impossible : \(err.localizedDescription)")
        case .waiting(let err):
            fail("Réseau ou TLS indisponible : \(err.localizedDescription)")
        default:
            break
        }
    }

    private func teardown(sendDisconnect: Bool = false) {
        generation += 1
        pingTimer?.cancel()
        pingTimer = nil
        let conn = connection
        connection = nil
        let wasConnected = isConnected
        isConnected = false
        rx.removeAll()
        guard let c = conn else { return }
        c.stateUpdateHandler = nil
        if sendDisconnect && wasConnected {
            c.send(content: Data([0xE0, 0x00]), completion: .contentProcessed { _ in c.cancel() })
        } else {
            c.cancel()
        }
    }

    private func fail(_ message: String) {
        teardown()
        emit(.failed(message))
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard wantRun else { return }
        reconnectWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.openConnection() }
        reconnectWork = work
        queue.asyncAfter(deadline: .now() + 3, execute: work)
    }

    // MARK: Réception

    private func receive(gen: Int, conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self, gen == self.generation else { return }
            if let data = data, !data.isEmpty {
                self.rx.append(contentsOf: [UInt8](data))
                self.processRx()
            }
            guard gen == self.generation else { return }
            if let error = error {
                self.fail("Connexion perdue : \(error.localizedDescription)")
                return
            }
            if isComplete {
                self.fail("Connexion fermée par le broker")
                return
            }
            self.receive(gen: gen, conn: conn)
        }
    }

    private func processRx() {
        while rx.count >= 2 {
            var idx = 1
            var multiplier = 1
            var remaining = 0
            var complete = false
            while idx < rx.count {
                let b = rx[idx]
                remaining += Int(b & 0x7F) * multiplier
                multiplier *= 128
                idx += 1
                if b & 0x80 == 0 { complete = true; break }
                if multiplier > 128 * 128 * 128 * 128 {
                    fail("Paquet MQTT invalide")
                    return
                }
            }
            if !complete { return }
            if rx.count < idx + remaining { return }
            let header = rx[0]
            let body = Array(rx[idx..<(idx + remaining)])
            rx.removeFirst(idx + remaining)
            handlePacket(header: header, body: body)
            if connection == nil { return }
        }
    }

    private func handlePacket(header: UInt8, body: [UInt8]) {
        switch header >> 4 {
        case 2: // CONNACK
            guard body.count >= 2 else { return }
            let rc = body[1]
            if rc == 0 {
                isConnected = true
                emit(.connected)
                sendSubscribe()
                startPing()
            } else {
                let reason: String
                switch rc {
                case 1: reason = "version du protocole refusée"
                case 2: reason = "identifiant client refusé"
                case 3: reason = "serveur indisponible"
                case 4: reason = "identifiant ou mot de passe incorrect"
                case 5: reason = "non autorisé"
                default: reason = "code \(rc)"
                }
                teardown()
                if rc == 4 || rc == 5 {
                    wantRun = false
                    emit(.authRefused(reason))
                } else {
                    emit(.failed("Broker : " + reason))
                    scheduleReconnect()
                }
            }
        case 9: // SUBACK
            guard body.count >= 3 else { return }
            let codes = Array(body[2...])
            var parts: [String] = []
            for (i, topic) in subscriptions.enumerated() where i < codes.count {
                parts.append(topic + (codes[i] == 0x80 ? " (REFUSÉ par le broker)" : " (qos \(codes[i]))"))
            }
            log("Abonné à " + parts.joined(separator: ", "))
        case 3: // PUBLISH
            guard body.count >= 2 else { return }
            let topicLen = (Int(body[0]) << 8) | Int(body[1])
            guard body.count >= 2 + topicLen else { return }
            let topic = String(decoding: body[2..<(2 + topicLen)], as: UTF8.self)
            var pos = 2 + topicLen
            let qos = (header >> 1) & 0x03
            let retain = (header & 0x01) != 0
            if qos > 0 {
                guard body.count >= pos + 2 else { return }
                let p0 = body[pos]
                let p1 = body[pos + 1]
                pos += 2
                if qos == 1 { send([0x40, 0x02, p0, p1]) }   // PUBACK
            }
            let payload = Data(body[pos...])
            DispatchQueue.main.async { [weak self] in
                self?.onMessage?(topic, payload, retain)
            }
        default:
            break   // PINGRESP, PUBACK… : rien à faire
        }
    }

    // MARK: Émission

    private func sendConnect() {
        guard let cfg = config else { return }
        var flags: UInt8 = 0x02                       // session propre
        if !cfg.username.isEmpty { flags |= 0x80 }
        if !cfg.username.isEmpty && !cfg.password.isEmpty { flags |= 0x40 }
        var body: [UInt8] = [0x00, 0x04, 0x4D, 0x51, 0x54, 0x54, 0x04, flags,
                             UInt8(cfg.keepAlive >> 8), UInt8(cfg.keepAlive & 0xFF)]
        body += encodeString(cfg.clientId)
        if !cfg.username.isEmpty { body += encodeString(cfg.username) }
        if !cfg.username.isEmpty && !cfg.password.isEmpty { body += encodeString(cfg.password) }
        send([0x10] + encodeLength(body.count) + body)
    }

    private func sendSubscribe() {
        guard !subscriptions.isEmpty else { return }
        let pid = nextPacketId()
        var body: [UInt8] = [UInt8(pid >> 8), UInt8(pid & 0xFF)]
        for t in subscriptions {
            body += encodeString(t)
            body.append(0x00)                          // QoS 0
        }
        send([0x82] + encodeLength(body.count) + body)
    }

    private func startPing() {
        let interval = max(5, Int(config?.keepAlive ?? 30) / 2)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(interval), repeating: .seconds(interval))
        timer.setEventHandler { [weak self] in self?.send([0xC0, 0x00]) }
        timer.resume()
        pingTimer = timer
    }

    private func send(_ bytes: [UInt8]) {
        guard let conn = connection else { return }
        let gen = generation
        conn.send(content: Data(bytes), completion: .contentProcessed { [weak self] error in
            guard let self = self, let error = error, gen == self.generation else { return }
            self.fail("Erreur d’envoi : \(error.localizedDescription)")
        })
    }

    // MARK: Aides

    private func nextPacketId() -> UInt16 {
        packetId = packetId &+ 1
        if packetId == 0 { packetId = 1 }
        return packetId
    }

    private func encodeString(_ s: String) -> [UInt8] {
        let u = Array(s.utf8)
        return [UInt8((u.count >> 8) & 0xFF), UInt8(u.count & 0xFF)] + u
    }

    private func encodeLength(_ n: Int) -> [UInt8] {
        var x = n
        var out: [UInt8] = []
        repeat {
            var digit = UInt8(x % 128)
            x /= 128
            if x > 0 { digit |= 0x80 }
            out.append(digit)
        } while x > 0
        return out
    }

    private func emit(_ state: MQTTState) {
        DispatchQueue.main.async { [weak self] in self?.onState?(state) }
    }

    private func log(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onLog?(text) }
    }
}
