import Foundation
import SwiftUI

/// Logique de l'application : connexion MQTT, état de la chaudière, historique, actions.
/// Équivalent du JavaScript de l'interface web chaudiere_interface v1.6.
final class ChaudiereStore: ObservableObject {
    private enum Keys {
        static let host = "cfg.host"
        static let port = "cfg.port"
        static let user = "cfg.user"
        static let topic = "cfg.topic"
        static let pass = "mqtt-password"
        static let history = "chaudiere_hist_v1"
    }

    static let historyHours: Double = 12
    private let staleSeconds: TimeInterval = 30
    private let sampleSeconds: TimeInterval = 30
    private let histMaxSeconds: TimeInterval = 12 * 3600

    // Connexion
    @Published var host: String
    @Published var port: String
    @Published var user: String
    @Published var password: String
    @Published var topic: String
    @Published var showConnectionSheet = false

    // État affiché
    @Published var statusText = "Démarrage…"
    @Published var statusKind: StatusKind = .neutral
    @Published var connected = false
    @Published var status = BoilerStatus()
    @Published var hasData = false
    @Published var ageText = ""
    @Published var firmware = "?"
    @Published var history: [HistPoint] = []
    @Published var chartTick = 0
    @Published var logLines: [String] = []
    @Published var toastText = ""
    @Published var toastIsError = false

    // Champs des réglages de chauffe
    @Published var fTarget = ""
    @Published var fHyst = ""
    @Published var fFrost = ""
    @Published var fOffset = ""
    @Published var fCycle = ""

    private let client = MQTTClient()
    private var lastData: Date?
    private var thrLoaded = false
    private var msgCount = 0
    private var lastSample: TimeInterval = 0
    private var lastSave: TimeInterval = 0
    private var started = false
    private var wasBackground = false

    init() {
        let d = UserDefaults.standard
        host = d.string(forKey: Keys.host) ?? ""
        port = d.string(forKey: Keys.port) ?? "8883"
        user = d.string(forKey: Keys.user) ?? ""
        topic = d.string(forKey: Keys.topic) ?? ""
        password = Keychain.get(account: Keys.pass) ?? ""
        history = ChaudiereStore.loadHistory(maxAge: 12 * 3600)

        client.onState = { [weak self] s in self?.handleState(s) }
        client.onLog = { [weak self] t in self?.log(t) }
        client.onMessage = { [weak self] topic, data, retained in self?.handleMessage(topic, data, retained) }
    }

    // MARK: Démarrage / cycle de vie

    func startIfNeeded() {
        guard !started else { return }
        started = true
        log("App démarrée")
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tickSecond() }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.chartTick += 1 }
        connect(resetThresholds: true)
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            wasBackground = true
            saveHistory()
            client.stop()
            connected = false
        case .inactive:
            saveHistory()
        case .active:
            if wasBackground && started {
                wasBackground = false
                connect(resetThresholds: false)
            }
        @unknown default:
            break
        }
    }

    // MARK: Connexion MQTT

    private var cleanTopic: String {
        var t = topic.trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("/") { t.removeFirst() }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }

    private func T(_ suffix: String) -> String { cleanTopic + "/" + suffix }

    func saveConnection(host: String, port: String, user: String, password: String, topic: String) {
        self.host = host.trimmingCharacters(in: .whitespaces)
        self.port = port.trimmingCharacters(in: .whitespaces)
        self.user = user.trimmingCharacters(in: .whitespaces)
        self.password = password
        self.topic = topic.trimmingCharacters(in: .whitespaces)
        let d = UserDefaults.standard
        d.set(self.host, forKey: Keys.host)
        d.set(self.port, forKey: Keys.port)
        d.set(self.user, forKey: Keys.user)
        d.set(self.topic, forKey: Keys.topic)
        Keychain.set(password, account: Keys.pass)
        showConnectionSheet = false
        connect(resetThresholds: true)
    }

    func connect(resetThresholds: Bool) {
        let h = host.trimmingCharacters(in: .whitespaces)
        let u = user.trimmingCharacters(in: .whitespaces)
        let t = cleanTopic
        guard !h.isEmpty, !u.isEmpty, !t.isEmpty else {
            setStatus("Renseigne les réglages de connexion", .warn)
            log("Réglages incomplets : serveur, utilisateur et sujet requis")
            showConnectionSheet = true
            return
        }
        guard let p = UInt16(port.trimmingCharacters(in: .whitespaces)), p > 0 else {
            setStatus("Port invalide", .err)
            log("Port invalide : \(port)")
            showConnectionSheet = true
            return
        }
        if resetThresholds { thrLoaded = false }
        let clientId = "chaudiere-ios-" + String(UInt32.random(in: 0...UInt32.max), radix: 16)
        log("Connexion à \(h):\(p) (utilisateur \(u), sujet \(t))")
        let cfg = MQTTClient.Config(host: h, port: p, username: u, password: password,
                                    clientId: clientId, keepAlive: 30)
        client.start(config: cfg, subscriptions: [T("status"), T("online"), T("history")])
    }

    private func handleState(_ s: MQTTState) {
        switch s {
        case .connecting:
            connected = false
            setStatus("Connexion au broker…", .warn)
        case .connected:
            connected = true
            setStatus("Connecté au broker, attente des données de l’ESP32…", .warn)
            log("Connecté au broker")
        case .failed(let m):
            connected = false
            setStatus("Erreur de connexion : " + m, .err)
            log("Erreur : " + m)
        case .authRefused(let m):
            connected = false
            setStatus("Identifiants refusés par le broker", .err)
            log("Identifiants refusés (" + m + ")")
        }
    }

    private func handleMessage(_ topic: String, _ data: Data, _ retained: Bool) {
        let text = String(decoding: data, as: UTF8.self)
        msgCount += 1
        if msgCount <= 5 {
            log("Message reçu sur \(topic)" + (retained ? " (conservé)" : "") + " : " + String(text.prefix(60)))
        }
        if topic == T("history") {
            mergeRemote(data)
            return
        }
        if topic == T("status") {
            if retained { return }          // ancien message conservé : on attend une mesure fraîche
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            lastData = Date()
            render(obj)
        } else if topic == T("online") && text == "offline" {
            lastData = nil
            showOffline("L’ESP32 est hors ligne")
        }
    }

    // MARK: Affichage de l'état

    private func render(_ d: [String: Any]) {
        let s = BoilerStatus(json: d)
        status = s
        hasData = true
        recordHistory(s)
        if let fw = s.firmware { firmware = fw }
        if !thrLoaded {
            if let v = s.thresholds["target"] { fTarget = numString(v) }
            if let v = s.thresholds["hyst"] { fHyst = numString(v) }
            if let v = s.thresholds["frost"] { fFrost = numString(v) }
            if let v = s.thresholds["offset"] { fOffset = numString(v) }
            if let v = s.thresholds["cycle"] { fCycle = numString(v) }
            thrLoaded = true
        }
        if !s.sensorOK {
            setStatus("Sonde CTN débranchée ou en court-circuit !", .err)
        } else {
            let wifi = s.rssi.map { String(safeInt($0)) + " dBm" } ?? "?"
            setStatus("Connecté à l’ESP32 (Wi-Fi " + wifi + ")", .good)
        }
    }

    private func showOffline(_ reason: String) {
        status = BoilerStatus()
        hasData = false
        ageText = ""
        setStatus(reason, .err)
    }

    private func tickSecond() {
        guard let l = lastData else { return }
        let age = Date().timeIntervalSince(l)
        if age > staleSeconds {
            lastData = nil
            showOffline("Aucune donnée de l’ESP32 depuis plus de 30 s")
        } else {
            ageText = "Mis à jour il y a \(Int(age.rounded())) s"
        }
    }

    private func setStatus(_ text: String, _ kind: StatusKind) {
        statusText = text
        statusKind = kind
    }

    // MARK: Journal et messages

    func log(_ text: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        logLines.insert(f.string(from: Date()) + " " + text, at: 0)
        if logLines.count > 25 { logLines.removeLast(logLines.count - 25) }
    }

    func toast(_ text: String, error: Bool = false) {
        toastText = text
        toastIsError = error
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.toastText == text { self?.toastText = "" }
        }
    }

    // MARK: Actions

    @discardableResult
    private func publish(_ suffix: String, _ value: String) -> Bool {
        guard connected else {
            toast("Pas de connexion au broker", error: true)
            return false
        }
        client.publish(topic: T(suffix), payload: value)
        return true
    }

    func setBoost(_ minutes: Int) {
        if publish("set/boost", String(minutes)) {
            toast(minutes > 0 ? "Boost envoyé" : "Boost arrêté")
        }
    }

    func setMode(_ mode: Int) {
        if publish("set/mode", String(mode)) { toast("Mode envoyé") }
    }

    func adjustTarget(_ delta: Double) {
        guard let cur = status.target else { return }
        let n = min(30, max(5, ((cur + delta) * 2).rounded() / 2))
        if publish("set/target", String(format: "%.1f", n)) {
            status.target = n
        }
    }

    func saveThresholds() {
        guard let tg = parseDecimal(fTarget), let hy = parseDecimal(fHyst),
              let fr = parseDecimal(fFrost), let cal = parseDecimal(fOffset),
              let cy = parseDecimal(fCycle) else {
            toast("Valeurs invalides", error: true)
            return
        }
        if tg < 5 || tg > 30 { toast("Consigne entre 5 et 30 °C", error: true); return }
        if fr >= tg { toast("Le hors-gel doit être sous la consigne", error: true); return }
        let items: [(String, Double)] = [("target", tg), ("hyst", hy), ("frost", fr), ("offset", cal), ("cycle", cy)]
        for (k, v) in items {
            if !publish("set/" + k, numString(v)) { return }
        }
        toast("Réglages envoyés")
    }

    // MARK: Historique

    var visibleHistory: [HistPoint] {
        let lim = Date().timeIntervalSince1970 - ChaudiereStore.historyHours * 3600
        return history.filter { $0.t >= lim }
    }

    private func pruneHistory() {
        let lim = Date().timeIntervalSince1970 - histMaxSeconds
        history.removeAll { $0.t < lim }
    }

    private func recordHistory(_ s: BoilerStatus) {
        guard let temp = s.temp, s.sensorOK else { return }
        let now = Date().timeIntervalSince1970
        if now - lastSample < sampleSeconds { return }
        lastSample = now
        history.append(HistPoint(t: now, v: (temp * 10).rounded() / 10, heat: s.heat, target: s.target))
        pruneHistory()
        if now - lastSave > 60 {
            lastSave = now
            saveHistory()
        }
    }

    /// Historique des 12 dernières heures conservé par l'ESP32 (message « retained » .../history),
    /// fusionné avec les points mesurés par l'app.
    private func mergeRemote(_ data: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let arr = obj["t"] as? [Any],
              let step = jsonNumber(obj["step"]), step > 0,
              let end = jsonNumber(obj["end"]) else { return }
        let h = Array((obj["h"] as? String) ?? "")
        let n = arr.count
        let lim = Date().timeIntervalSince1970 - histMaxSeconds
        history.sort { $0.t < $1.t }
        var add: [HistPoint] = []
        var j = 0
        for i in 0..<n {
            guard let raw = jsonNumber(arr[i]), raw != -999 else { continue }   // -999 : pas de mesure
            let ts = end - Double(n - 1 - i) * step
            if ts < lim { continue }
            while j < history.count && history[j].t < ts - 45 { j += 1 }
            if j < history.count && history[j].t <= ts + 45 { continue }        // déjà un point local
            add.append(HistPoint(t: ts, v: raw / 10, heat: i < h.count && h[i] == "1", target: nil))
        }
        if !add.isEmpty {
            history.append(contentsOf: add)
            history.sort { $0.t < $1.t }
            pruneHistory()
            saveHistory()
        }
        log("Historique de l’ESP32 reçu : \(n) points (\(add.count) ajoutés)")
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Keys.history)
        }
    }

    private static func loadHistory(maxAge: TimeInterval) -> [HistPoint] {
        guard let data = UserDefaults.standard.data(forKey: Keys.history),
              let arr = try? JSONDecoder().decode([HistPoint].self, from: data) else { return [] }
        let lim = Date().timeIntervalSince1970 - maxAge
        return arr.filter { $0.t >= lim }
    }
}
