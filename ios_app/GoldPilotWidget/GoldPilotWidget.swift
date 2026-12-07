import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Settings the user types when adding the widget

struct GoldPilotConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "GoldPilot"
    static var description = IntentDescription("Your account numbers on the home screen and the lock screen.")

    @Parameter(title: "Widget code", description: "In GoldPilot open Settings, Look, Phone widget and copy the code. It looks like http://100.x.x.x:8788|abc123")
    var code: String?

    @Parameter(title: "Show in rupees", description: "Uses the current USDT rate in rupees, like the dashboard. Switch off to show the account's own currency.", default: true)
    var showRupees: Bool

    @Parameter(title: "Rupees per dollar (optional)", description: "Leave empty to use the live USDT rate.")
    var rupeesPerDollar: Double?

    init() {}
}

// MARK: - The numbers (from the bot's read-only /api/widget route)

struct TradeRow: Decodable {
    var d: String?
    var n: String?
    var f: Double?
    var l: Double?
    var m: Int?
}

struct Snap: Decodable {
    var ok: Bool?
    var t: Double?
    var mode: String?
    var ccy: String?
    var equity: Double?
    var balance: Double?
    var today: Double?
    var week: Double?
    var floating: Double?
    var open: Int?
    var lots: Double?
    var risk_loss: Double?
    var risk_pct: Double?
    var algo: Bool?
    var trades: [TradeRow]?

    static let sample = Snap(ok: true, t: Date().timeIntervalSince1970, mode: "DEMO", ccy: "USD", equity: 12410, balance: 10969,
                             today: 2026, week: 1504, floating: 1441, open: 14, lots: 0.79, risk_loss: 272, risk_pct: 2.2, algo: true,
                             trades: [TradeRow(d: "BUY", n: "King El Gold", f: 569, l: 0.10, m: 19), TradeRow(d: "BUY", n: "Gold Scalping Trader", f: 412, l: 0.10, m: 64),
                                      TradeRow(d: "SELL", n: "Eva Gold Trade", f: -88, l: 0.05, m: 130)])
}

struct GPEntry: TimelineEntry {
    let date: Date
    let snap: Snap?
    let message: String?
    let rate: Double
}

// MARK: - Loading

struct GPProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GPEntry {
        GPEntry(date: Date(), snap: .sample, message: nil, rate: 0)
    }

    func snapshot(for configuration: GoldPilotConfig, in context: Context) async -> GPEntry {
        if context.isPreview { return GPEntry(date: Date(), snap: .sample, message: nil, rate: 0) }
        return await load(configuration)
    }

    func timeline(for configuration: GoldPilotConfig, in context: Context) async -> Timeline<GPEntry> {
        let e = await load(configuration)
        // The system decides how often a widget really refreshes; asking for every 15 minutes is the usual best case.
        return Timeline(entries: [e], policy: .after(Date().addingTimeInterval(15 * 60)))
    }

    private func load(_ c: GoldPilotConfig) async -> GPEntry {
        let rate = 0.0
        let raw = (c.code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = raw.split(separator: "|", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            return GPEntry(date: Date(), snap: nil, message: "Long-press, Edit Widget, and paste the widget code from GoldPilot > Settings > Look.", rate: rate)
        }
        var base = parts[0]
        if !base.lowercased().hasPrefix("http") { base = "http://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard let token = parts[1].addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: base + "/api/widget?t=" + token) else {
            return GPEntry(date: Date(), snap: nil, message: "The widget code does not look right.", rate: rate)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
                return GPEntry(date: Date(), snap: nil, message: h.statusCode == 404 ? "The bot did not accept the code." : "The bot answered with an error (\(h.statusCode)).", rate: rate)
            }
            let s = try JSONDecoder().decode(Snap.self, from: data)
            var r = 0.0
            if c.showRupees && (s.ccy ?? "USD") == "USD" {
                let manual = c.rupeesPerDollar ?? 0
                r = manual > 0 ? manual : await usdtInr()
            }
            return GPEntry(date: Date(), snap: s, message: nil, rate: r)
        } catch {
            return GPEntry(date: Date(), snap: nil, message: "Cannot reach the bot. Is Tailscale on?", rate: rate)
        }
    }
}

// MARK: - Rupee rate (the same CoinGecko USDT price the dashboard uses; kept for 6 hours, the old one is used if the lookup fails)

func usdtInr() async -> Double {
    let d = UserDefaults.standard
    let cached = d.double(forKey: "gp_inr"), at = d.double(forKey: "gp_inr_at")
    if cached > 0 && Date().timeIntervalSince1970 - at < 6 * 3600 { return cached }
    if let u = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=tether&vs_currencies=inr") {
        var r = URLRequest(url: u)
        r.timeoutInterval = 8
        if let (data, _) = try? await URLSession.shared.data(for: r),
           let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let t = j["tether"] as? [String: Any], let v = t["inr"] as? Double, v > 0 {
            d.set(v, forKey: "gp_inr")
            d.set(Date().timeIntervalSince1970, forKey: "gp_inr_at")
            return v
        }
    }
    return cached
}

// MARK: - Formatting

private let green = Color(red: 0.39, green: 0.61, blue: 0.50)
private let red = Color(red: 0.81, green: 0.45, blue: 0.48)
private let gold = Color(red: 0.80, green: 0.68, blue: 0.32)

private func money(_ v: Double?, _ e: GPEntry, signed: Bool = false, compact: Bool = false) -> String {
    guard let v = v else { return "\u{2013}" }
    let inr = e.rate > 0 || (e.snap?.ccy ?? "") == "INR"
    let x = e.rate > 0 ? v * e.rate : v
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = 0
    if inr { f.locale = Locale(identifier: "en_IN") }
    let a = abs(x)
    var body: String
    if compact && a >= 100_000 {
        if inr {
            body = a >= 10_000_000 ? String(format: "%.1fCr", a / 10_000_000) : String(format: "%.1fL", a / 100_000)
        } else {
            body = a >= 1_000_000 ? String(format: "%.1fM", a / 1_000_000) : String(format: "%.0fK", a / 1_000)
        }
    } else {
        body = f.string(from: NSNumber(value: a)) ?? "\(Int(a))"
    }
    let sym = inr ? "\u{20B9}" : ((e.snap?.ccy ?? "USD") == "USD" ? "$" : (e.snap?.ccy ?? "") + " ")
    let sign = x < 0 ? "\u{2212}" : (signed && x > 0 ? "+" : "")
    return sign + sym + body
}

private func valueColor(_ v: Double?) -> Color {
    guard let v = v else { return .secondary }
    return v > 0.5 ? green : (v < -0.5 ? red : .secondary)
}

// MARK: - Views

struct GPView: View {
    @Environment(\.widgetFamily) private var family
    let e: GPEntry

    var body: some View {
        Group {
            if let s = e.snap {
                switch family {
                case .accessoryInline: inline(s)
                case .accessoryCircular: circular(s)
                case .accessoryRectangular: rectangular(s)
                case .systemLarge: large(s)
                case .systemMedium: medium(s)
                default: small(s)
                }
            } else {
                note
            }
        }
        .containerBackground(.black, for: .widget)
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GoldPilot").font(.caption.weight(.semibold)).foregroundStyle(gold)
            Text(e.message ?? "No data").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func header(_ s: Snap) -> some View {
        HStack(spacing: 6) {
            Text("GoldPilot").font(.caption2.weight(.semibold)).foregroundStyle(gold)
            if (s.mode ?? "DEMO") != "DEMO" { Text(s.mode ?? "").font(.caption2.weight(.bold)).foregroundStyle(red) }
            Spacer(minLength: 0)
            if s.algo == false { Text("OFF").font(.caption2.weight(.bold)).foregroundStyle(red) }
        }
    }

    private func small(_ s: Snap) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            header(s)
            Text(money(s.equity, e)).font(.system(size: 24, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
            Text("today").font(.caption2).foregroundStyle(.secondary)
            Text(money(s.today, e, signed: true)).font(.headline).foregroundStyle(valueColor(s.today)).minimumScaleFactor(0.7).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text("\(s.open ?? 0) open").font(.caption2).foregroundStyle(.secondary)
                Text(money(s.floating, e, signed: true, compact: true)).font(.caption2.weight(.semibold)).foregroundStyle(valueColor(s.floating)).minimumScaleFactor(0.6).lineLimit(1)
            }
        }
    }

    private func medium(_ s: Snap) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Equity").font(.caption2).foregroundStyle(.secondary)
                    Text(money(s.equity, e)).font(.system(size: 32, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    Text("Balance " + money(s.balance, e)).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.7).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Today").font(.caption2).foregroundStyle(.secondary)
                    Text(money(s.today, e, signed: true)).font(.title2.weight(.semibold)).foregroundStyle(valueColor(s.today)).minimumScaleFactor(0.6).lineLimit(1)
                    Text("7 days " + money(s.week, e, signed: true, compact: true)).font(.caption).foregroundStyle(valueColor(s.week)).minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack {
                stat("Open", "\(s.open ?? 0) trades")
                Spacer(minLength: 0)
                stat("Floating", money(s.floating, e, signed: true), valueColor(s.floating))
                Spacer(minLength: 0)
                stat("Could lose", (s.risk_loss ?? 0) > 0 ? money(s.risk_loss, e) : "nothing")
            }
        }
    }

    private func large(_ s: Snap) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(s)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Equity").font(.caption).foregroundStyle(.secondary)
                    Text(money(s.equity, e)).font(.system(size: 38, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    Text("Balance " + money(s.balance, e)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Today").font(.caption).foregroundStyle(.secondary)
                    Text(money(s.today, e, signed: true)).font(.title.weight(.semibold)).foregroundStyle(valueColor(s.today)).minimumScaleFactor(0.6).lineLimit(1)
                    Text("7 days " + money(s.week, e, signed: true, compact: true)).font(.caption).foregroundStyle(valueColor(s.week))
                }
            }
            HStack {
                stat("Open", "\(s.open ?? 0) trades")
                Spacer(minLength: 0)
                stat("Floating", money(s.floating, e, signed: true), valueColor(s.floating))
                Spacer(minLength: 0)
                stat("Lots", String(format: "%.2f", s.lots ?? 0))
                Spacer(minLength: 0)
                stat("Could lose", (s.risk_loss ?? 0) > 0 ? money(s.risk_loss, e) : "nothing")
            }
            Divider().overlay(Color.white.opacity(0.15))
            if let rows = s.trades, !rows.isEmpty {
                VStack(spacing: 6) {
                    ForEach(Array(rows.prefix(6).enumerated()), id: \.offset) { _, t in
                        HStack(spacing: 6) {
                            Text((t.d ?? "") == "BUY" ? "\u{25B2}" : "\u{25BC}").font(.caption2).foregroundStyle((t.d ?? "") == "BUY" ? green : red)
                            Text(t.n ?? "").font(.caption).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(String(format: "%.2f", t.l ?? 0)).font(.caption2).foregroundStyle(.secondary)
                            Text(money(t.f, e, signed: true, compact: true)).font(.caption.weight(.semibold)).foregroundStyle(valueColor(t.f)).frame(minWidth: 64, alignment: .trailing)
                        }
                    }
                }
            } else {
                Text("No open trades").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("Updated " + Date(timeIntervalSince1970: s.t ?? Date().timeIntervalSince1970).formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func stat(_ k: String, _ v: String, _ c: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(k).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.subheadline.weight(.semibold)).foregroundStyle(c).minimumScaleFactor(0.6).lineLimit(1)
        }
    }

    // Lock screen
    private func rectangular(_ s: Snap) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("GoldPilot").font(.caption2.weight(.semibold))
            Text("Today " + money(s.today, e, signed: true, compact: true)).font(.headline).privacySensitive()
            Text("Open " + money(s.floating, e, signed: true, compact: true) + " \u{00B7} \(s.open ?? 0) trades").font(.caption2).privacySensitive()
        }
    }

    private func circular(_ s: Snap) -> some View {
        VStack(spacing: 0) {
            Text("\(s.open ?? 0)").font(.title3.weight(.bold))
            Text("open").font(.system(size: 9))
        }
    }

    private func inline(_ s: Snap) -> some View {
        Text("Today " + money(s.today, e, signed: true, compact: true) + " \u{00B7} open " + money(s.floating, e, signed: true, compact: true))
    }
}

// MARK: - The widget

struct GoldPilotWidget: Widget {
    let kind = "GoldPilotWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: GoldPilotConfig.self, provider: GPProvider()) { entry in
            GPView(e: entry)
        }
        .configurationDisplayName("GoldPilot")
        .description("Equity, today's profit and open trades.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main
struct GoldPilotWidgetBundle: WidgetBundle {
    var body: some Widget {
        GoldPilotWidget()
    }
}
