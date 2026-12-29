import StrikeCore
import SwiftUI

/// Rounds won so far, as marks. With more than two players only the round and the target.
struct RoundScore: View {
    let room: RoomSession

    var body: some View {
        if let snapshot = room.snapshot {
            let players = snapshot.players.filter { !$0.hasForfeited }
            if players.count == 2, let me = players.first(where: { $0.id == room.playerID }), let other = players.first(where: { $0.id != room.playerID }) {
                HStack(spacing: ui(8)) {
                    marks(me.roundWins, of: snapshot.config.roundsToWin, Palette.friendly)
                    Text("\(snapshot.round)").foregroundStyle(Palette.muted)
                    marks(other.roundWins, of: snapshot.config.roundsToWin, Palette.damage).scaleEffect(x: -1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Round \(snapshot.round), you \(me.roundWins), \(other.nickname) \(other.roundWins)")
            } else {
                Text("ROUND \(snapshot.round) · FIRST TO \(snapshot.config.roundsToWin)").foregroundStyle(Palette.muted)
            }
        }
    }

    /// Fills up towards the middle.
    private func marks(_ won: Int, of total: Int, _ color: Color) -> some View {
        HStack(spacing: ui(4)) {
            ForEach((0..<total).reversed(), id: \.self) { i in
                Rectangle().fill(i < won ? color : Palette.obsidian.opacity(0.6)).frame(width: ui(11), height: ui(11))
                    .overlay(Rectangle().strokeBorder(color.opacity(0.7), lineWidth: 1)).rotationEffect(.degrees(45))
                    .animation(.snap, value: won)
            }
        }
        .padding(.horizontal, ui(2))
    }
}

/// How a round ended and what it brought.
struct RoundBanner: View {
    let room: RoomSession
    let winner: PlayerID?
    let earned: Int

    private var isMine: Bool { winner != nil && winner == room.playerID }

    var body: some View {
        VStack(spacing: ui(8)) {
            Text(winner == nil ? "ROUND DRAWN" : isMine ? "ROUND WON" : "ROUND LOST").font(.display(40, weight: .black))
                .foregroundStyle(winner == nil ? Palette.warmWhite : isMine ? Palette.amber : Palette.damage)
                .transition(.scale(scale: 1.4).combined(with: .opacity))
            if let winner, !isMine, (room.snapshot?.players.count ?? 0) > 2, let name = room.snapshot?.player(winner)?.nickname {
                Text("\(name) TAKES IT").font(.display(18))
            }
            RoundScore(room: room).font(.numeric(20)).scaleEffect(1.3).padding(.vertical, ui(6))
            CountingText(value: max(0, earned), prefix: "+$").font(.numeric(26)).foregroundStyle(Palette.success)
        }
        .padding(.horizontal, ui(40)).padding(.vertical, ui(18)).panel(opacity: 0.85)
        .shadow(color: .black, radius: ui(6)).allowsHitTesting(false)
        .entrance(0, y: 20)
        .accessibilityIdentifier("ROUND OVER")
    }
}

/// Buying gear between the rounds of a duel.
struct ShopView: View {
    let room: RoomSession
    let controller: MatchController
    @Environment(AppModel.self) private var app

    private static let weapons = WeaponCatalog.standard.all.filter { $0.id != .p12 }.sorted { ShopItem.weapon($0.id).price < ShopItem.weapon($1.id).price }

    var body: some View {
        if let me = room.localState, let snapshot = room.snapshot {
            VStack(spacing: ui(9)) {
                header(me, snapshot)
                HStack(alignment: .top, spacing: ui(10)) {
                    Grid(horizontalSpacing: ui(6), verticalSpacing: ui(6)) {
                        ForEach(0..<3, id: \.self) { row in
                            GridRow { ForEach(Self.weapons.dropFirst(row * 3).prefix(3)) { weaponCard($0, me) } }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        VStack(alignment: .leading, spacing: ui(5)) {
                            gearRow("ARMOUR", "+\(DuelRule.armor)", .armor, .armor, me, isOwned: me.armor >= DuelRule.armor)
                            if snapshot.config.allowsGadgets {
                                ForEach(GadgetID.allCases, id: \.self) { gadget in
                                    gearRow(gadget.count > 1 ? "\(gadget.name) ×\(gadget.count)" : gadget.name, nil, gadget.icon, .gadget(gadget), me,
                                            isOwned: me.loadout.gadget == gadget && me.gadgets >= gadget.count)
                                }
                            }
                            Text("SKILL · FREE").font(.label(11, weight: .bold)).foregroundStyle(Palette.muted).padding(.top, ui(2))
                            Grid(horizontalSpacing: ui(5), verticalSpacing: ui(5)) {
                                ForEach(0..<2, id: \.self) { row in
                                    GridRow { ForEach(SkillID.allCases.dropFirst(row * 3).prefix(3), id: \.self) { skillButton($0, me) } }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden).frame(width: ui(220))
                }
                TacticalButton(me.isDoneShopping ? "WAITING FOR THE OTHERS" : "READY", icon: .check, role: me.isDoneShopping ? .standard : .primary, height: 42) {
                    room.setDoneShopping(!me.isDoneShopping)
                }
            }
            .padding(ui(14)).frame(maxWidth: ui(700), maxHeight: ui(420)).panel(opacity: 0.93, cut: 16)
            .padding(.vertical, ui(6))
            .entrance(0, y: 26)
        }
    }

    private func header(_ me: PlayerState, _ snapshot: MatchSnapshot) -> some View {
        HStack(spacing: ui(14)) {
            Text("ROUND \(snapshot.round)").font(.display(24, weight: .black)).foregroundStyle(Palette.amber)
            RoundScore(room: room).font(.numeric(15))
            Spacer()
            if room.isSimulation { SimulationBadge() }
            Spacer()
            Text("$\(me.cash)").font(.numeric(24)).foregroundStyle(Palette.success).contentTransition(.numericText())
                .animation(.easeOut(duration: 0.25), value: me.cash).accessibilityLabel("Cash \(me.cash)").accessibilityIdentifier("CASH")
            Text("\(controller.secondsLeft)").font(.numeric(24)).foregroundStyle(controller.secondsLeft <= 5 ? Palette.damage : Palette.warmWhite)
                .contentTransition(.numericText(countsDown: true)).pops(controller.secondsLeft <= 5 ? controller.secondsLeft : 99)
                .frame(width: ui(36), alignment: .trailing).accessibilityLabel("\(controller.secondsLeft) seconds left")
            // The panel covers the one at the top of the screen.
            HUDButton(icon: .pause, label: "Pause") { room.requestPause() }.scaleEffect(0.7).frame(width: ui(42), height: ui(36))
        }
    }

    // MARK: Items

    private func isBought(_ item: ShopItem, _ me: PlayerState) -> Bool { me.purchases.contains(item) }

    /// What the player would have to add, with the money for a replaced item back.
    private func canAfford(_ item: ShopItem, _ me: PlayerState) -> Bool {
        let returned = me.purchases.filter { $0.replaces(item) }.reduce(0) { $0 + $1.price }
        return me.cash + returned >= item.price
    }

    private func price(_ item: ShopItem, _ me: PlayerState, isOwned: Bool) -> some View {
        Group {
            if isBought(item, me) { Text("RETURN") } else if isOwned { Text("OWNED") } else { Text("$\(item.price)") }
        }
        .font(.label(12, weight: .heavy))
        .foregroundStyle(isBought(item, me) ? Palette.obsidian : isOwned ? Palette.muted : canAfford(item, me) ? Palette.success : Palette.damage)
    }

    private func weaponCard(_ weapon: WeaponDefinition, _ me: PlayerState) -> some View {
        let item = ShopItem.weapon(weapon.id), isOwned = me.loadout.weapons.contains(weapon.id)
        return Button { controller.buy(item) } label: {
            VStack(spacing: ui(4)) {
                WeaponThumbnail(id: weapon.id).frame(maxHeight: ui(50))
                HStack(spacing: ui(4)) {
                    Text(weapon.name).font(.label(13, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    price(item, me, isOwned: isOwned)
                }
            }
            .padding(.horizontal, ui(8)).padding(.vertical, ui(5)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isBought(item, me) ? .primary : .quiet))
        .disabled(isOwned && !isBought(item, me) || !isOwned && !canAfford(item, me))
        .accessibilityLabel("\(weapon.name), \(item.price) dollars").accessibilityIdentifier("SHOP \(weapon.name)")
        .accessibilityAddTraits(isBought(item, me) ? .isSelected : [])
    }

    private func gearRow(_ title: String, _ detail: String?, _ icon: GameIcon, _ item: ShopItem, _ me: PlayerState, isOwned: Bool) -> some View {
        Button { controller.buy(item) } label: {
            HStack(spacing: ui(9)) {
                GameIconView(icon: icon).frame(width: ui(17), height: ui(17))
                Text(title).font(.display(16)).lineLimit(1)
                if let detail { Text(detail).font(.label(10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).opacity(0.7) }
                Spacer(minLength: 0)
                price(item, me, isOwned: isOwned)
            }
            .padding(.horizontal, ui(10)).frame(maxWidth: .infinity, minHeight: ui(35)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isBought(item, me) ? .primary : .quiet))
        .disabled(isOwned && !isBought(item, me) || !isOwned && !canAfford(item, me))
        .accessibilityIdentifier("SHOP \(title)").accessibilityAddTraits(isBought(item, me) ? .isSelected : [])
    }

    private func skillButton(_ skill: SkillID, _ me: PlayerState) -> some View {
        let isSelected = me.loadout.skill == skill
        return Button {
            guard !isSelected else { return }
            app.audio.play(skill.cue, gain: 0.5)
            room.buy(.skill(skill))
        } label: {
            VStack(spacing: ui(2)) {
                GameIconView(icon: skill.icon).frame(width: ui(17), height: ui(17))
                Text(skill.name).font(.label(9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: ui(40)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
        .accessibilityIdentifier("SHOP \(skill.name)").accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
