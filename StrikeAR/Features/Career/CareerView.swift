import StrikeCore
import SwiftUI

/// Level, totals and past matches. Everything stays on this device.
struct CareerView: View {
    @Environment(AppModel.self) private var app
    @State private var career = CareerSummary()
    @State private var matches: [MatchRecord] = []

    var body: some View {
        ScreenScaffold(title: "CAREER", onBack: { app.route = .menu }) {
            HStack(alignment: .top, spacing: ui(14)) {
                ScrollView {
                    VStack(alignment: .leading, spacing: ui(10)) {
                        LevelBadge(level: career.level)
                        Rectangle().fill(Palette.line).frame(height: 1)
                        StatRow(label: "MATCHES", value: "\(career.matches)")
                        StatRow(label: "WINS", value: "\(career.wins)")
                        StatRow(label: "ELIMINATIONS", value: "\(career.eliminations)")
                        StatRow(label: "ELIMINATIONS PER DEATH", value: ratio)
                        StatRow(label: "ACCURACY", value: career.accuracy.formatted(.percent.precision(.fractionLength(0))))
                        StatRow(label: "RAIDS CLEARED", value: "\(app.progress.raidsCleared)")
                        StatRow(label: "BEST STREAK", value: "\(career.bestStreak)")
                    }
                }
                .padding(ui(16)).frame(width: ui(300)).frame(maxHeight: .infinity).panel()
                history.padding(ui(14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).panel()
            }
        }
        .onAppear {
            career = app.store.career()
            matches = app.store.recentMatches()
        }
    }

    private var ratio: String {
        guard career.matches > 0 else { return "–" }
        return (Double(career.eliminations) / Double(max(1, career.deaths))).formatted(.number.precision(.fractionLength(1)))
    }

    @ViewBuilder
    private var history: some View {
        if matches.isEmpty {
            VStack(spacing: ui(10)) {
                GameIconView(icon: .star).frame(width: ui(34), height: ui(34)).foregroundStyle(Palette.muted)
                Text("NO MATCHES YET").font(.display(20))
                Text("Play a match with friends and it shows up here. Matches against bots do not count.")
                    .font(.label(14, weight: .medium)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: ui(7)) {
                    ForEach(matches) { match in
                        HStack(spacing: ui(12)) {
                            Rectangle().fill(match.isVictory ? Palette.amber : Palette.line).frame(width: ui(4), height: ui(30))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(match.mode?.displayName ?? "MATCH").font(.display(16)).lineLimit(1)
                                Text(match.playedAt.formatted(date: .abbreviated, time: .shortened)).font(.label(12)).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            figure("\(match.eliminations)–\(match.deaths)", "E–D")
                            figure(match.accuracy.formatted(.percent.precision(.fractionLength(0))), "HIT")
                            figure("+\(match.experience)", "XP")
                        }
                        .padding(.horizontal, ui(10)).frame(minHeight: ui(46)).background(Palette.obsidian.opacity(0.5))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.numeric(17))
            Text(label).font(.label(11)).foregroundStyle(Palette.muted)
        }
        .frame(width: ui(64))
    }
}

struct LevelBadge: View {
    let level: CareerLevel

    var body: some View {
        HStack(spacing: ui(12)) {
            Text("\(level.level)").font(.numeric(26)).foregroundStyle(Palette.obsidian).frame(width: ui(46), height: ui(46))
                .background(ChamferedRectangle(cut: ui(9)).fill(Palette.amber))
            VStack(alignment: .leading, spacing: ui(4)) {
                Text(level.title).font(.display(18)).foregroundStyle(Palette.amber)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Palette.graphite)
                        Rectangle().fill(Palette.amber).frame(width: proxy.size.width * level.progress).animation(.settle, value: level.progress)
                    }
                }
                .frame(height: ui(5))
                Text("\(level.toNextLevel) XP TO LEVEL \(level.level + 1)").font(.label(11)).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Level \(level.level), \(level.title), \(level.toNextLevel) experience to the next level")
    }
}
