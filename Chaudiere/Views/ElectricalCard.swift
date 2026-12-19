import SwiftUI

struct ElectricalCard: View {
    @EnvironmentObject var store: ChaudiereStore

    private var relayText: String {
        guard store.hasData, let on = store.status.relayOn else { return "--" }
        return on ? "ACTIF" : "INACTIF"
    }

    private var relayColor: Color {
        (store.hasData && store.status.relayOn == true) ? Theme.green : Theme.muted
    }

    var body: some View {
        Card("Surveillance électrique", icon: "⚡") {
            HStack(alignment: .top, spacing: 8) {
                item(icon: "🔌", value: relayText, label: "État du relais", extra: nil, color: relayColor)
                item(icon: "🔋",
                     value: store.hasData && store.status.supplyVoltage != nil ? fmt(store.status.supplyVoltage, 2) : "--",
                     label: "Alimentation · V",
                     extra: store.hasData ? store.status.compensationText : nil,
                     color: Theme.text)
            }
            Text("Le relais est lu depuis l’état de commande. La tension est celle du 3V3 de l’ESP32, mesurée par la carte ; « -- » signifie qu’aucune mesure n’est transmise.")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func item(icon: String, value: String, label: String, extra: String?, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(icon).font(.system(size: 20))
            Text(value)
                .font(.system(size: 18, weight: .heavy))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(Theme.muted)
            if let e = extra, !e.isEmpty {
                Text(e)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .background(Theme.soft)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}
