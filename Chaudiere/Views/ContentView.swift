import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: ChaudiereStore

    var body: some View {
        NavigationView {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        HeaderView()
                        HeroCard()
                        ElectricalCard()
                        HistoryCard()
                        BoostCard()
                        ModeCard()
                        ThresholdsCard()
                        Button("🔌 Réglages de connexion MQTT") {
                            store.showConnectionSheet = true
                        }
                        .buttonStyle(AppButtonStyle(kind: .ghost))
                        LogCard()
                        FooterView()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                ToastView()
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $store.showConnectionSheet) {
            ConnectionSheet().environmentObject(store)
        }
        .onAppear { store.startIfNeeded() }
    }
}

struct HeaderView: View {
    @EnvironmentObject var store: ChaudiereStore

    private var dotColor: Color {
        switch store.statusKind {
        case .good: return Theme.good
        case .warn: return Theme.warn
        case .err: return Theme.err
        case .neutral: return Theme.muted
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text("🔥")
                    .font(.system(size: 25))
                    .frame(width: 48, height: 48)
                    .background(LinearGradient(colors: [Color(hex: 0xf58b42), Color(hex: 0xdf4d2d)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Theme.accent.opacity(0.25), radius: 8, x: 0, y: 6)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Chaudière")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundColor(Theme.text)
                    Text("Pilotage intelligent · ESP32")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.muted)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 7) {
                Circle().fill(dotColor).frame(width: 8, height: 8)
                Text(store.statusText)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
        }
        .padding(.top, 6)
    }
}

struct FooterView: View {
    @EnvironmentObject var store: ChaudiereStore

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }

    var body: some View {
        Text("Pilotage local · Chaudière ESP32\nApp iOS v\(appVersion) (d’après l’interface web v1.6) · firmware v\(store.firmware)")
            .font(.system(size: 11))
            .foregroundColor(Theme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

struct ToastView: View {
    @EnvironmentObject var store: ChaudiereStore

    var body: some View {
        VStack {
            Spacer()
            if !store.toastText.isEmpty {
                Text(store.toastText)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(store.toastIsError ? Theme.err : Theme.green)
                    .clipShape(Capsule())
                    .shadow(radius: 6)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastText)
        .allowsHitTesting(false)
    }
}

struct LogCard: View {
    @EnvironmentObject var store: ChaudiereStore

    var body: some View {
        Card("Journal système", icon: "🧾") {
            Text("25 derniers événements")
                .font(.system(size: 11))
                .foregroundColor(Theme.muted)
            Text(store.logLines.joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}
