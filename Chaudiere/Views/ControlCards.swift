import SwiftUI

struct BoostCard: View {
    @EnvironmentObject var store: ChaudiereStore

    private var boostSeconds: Int { store.hasData ? store.status.boostSeconds : 0 }

    private var note: String {
        if boostSeconds > 0 {
            let minutes = Int((Double(boostSeconds) / 60).rounded(.up))
            return "Boost actif : encore \(minutes) minutes, puis retour au mode normal."
        }
        return "Force la chaudière à chauffer pendant la durée choisie, quel que soit le mode. Coupure automatique si la température atteint 28 °C."
    }

    var body: some View {
        Card("Boost temporaire", icon: "⚡") {
            HStack(spacing: 8) {
                Button("30 minutes") { store.setBoost(30) }
                    .buttonStyle(AppButtonStyle(kind: boostSeconds > 0 && boostSeconds <= 1800 ? .selected : .normal))
                Button("1 heure") { store.setBoost(60) }
                    .buttonStyle(AppButtonStyle(kind: boostSeconds > 1800 ? .selected : .normal))
                Button("Arrêter") { store.setBoost(0) }
                    .buttonStyle(AppButtonStyle(kind: .normal))
            }
            Text(note)
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ModeCard: View {
    @EnvironmentObject var store: ChaudiereStore

    private func kind(_ m: Int) -> AppButtonStyle.Kind {
        (store.hasData && store.status.mode == m) ? .selected : .normal
    }

    var body: some View {
        Card("Mode de fonctionnement", icon: "🎛️") {
            HStack(spacing: 8) {
                Button("♻️ Auto") { store.setMode(0) }
                    .buttonStyle(AppButtonStyle(kind: kind(0)))
                Button("🔥 Forcée") { store.setMode(1) }
                    .buttonStyle(AppButtonStyle(kind: kind(1)))
                Button("❄️ Hors-gel") { store.setMode(2) }
                    .buttonStyle(AppButtonStyle(kind: kind(2)))
            }
            Text("Choisissez le comportement de la chaudière. Le mode sélectionné est mis en évidence lorsque l’ESP32 transmet son état.")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ThresholdsCard: View {
    @EnvironmentObject var store: ChaudiereStore
    @FocusState private var focus: Field?

    enum Field: Hashable { case target, hyst, frost, offset, cycle }

    var body: some View {
        Card("Réglages de chauffe", icon: "⚙️") {
            VStack(spacing: 12) {
                row("🌡️ Consigne en mode Auto", text: $store.fTarget, unit: "°C", field: .target)
                row("↕️ Hystérésis", text: $store.fHyst, unit: "°C", field: .hyst)
                row("❄️ Seuil hors-gel", text: $store.fFrost, unit: "°C", field: .frost)
                row("🧭 Correction de la sonde CTN", text: $store.fOffset, unit: "°C", field: .offset)
                row("⏱️ Temps mini entre commutations", text: $store.fCycle, unit: "min", field: .cycle)
            }
            Button("✓ Enregistrer les réglages") {
                focus = nil
                store.saveThresholds()
            }
            .buttonStyle(AppButtonStyle(kind: .primary))
            Text("La chaudière démarre sous (consigne − hystérésis) et s’arrête à la consigne. La correction et la durée mini (protection contre les démarrages trop rapprochés) sont appliquées par l’ESP32. En mode hors-gel, la chauffe ne démarre que sous le seuil défini. En cas de panne du capteur, la chaudière est coupée.")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focus = nil }
            }
        }
    }

    private func row(_ label: String, text: Binding<String>, unit: String, field: Field) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("--", text: text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: field)
                .font(.system(size: 16))
                .foregroundColor(Theme.text)
                .frame(width: 76)
                .padding(.vertical, 9)
                .padding(.horizontal, 9)
                .background(Theme.soft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(focus == field ? Theme.accent : Theme.line, lineWidth: 1))
            Text(unit)
                .font(.system(size: 13))
                .foregroundColor(Theme.muted)
                .frame(width: 30, alignment: .leading)
        }
    }
}

struct ConnectionSheet: View {
    @EnvironmentObject var store: ChaudiereStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var host = ""
    @State private var port = "8883"
    @State private var user = ""
    @State private var pass = ""
    @State private var topic = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Broker MQTT")) {
                    TextField("Serveur (ex. xxxx.emqxsl.com)", text: $host)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    TextField("Port (8883 = MQTT sécurisé)", text: $port)
                        .keyboardType(.numberPad)
                    TextField("Utilisateur", text: $user)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    SecureField("Mot de passe", text: $pass)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("Sujet MQTT (TOPIC_BASE)", text: $topic)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(footer: Text("Ces informations sont mémorisées uniquement sur cet iPhone (mot de passe dans le trousseau), jamais dans le code de l’app.")) {
                    Button("Enregistrer et se connecter") {
                        store.saveConnection(host: host, port: port, user: user, password: pass, topic: topic)
                    }
                }
            }
            .navigationTitle("Connexion au broker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .onAppear {
            host = store.host
            port = store.port.isEmpty ? "8883" : store.port
            user = store.user
            pass = store.password
            topic = store.topic
        }
    }
}
