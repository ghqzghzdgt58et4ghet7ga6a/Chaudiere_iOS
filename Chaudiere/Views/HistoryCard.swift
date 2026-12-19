import SwiftUI

private let hhmmFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f
}()

private func hhmm(_ t: TimeInterval) -> String {
    hhmmFormatter.string(from: Date(timeIntervalSince1970: t))
}

struct HistoryCard: View {
    @EnvironmentObject var store: ChaudiereStore
    @State private var hoverIndex: Int?
    @State private var confirmClear = false

    var body: some View {
        // chartTick fait avancer l'axe du temps chaque minute
        let _ = store.chartTick
        let pts = store.visibleHistory
        return Card("Historique de la température", icon: "📈") {
            HStack {
                Spacer()
                Button("Effacer") { confirmClear = true }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Theme.muted)
            }
            .padding(.top, -8)

            Text(hoverText(pts))
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.text)
                .frame(minHeight: 16, alignment: .leading)

            HistoryChart(points: pts, hours: ChaudiereStore.historyHours, hoverIndex: $hoverIndex)
                .frame(height: 210)

            if pts.count >= 2 {
                Text(summary(pts))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Courbe orange : température · pointillés bleus : consigne · fond orangé : chaudière en chauffe. L’ESP32 mémorise lui-même les 12 dernières heures (un point par minute) et les renvoie à la connexion : il n’est pas nécessaire de laisser l’app ouverte. Faites glisser le doigt horizontalement sur la courbe pour lire une valeur. La consigne n’est tracée que pour les points mesurés par cet iPhone.")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert("Effacer tout l’historique de température ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { store.clearHistory() }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func hoverText(_ pts: [HistPoint]) -> String {
        guard pts.count >= 2 else { return "" }
        if let i = hoverIndex, i < pts.count {
            let p = pts[i]
            var s = hhmm(p.t) + " · " + fmt(p.v) + " °C"
            if let t = p.target { s += " · consigne " + fmt(t) }
            if p.heat { s += " · en chauffe" }
            return s
        }
        let last = pts[pts.count - 1]
        return "Dernière mesure " + hhmm(last.t) + " · " + fmt(last.v) + " °C"
    }

    private func summary(_ pts: [HistPoint]) -> String {
        var mn = Double.infinity, mx = -Double.infinity, sum = 0.0, heatN = 0
        for p in pts {
            mn = min(mn, p.v)
            mx = max(mx, p.v)
            sum += p.v
            if p.heat { heatN += 1 }
        }
        let pct = Int((Double(heatN) / Double(pts.count) * 100).rounded())
        return "Sur les \(Int(ChaudiereStore.historyHours)) dernières heures : min \(fmt(mn)) · max \(fmt(mx)) · moy \(fmt(sum / Double(pts.count))) °C · chauffe \(pct) % du temps (\(pts.count) points)"
    }
}

struct HistoryChart: View {
    let points: [HistPoint]
    let hours: Double
    @Binding var hoverIndex: Int?

    private let L: CGFloat = 34
    private let R: CGFloat = 8
    private let Tp: CGFloat = 8
    private let B: CGFloat = 22
    private let gap: TimeInterval = 5 * 60

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                draw(ctx, size: size)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { v in
                        if abs(v.translation.width) >= abs(v.translation.height) {
                            hoverIndex = nearest(x: v.location.x, width: geo.size.width)
                        }
                    }
                    .onEnded { _ in hoverIndex = nil }
            )
        }
    }

    private func nearest(x: CGFloat, width: CGFloat) -> Int? {
        guard points.count >= 2, width > L + R else { return nil }
        let span = hours * 3600
        let now = Date().timeIntervalSince1970
        let t = (now - span) + Double((x - L) / (width - L - R)) * span
        var best = 0
        var bd = Double.infinity
        for (i, p) in points.enumerated() {
            let dd = abs(p.t - t)
            if dd < bd { bd = dd; best = i }
        }
        return best
    }

    private func draw(_ ctx: GraphicsContext, size: CGSize) {
        let W = size.width
        let H = size.height
        guard W > L + R, H > Tp + B else { return }

        if points.count < 2 {
            ctx.draw(Text("Pas encore assez de données").font(.system(size: 12)).foregroundColor(Theme.muted),
                     at: CGPoint(x: W / 2, y: H / 2), anchor: .center)
            return
        }

        let span = hours * 3600
        let t1 = Date().timeIntervalSince1970
        let t0 = t1 - span
        let pw = W - L - R
        let ph = H - Tp - B

        var lo = Double.infinity
        var hi = -Double.infinity
        for p in points {
            lo = min(lo, p.v); hi = max(hi, p.v)
            if let t = p.target { lo = min(lo, t); hi = max(hi, t) }
        }
        lo = (lo - 0.5).rounded(.down)
        hi = (hi + 0.5).rounded(.up)
        if hi - lo < 3 {
            let m = (hi + lo) / 2
            lo = (m - 1.5).rounded(.down)
            hi = (m + 1.5).rounded(.up)
        }

        func X(_ t: TimeInterval) -> CGFloat { L + CGFloat((t - t0) / (t1 - t0)) * pw }
        func Y(_ v: Double) -> CGFloat { Tp + CGFloat((hi - v) / (hi - lo)) * ph }

        // grille + axe Y
        let step: Double = (hi - lo) <= 6 ? 1 : ((hi - lo) <= 12 ? 2 : 5)
        var v = (lo / step).rounded(.up) * step
        while v <= hi {
            let y = Y(v)
            var line = Path()
            line.move(to: CGPoint(x: L, y: y))
            line.addLine(to: CGPoint(x: W - R, y: y))
            ctx.stroke(line, with: .color(Theme.line), lineWidth: 1)
            ctx.draw(Text(String(Int(v))).font(.system(size: 10)).foregroundColor(Theme.muted),
                     at: CGPoint(x: L - 5, y: y), anchor: .trailing)
            v += step
        }

        // axe X
        for k in 0...4 {
            let tt = t0 + (t1 - t0) * Double(k) / 4
            let x = min(max(X(tt), L + 12), W - R - 12)
            ctx.draw(Text(hhmm(tt)).font(.system(size: 10)).foregroundColor(Theme.muted),
                     at: CGPoint(x: x, y: H - B + 6), anchor: .top)
        }

        // périodes de chauffe
        for i in 0..<(points.count - 1) where points[i].heat && points[i + 1].t - points[i].t <= gap {
            let x0 = X(points[i].t)
            let w = max(1, X(points[i + 1].t) - x0)
            ctx.fill(Path(CGRect(x: x0, y: Tp, width: w, height: ph)), with: .color(Theme.accent.opacity(0.13)))
        }

        // consigne (pointillés)
        var targetPath = Path()
        var started = false
        for (j, p) in points.enumerated() {
            guard let t = p.target else { started = false; continue }
            let pt = CGPoint(x: X(p.t), y: Y(t))
            if !started || (j > 0 && p.t - points[j - 1].t > gap) {
                targetPath.move(to: pt)
                started = true
            } else {
                targetPath.addLine(to: pt)
            }
        }
        ctx.stroke(targetPath, with: .color(Theme.blue),
                   style: StrokeStyle(lineWidth: 1.5, lineCap: .butt, lineJoin: .round, dash: [5, 4]))

        // courbe de température
        var tempPath = Path()
        for (j, p) in points.enumerated() {
            let pt = CGPoint(x: X(p.t), y: Y(p.v))
            if j == 0 || p.t - points[j - 1].t > gap {
                tempPath.move(to: pt)
            } else {
                tempPath.addLine(to: pt)
            }
        }
        ctx.stroke(tempPath, with: .color(Theme.accent),
                   style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

        // marqueur
        if let hIdx = hoverIndex, hIdx < points.count {
            let p = points[hIdx]
            let hx = X(p.t)
            var vline = Path()
            vline.move(to: CGPoint(x: hx, y: Tp))
            vline.addLine(to: CGPoint(x: hx, y: Tp + ph))
            ctx.stroke(vline, with: .color(Theme.muted), lineWidth: 1)
            let dot = Path(ellipseIn: CGRect(x: hx - 4, y: Y(p.v) - 4, width: 8, height: 8))
            ctx.fill(dot, with: .color(Theme.accent))
        }
    }
}
