import StrikeCore
import SwiftUI

struct ResultsView: View {
    let room: RoomSession
    let result: MatchResult
    @Environment(AppModel.self) private var app
    @State private var isRevealed = false

    private var isVictory: Bool { room.playerID.map(result.isVictory) ?? false }

    var body: some View {
        ScreenScaffold(title: headline) {
            Text(result.playedDuration.clockText).font(.numeric(20)).foregroundStyle(Palette.muted)
        } content: {
            VStack(spacing: ui(12)) {
                summary
                table.padding(ui(14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).panel()
                actions
            }
        }
        .onAppear(perform: reveal)
    }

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
            Grid(alignment: .trailing, horizontalSpacing: ui(20), verticalSpacing: ui(9)) {
                GridRow {
                    Text("PLAYER").gridColumnAlignment(.leading)
                    ForEach(["ELIM", "DEATHS", "ASSISTS", "ACC", "DEALT", "TAKEN"], id: \.self) { Text($0) }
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
                        Text("\(player.stats.damageReceived)")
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

    private var actions: some View {
        HStack(spacing: ui(12)) {
            TacticalButton("MAIN MENU", role: .quiet) { app.leaveRoom() }
            if room.isHost {
                // Loadouts are changed in the lobby.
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
        if let id = room.playerID, !room.isSimulation { app.store.record(result, for: id) }
        withAnimation(.easeOut(duration: 0.4)) { isRevealed = true }
    }
}
