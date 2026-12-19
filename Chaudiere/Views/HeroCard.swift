import SwiftUI

struct HeroCard: View {
    @EnvironmentObject var store: ChaudiereStore

    private let muted = Color(hex: 0xbdc9da)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("📊 TABLEAU DE BORD")
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.2)
                .foregroundColor(muted)

            HStack(alignment: .top, spacing: 12) {
                metric(label: "🌡️ Température (moyenne)",
                       value: store.hasData ? fmt(store.status.temp) : "--",
                       unit: " °C",
                       note: store.hasData && store.status.fallback
                            ? "⚠️ Mode secours : les autres pièces sont injoignables, seule la sonde locale est utilisée"
                            : nil)
                metric(label: "〰️ Sonde CTN",
                       value: store.hasData ? fmt(store.status.ntc, 2) : "--",
                       unit: " kΩ",
                       note: nil)
            }
            .padding(.top, 15)

            if store.hasData {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                    ForEach(store.status.rooms) { r in
                        VStack(spacing: 2) {
                            Text(r.name)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(muted)
                                .lineLimit(1)
                            Text(r.temp == nil ? "--" : fmt(r.temp) + " °C")
                                .font(.system(size: 18, weight: .heavy))
                                .foregroundColor(r.temp == nil ? muted : .white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(r.isAverage ? Theme.accent : Color.white.opacity(0.09), lineWidth: 1))
                    }
                }
                .padding(.bottom, 4)
            }

            Rectangle().fill(Color.white.opacity(0.13)).frame(height: 1).padding(.top, 12)

            HStack {
                Text("🔥 État de la chaudière")
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: 0xd5deea))
                Spacer()
                badge
            }
            .padding(.top, 13)

            VStack(spacing: 2) {
                if !store.ageText.isEmpty { Text(store.ageText) }
                if store.hasData, let hm = store.status.heatMinutes {
                    Text("Chauffe cumulée depuis le démarrage : \(numString(hm)) min")
                }
            }
            .font(.system(size: 11))
            .foregroundColor(muted)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Consigne actuelle")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xcbd5e1))
                    Text(store.hasData ? fmt(store.status.target) + " °C" : "-- °C")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundColor(.white)
                }
                Spacer()
                HStack(spacing: 8) {
                    stepButton("−", label: "Diminuer la consigne", delta: -0.5)
                    stepButton("+", label: "Augmenter la consigne", delta: 0.5)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.09))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.top, 16)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(hex: 0x202d43), Color(hex: 0x101a2b)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 6)
    }

    private var badge: some View {
        let on = store.hasData && store.status.heat
        let text = !store.hasData ? "● --" : (on ? "● EN CHAUFFE" : "○ À L’ARRÊT")
        return Text(text)
            .font(.system(size: 11, weight: .black))
            .tracking(0.4)
            .foregroundColor(on ? Color(hex: 0xbaf7dc) : Color(hex: 0xe4ebf5))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(on ? Color(hex: 0x145c49) : Color(hex: 0x39465a))
            .clipShape(Capsule())
    }

    private func metric(label: String, value: String, unit: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(Color(hex: 0xc1ccdc))
                .lineLimit(2)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(value)
                    .font(.system(size: 38, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: 0xc1ccdc))
            }
            if let n = note {
                Text(n)
                    .font(.system(size: 10))
                    .foregroundColor(Color(hex: 0xf7c58a))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }

    private func stepButton(_ symbol: String, label: String, delta: Double) -> some View {
        Button {
            store.adjustTarget(delta)
        } label: {
            Text(symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
    }
}
