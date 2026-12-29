import StrikeCore
import SwiftUI

struct ResultsView: View {
    let room: RoomSession
    let result: MatchResult
    @Environment(AppModel.self) private var app
    @State private var isRevealed = false
    /// Level before and after this match; nil when it does not count.
    @State private var levels: (before: CareerLevel, after: CareerLevel)?

    @State private var pay: [(title: String, coins: Int)] = []
    @State private var credited = 0

    private var isVictory: Bool { room.playerID.map(result.isVictory) ?? false }

    var body: some View {
        ScreenScaffold(title: headline) {
            Text(result.playedDuration.clockText).font(.numeric(20)).foregroundStyle(Palette.muted)
        } content: {
            VStack(spacing: ui(10)) {
                summary
                HStack(alignment: .top, spacing: ui(12)) {
                    table.padding(ui(14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).panel()
                    ScrollView { personal }.scrollIndicators(.hidden)
                        .padding(ui(14)).frame(width: ui(250)).frame(maxHeight: .infinity).panel()
                }
                actions
            }
        }
        .onAppear(perform: reveal)
    }

    private var isDuel: Bool { result.mode == .duel }

    private var headline: String {
        if result.outcome == .draw { return "DRAW" }
        return isVictory ? "VICTORY" : "DEFEAT"
    }

    private var winnerText: String {
        switch result.outcome {
        case .player(let id): "\(name(id)) WINS"
        case .team(let team): "TEAM \(team.displayName) WINS"
        case .draw: "NO WINNER"
        }
    }

    private var summary: some View {
        HStack(spacing: ui(18)) {
            Text(winnerText).font(.display(30, weight: .black)).foregroundStyle(isVictory ? Palette.amber : Palette.warmWhite)
            if result.mode.isTeamBased {
                Text("\(Text("\(result.alphaScore)").foregroundStyle(Team.alpha.color)) : \(Text("\(result.bravoScore)").foregroundStyle(Team.bravo.color))")
                    .font(.numeric(28))
            }
            Spacer()
            if room.isSimulation { SimulationBadge() }
            if let mvp = result.mvp {
                HStack(spacing: ui(6)) {
                    GameIconView(icon: .star).frame(width: ui(18), height: ui(18))
                    Text("MVP \(name(mvp))").font(.display(18))
                }
                .foregroundStyle(Palette.amber)
            }
        }
        .opacity(isRevealed ? 1 : 0)
    }

    private var table: some View {
        ScrollView {
            Grid(alignment: .trailing, horizontalSpacing: ui(14), verticalSpacing: ui(9)) {
                GridRow {
                    Text("PLAYER").gridColumnAlignment(.leading)
                    ForEach(["ELIM", "OUT", "ASSIST", "HIT", "DEALT", isDuel ? "ROUNDS" : "STREAK"], id: \.self) { Text($0) }
                }
                .font(.label(12)).foregroundStyle(Palette.muted)
                ForEach(Array(result.ranking.enumerated()), id: \.element.id) { index, player in
                    GridRow {
                        HStack(spacing: ui(9)) {
                            Text("\(index + 1)").font(.numeric(18)).foregroundStyle(Palette.muted).frame(width: ui(18))
                            Rectangle().fill(result.mode.isTeamBased ? player.team.color : player.accent.color).frame(width: ui(4), height: ui(20))
                            Text(player.nickname).font(.display(18)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        Text("\(player.stats.eliminations)")
                        Text("\(player.stats.deaths)")
                        Text("\(player.stats.assists)")
                        Text(player.stats.accuracy.formatted(.percent.precision(.fractionLength(0))))
                        Text("\(player.stats.damageDealt)")
                        Text("\(isDuel ? player.roundWins : player.stats.bestStreak)")
                    }
                    .font(.numeric(17))
                    .foregroundStyle(player.id == room.playerID ? Palette.amber : Palette.warmWhite)
                    .opacity(isRevealed ? 1 : 0)
                    .offset(x: isRevealed || app.settings.reducedMotion ? 0 : -24)
                    .animation(.easeOut(duration: 0.3).delay(0.12 * Double(index)), value: isRevealed)
                }
            }
        }
    }

    /// Awards, experience and what became of the player's shots.
    private var personal: some View {
        VStack(alignment: .leading, spacing: ui(9)) {
            if let levels {
                LevelBadge(level: levels.after)
                HStack {
                    Text("+\(levels.after.experience - levels.before.experience) XP").font(.numeric(18)).foregroundStyle(Palette.amber)
                    Spacer()
                    if levels.after.level > levels.before.level { Text("LEVEL UP").font(.display(16)).foregroundStyle(Palette.success) }
                }
                Rectangle().fill(Palette.line).frame(height: 1)
            }
            if !pay.isEmpty {
                HStack {
                    CoinLabel(coins: credited, size: 20)
                    Spacer()
                    if room.isSimulation { Text("BOTS PAY A QUARTER").font(.label(11)).foregroundStyle(Palette.muted) }
                }
                ForEach(pay, id: \.title) { StatRow(label: $0.title, value: "+\($0.coins)", tint: Palette.amber) }
                Rectangle().fill(Palette.line).frame(height: 1)
            }
            ForEach(result.awards, id: \.award) { item in
                HStack(spacing: ui(9)) {
                    GameIconView(icon: .star).frame(width: ui(15), height: ui(15)).foregroundStyle(Palette.amber)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.award.displayName).font(.label(12)).foregroundStyle(Palette.muted)
                        Text(name(item.player)).font(.display(16)).lineLimit(1)
                    }
                    Spacer(minLength: ui(6))
                    Text(item.detail).font(.label(12, weight: .bold))
                }
                .foregroundStyle(item.player == room.playerID ? Palette.amber : Palette.warmWhite)
                .accessibilityElement(children: .combine)
            }
            if app.shotLog.fired > 0 {
                Rectangle().fill(Palette.line).frame(height: 1)
                StatRow(label: "YOUR SHOTS", value: "\(app.shotLog.fired)")
                StatRow(label: "ON TARGET", value: "\(app.shotLog.onTarget)", tint: Palette.success)
                ForEach(app.shotLog.reasons, id: \.title) { StatRow(label: $0.title, value: "\($0.count)", tint: Palette.muted) }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: ui(12)) {
            TacticalButton("MAIN MENU", role: .quiet) { app.leaveRoom() }
            if room.isHost {
                TacticalButton("LOBBY & LOADOUT", icon: .loadout) { room.returnToLobby() }
                TacticalButton("PLAY AGAIN", icon: .reload, role: .primary) { room.startMatch() }.disabled(room.hostProblem != nil)
            } else {
                Text("The host starts the next match or reopens the lobby").font(.label(15, weight: .medium)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
            }
        }
    }

    private func name(_ id: PlayerID) -> String { result.ranking.first { $0.id == id }?.nickname ?? "?" }

    private func reveal() {
        guard !isRevealed else { return }
        app.audio.play(isVictory ? .victory : .defeat)
        if isVictory { app.haptics.play(.victory) }
        if let id = room.playerID, !room.isSimulation {
            let before = app.store.career().level
            app.store.record(result, for: id)
            levels = (before, app.store.career().level)
        }
        if let state = result.ranking.first(where: { $0.id == room.playerID }) {
            pay = CoinRule.match(state.stats, isVictory: isVictory, duration: result.playedDuration, isAgainstBots: room.isSimulation)
            credited = app.earn(pay.reduce(0) { $0 + $1.coins }, isAgainstBots: room.isSimulation)
        }
        withAnimation(.easeOut(duration: 0.4)) { isRevealed = true }
    }
}
