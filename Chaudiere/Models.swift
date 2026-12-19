import Foundation

enum StatusKind { case neutral, good, warn, err }

struct Room: Identifiable {
    let id: Int
    var name: String
    var temp: Double?
    var isAverage: Bool
}

/// Un point de l'historique de température.
/// t = secondes depuis 1970, v = température, heat = chaudière en chauffe, target = consigne (si connue).
struct HistPoint: Codable {
    var t: TimeInterval
    var v: Double
    var heat: Bool
    var target: Double?
}

// MARK: - Aides JSON (le firmware envoie un JSON libre, on reste tolérant)

func jsonNumber(_ v: Any?) -> Double? {
    if let n = v as? NSNumber {
        let d = n.doubleValue
        return d.isFinite ? d : nil
    }
    if let s = v as? String {
        let cleaned = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if let d = Double(cleaned), d.isFinite { return d }
    }
    return nil
}

func jsonTruthy(_ v: Any?) -> Bool {
    if let b = v as? Bool { return b }
    if let n = v as? NSNumber { return n.doubleValue != 0 }
    if let s = v as? String { return ["true", "on", "active", "1"].contains(s.lowercased()) }
    return false
}

func firstValue(_ d: [String: Any], _ keys: [String]) -> Any? {
    for k in keys {
        if let v = d[k] {
            if v is NSNull { continue }
            if let s = v as? String, s.isEmpty { continue }
            return v
        }
    }
    return nil
}

func safeInt(_ d: Double) -> Int {
    return Int(max(-1_000_000, min(1_000_000, d)))
}

// MARK: - Message d'état envoyé par l'ESP32 (sujet .../status)

struct BoilerStatus {
    var temp: Double?
    var ntc: Double?
    var heat = false
    var target: Double?
    var mode: Int?
    var boostSeconds = 0
    var rooms: [Room] = []
    var fallback = false
    var firmware: String?
    var rssi: Double?
    var heatMinutes: Double?
    var sensorOK = true
    var relayOn: Bool?
    var supplyVoltage: Double?
    var tempNoComp: Double?
    var tempLocal: Double?
    var thresholds: [String: Double] = [:]

    init() {}

    init(json d: [String: Any]) {
        temp = jsonNumber(d["temp"])
        ntc = jsonNumber(d["ntc"])
        heat = jsonTruthy(d["heat"])
        target = jsonNumber(d["target"])
        if let m = jsonNumber(d["mode"]) { mode = safeInt(m) }
        boostSeconds = safeInt(jsonNumber(d["boost_s"]) ?? 0)
        fallback = jsonTruthy(d["fallback"])
        if let fw = d["fw"], !(fw is NSNull) {
            let s = "\(fw)"
            if !s.isEmpty && s != "0" { firmware = s }
        }
        rssi = jsonNumber(d["rssi"])
        heatMinutes = jsonNumber(d["heat_min"])
        if let ok = d["sensor_ok"] as? Bool, ok == false { sensorOK = false }

        var relay = firstValue(d, ["relay", "relay_state", "relay_on", "output_relay"])
        if relay == nil, let h = d["heat"] as? Bool { relay = h }
        if let r = relay { relayOn = jsonTruthy(r) }

        supplyVoltage = jsonNumber(firstValue(d, ["supply_v", "voltage", "supply_voltage", "vcc", "volts", "voltage_v"]))
        tempNoComp = jsonNumber(d["t_nocomp"])
        tempLocal = jsonNumber(d["t_local"])

        if let arr = d["rooms"] as? [[String: Any]] {
            for (i, r) in arr.enumerated() {
                let name = (r["n"] as? String) ?? "?"
                rooms.append(Room(id: i, name: name, temp: jsonNumber(r["t"]), isAverage: false))
            }
        }
        rooms.append(Room(id: 999, name: "Moyenne", temp: temp, isAverage: true))

        for k in ["target", "hyst", "frost", "offset", "cycle"] {
            if let v = jsonNumber(d[k]) { thresholds[k] = v }
        }
    }

    var compensationText: String {
        guard let tn = tempNoComp, let tc = tempLocal ?? temp else { return "" }
        let diff = tc - tn
        let sign = diff >= 0 ? "+" : ""
        return "sans compensation : " + fmt(tn) + " °C (écart " + sign + fmt(diff) + ")"
    }
}

// MARK: - Formats

func fmt(_ v: Double?, _ digits: Int = 1) -> String {
    guard let v = v else { return "--" }
    return String(format: "%.\(digits)f", locale: Locale.current, v)
}

/// Nombre envoyé à l'ESP32 : point décimal, sans « .0 » inutile (comme le fait la page web).
func numString(_ v: Double) -> String {
    if v == v.rounded() && abs(v) < 1_000_000 { return String(Int(v)) }
    return String(v)
}

func parseDecimal(_ s: String) -> Double? {
    let cleaned = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard let d = Double(cleaned), d.isFinite else { return nil }
    return d
}
