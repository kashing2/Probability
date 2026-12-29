import StrikeCore
import SwiftUI
import UIKit

/// Side view rendered from the 3D model, muzzle to the right.
struct WeaponThumbnail: View {
    let id: WeaponID

    /// The pictures are plain files. `Image(_:)` only finds asset catalogs and would show nothing.
    static func picture(_ id: WeaponID) -> UIImage? { UIImage(named: "thumb_\(id.rawValue)") }

    var body: some View {
        if let picture = Self.picture(id) {
            Image(uiImage: picture).resizable().scaledToFit().accessibilityHidden(true)
        }
    }
}

enum LoadoutSlot: Hashable { case primary, secondary, skill }

extension Loadout {
    /// The skill has no weapon of its own and shows the primary one.
    subscript(slot: LoadoutSlot) -> WeaponID { slot == .secondary ? secondary : primary }

    /// Choosing the other slot's weapon swaps the two.
    func equipping(_ id: WeaponID, in slot: LoadoutSlot) -> Loadout {
        var new = self
        switch slot {
        case .primary:
            if id == secondary { new.secondary = primary }
            new.primary = id
        case .secondary:
            if id == primary { new.primary = secondary }
            new.secondary = id
        case .skill: break
        }
        return new
    }
}

/// All weapons by class, top to bottom.
struct WeaponList: View {
    let selected: WeaponID
    let onSelect: (WeaponID) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: ui(6)) {
                    ForEach(WeaponClass.allCases, id: \.self) { group in
                        Text(group.displayName).font(.label(12)).foregroundStyle(Palette.muted).padding(.top, ui(4))
                        ForEach(WeaponCatalog.standard.all.filter { $0.weaponClass == group }) { row($0).id($0.id) }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
    }

    private func row(_ weapon: WeaponDefinition) -> some View {
        let isSelected = weapon.id == selected
        return Button { onSelect(weapon.id) } label: {
            HStack {
                Text(weapon.name).font(.display(19))
                Spacer()
                WeaponThumbnail(id: weapon.id).frame(width: ui(100), height: ui(40))
            }
            .padding(.horizontal, ui(14)).frame(maxWidth: .infinity, minHeight: ui(46)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
        .accessibilityLabel("\(weapon.name), \(weapon.weaponClass.displayName)")
        .accessibilityIdentifier(weapon.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Compact choice for between lives.
struct WeaponStrip: View {
    @Binding var loadout: Loadout
    @State private var slot = LoadoutSlot.primary
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: ui(8)) {
            HStack(spacing: ui(12)) {
                Text("NEXT LIFE").font(.label(13, weight: .bold)).foregroundStyle(Palette.muted)
                SegmentPicker(options: [(LoadoutSlot.primary, "PRIMARY"), (.secondary, "SECONDARY")], selection: $slot)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: ui(6)) { ForEach(WeaponCatalog.standard.all) { card($0).id($0.id) } }
                }
                .scrollIndicators(.hidden)
                .onChange(of: slot, initial: true) { proxy.scrollTo(loadout[slot], anchor: .center) }
            }
        }
    }

    private func card(_ weapon: WeaponDefinition) -> some View {
        let isSelected = loadout[slot] == weapon.id
        return Button {
            app.audio.play(.weaponSwitch)
            loadout = loadout.equipping(weapon.id, in: slot)
        } label: {
            VStack(spacing: 0) {
                WeaponThumbnail(id: weapon.id).frame(width: ui(100), height: ui(40))
                Text(weapon.name).font(.label(13, weight: .bold))
            }
            .padding(.horizontal, ui(8)).padding(.vertical, ui(5)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
        .accessibilityLabel(weapon.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The armory with turning models. Used from the menu, before a raid and inside the lobby.
struct ArmoryView: View {
    private enum Page: Hashable { case stats, parts, paint }

    @Binding var loadout: Loadout
    @State var slot = LoadoutSlot.primary
    /// Skills work differently against machines.
    var isForRaid = false
    let onClose: () -> Void
    @State private var page = Page.stats
    @Environment(AppModel.self) private var app

    private var weapon: WeaponID { loadout[slot] }

    var body: some View {
        ZStack {
            WeaponShowcase(weapon: weapon, fitting: loadout[fitting: weapon], finish: app.progress.finish(of: weapon), reducedMotion: app.settings.reducedMotion)
                .ignoresSafeArea()
            LinearGradient(colors: [Palette.obsidian.opacity(0.9), .clear, Palette.obsidian.opacity(0.85)], startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea().allowsHitTesting(false)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(9)) {
                    HStack(spacing: ui(12)) {
                        Button {
                            app.audio.play(.menuBack)
                            onClose()
                        } label: { GameIconView(icon: .back).frame(width: ui(18), height: ui(18)).frame(width: ui(44), height: ui(44)) }
                            .buttonStyle(TacticalButtonStyle(role: .quiet)).accessibilityLabel("Back").accessibilityIdentifier("BACK")
                        Text("LOADOUT").font(.display(28))
                        Spacer(minLength: 0)
                        CoinLabel(coins: app.progress.coins)
                    }
                    SegmentPicker(options: [(LoadoutSlot.primary, "PRIMARY"), (.secondary, "SECOND"), (.skill, "GEAR")], selection: $slot)
                    if slot == .skill {
                        GearList(loadout: $loadout, showsGadgets: !isForRaid)
                    } else {
                        WeaponList(selected: weapon) { id in
                            app.audio.play(.weaponSwitch)
                            loadout = loadout.equipping(id, in: slot)
                        }
                    }
                }
                .frame(width: ui(262))
                Spacer()
                VStack(spacing: ui(9)) {
                    if slot == .skill {
                        ScrollView { SkillDetails(skill: loadout.skill, gadget: loadout.gadget, isForRaid: isForRaid) }.scrollIndicators(.hidden)
                    } else {
                        SegmentPicker(options: [(Page.stats, "STATS"), (.parts, "MODS"), (.paint, "PAINT")], selection: $page)
                        switch page {
                        case .stats: ScrollView { WeaponDetails(weapon: loadout.definition(of: weapon)) }.scrollIndicators(.hidden)
                        case .parts: AttachmentShop(fitting: Binding(get: { loadout[fitting: weapon] }, set: { loadout[fitting: weapon] = $0 }))
                        case .paint: PaintShop(weapon: weapon)
                        }
                    }
                }
                .frame(width: ui(262))
            }
            .padding(.vertical, ui(14)).padding(.horizontal, ui(20))
        }
    }
}

private struct GearList: View {
    @Binding var loadout: Loadout
    let showsGadgets: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ui(6)) {
                if showsGadgets {
                    title("THROWABLE")
                    ForEach(GadgetID.allCases, id: \.self) { gadget in
                        row(gadget.count > 1 ? "\(gadget.name) ×\(gadget.count)" : gadget.name, gadget.icon, isSelected: gadget == loadout.gadget) {
                            app.audio.play(.bounce)
                            loadout.gadget = gadget
                        }
                    }
                    title("SKILL")
                }
                ForEach(SkillID.allCases, id: \.self) { skill in
                    row(skill.name, skill.icon, isSelected: skill == loadout.skill) {
                        app.audio.play(skill.cue, gain: 0.6)
                        loadout.skill = skill
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func title(_ text: String) -> some View { Text(text).font(.label(12)).foregroundStyle(Palette.muted).padding(.top, ui(4)) }

    private func row(_ name: String, _ icon: GameIcon, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: ui(12)) {
                GameIconView(icon: icon).frame(width: ui(22), height: ui(22))
                Text(name).font(.display(19))
                Spacer()
            }
            .padding(.horizontal, ui(14)).frame(maxWidth: .infinity, minHeight: ui(46)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
        .accessibilityIdentifier(name).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SkillDetails: View {
    let skill: SkillID
    let gadget: GadgetID
    let isForRaid: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            if !isForRaid {
                HStack(spacing: ui(9)) {
                    GameIconView(icon: gadget.icon).frame(width: ui(24), height: ui(24)).foregroundStyle(Palette.amber)
                    Text(gadget.name).font(.display(22, weight: .black))
                }
                Text(gadget.summary).font(.label(14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Text("Hold the button to aim, let go to throw.").font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
                Rectangle().fill(Palette.line).frame(height: 1)
            }
            GameIconView(icon: skill.icon).frame(width: ui(42), height: ui(42)).foregroundStyle(Palette.friendly)
            Text(skill.name).font(.display(30, weight: .black))
            section("MATCH", skill.summary, isFirst: !isForRaid)
            section("RAID", skill.raidSummary, isFirst: isForRaid)
            Rectangle().fill(Palette.line).frame(height: 1)
            Text("Charges by itself in \(Int(skill.chargeTime)) seconds, faster when you hit.").font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(ui(16)).panel()
    }

    private func section(_ title: String, _ text: String, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: ui(2)) {
            Text(title).font(.label(12, weight: .bold)).foregroundStyle(isFirst ? Palette.amber : Palette.muted)
            Text(text).font(.label(14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Price, or what can be done with something that is already owned.
private struct ShopRow<Detail: View>: View {
    let title: String
    let price: Int
    let isOwned: Bool
    let isInUse: Bool
    let onBuy: () -> Bool
    let onUse: () -> Void
    /// Buying takes a second tap, because coins cannot be returned. Holds the title of the row that was tapped once.
    @Binding var confirming: String?
    @ViewBuilder var detail: Detail
    @Environment(AppModel.self) private var app

    private var isConfirming: Bool { confirming == title }

    var body: some View {
        Button(action: tap) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(1)) {
                    Text(title).font(.display(16)).lineLimit(1)
                    detail
                }
                Spacer(minLength: ui(4))
                if isInUse {
                    GameIconView(icon: .check).frame(width: ui(15), height: ui(15)).padding(.top, ui(3))
                } else if !isOwned {
                    if isConfirming {
                        Text("BUY?").font(.display(16)).foregroundStyle(Palette.success)
                    } else {
                        CoinLabel(coins: price, size: 14).opacity(app.progress.coins >= price ? 1 : 0.45)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, ui(11)).padding(.vertical, ui(6)).frame(maxWidth: .infinity, minHeight: ui(44)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: isInUse ? .primary : .quiet))
        .accessibilityLabel("\(title), \(isInUse ? "in use" : isOwned ? "owned" : "\(price) coins")").accessibilityIdentifier(title)
        .accessibilityAddTraits(isInUse ? .isSelected : [])
    }

    private func tap() {
        guard isConfirming || isOwned || app.progress.coins < price else {
            app.audio.play(.menuTap)
            confirming = title
            return
        }
        confirming = nil
        if isOwned {
            app.audio.play(.magazineIn)
            onUse()
        } else if app.progress.coins < price {
            app.audio.play(.dryFire)
        } else if onBuy() {
            app.audio.play(.coin)
            app.haptics.play(.reloadComplete)
            onUse()
        }
    }
}

private struct AttachmentShop: View {
    @Binding var fitting: Fitting
    @State private var confirming: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ui(5)) {
                Text("Bought once, fits every weapon. Every part has a price in handling.").font(.label(12, weight: .medium)).foregroundStyle(Palette.muted)
                ForEach(AttachmentSlot.allCases, id: \.self) { slot in
                    Text(slot.displayName).font(.label(12, weight: .bold)).foregroundStyle(Palette.muted).padding(.top, ui(4))
                    ForEach(AttachmentID.allCases.filter { $0.slot == slot }, id: \.self) { row($0, isInUse: fitting[slot] == $0) }
                }
            }
        }
        .scrollIndicators(.hidden).padding(ui(12)).panel()
    }

    private func row(_ part: AttachmentID, isInUse: Bool) -> some View {
        ShopRow(title: part.name, price: part.price, isOwned: app.progress.attachments.contains(part), isInUse: isInUse,
                onBuy: { app.buy(part) }, onUse: { fitting[part.slot] = isInUse ? nil : part }, confirming: $confirming) {
            ForEach(part.effect.changes, id: \.text) { change in
                Text(change.text).font(.label(11, weight: .bold))
                    .foregroundStyle(isInUse ? Palette.obsidian.opacity(change.isGood ? 0.9 : 0.6) : change.isGood ? Palette.success : Palette.damage)
            }
        }
    }
}

private struct PaintShop: View {
    let weapon: WeaponID
    @State private var confirming: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ui(6)) {
                Text("Looks only. Bought once, fits every weapon.").font(.label(12, weight: .medium)).foregroundStyle(Palette.muted)
                ForEach(WeaponFinish.allCases, id: \.self) { finish in
                    ShopRow(title: finish.name, price: finish.price, isOwned: app.progress.finishes.contains(finish),
                            isInUse: app.progress.finish(of: weapon) == finish, onBuy: { app.buy(finish) }, onUse: { app.setFinish(finish, of: weapon) },
                            confirming: $confirming) {
                        Rectangle().fill(finish.color).frame(width: ui(120), height: ui(6))
                    }
                }
            }
        }
        .scrollIndicators(.hidden).padding(ui(12)).panel()
    }
}

private extension WeaponFinish {
    var color: Color {
        switch self {
        case .standard: Color(hex: 0x3A4048)
        case .arctic: Color(hex: 0xD5E1E8)
        case .crimson: Color(hex: 0xA3141F)
        case .midnight: Color(hex: 0x27418F)
        case .gold: Color(hex: 0xE8B040)
        }
    }
}

struct WeaponDetails: View {
    let weapon: WeaponDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            Text(weapon.name).font(.display(34, weight: .black))
            Text(fireMode).font(.label(13, weight: .bold)).foregroundStyle(Palette.amber)
            Text(weapon.summary).font(.label(14, weight: .medium)).foregroundStyle(Palette.muted)
            if let trait { Text(trait).font(.label(13, weight: .bold)).foregroundStyle(Palette.friendly) }
            Rectangle().fill(Palette.line).frame(height: ui(1))
            MeterBar(label: "DAMAGE", value: Double(weapon.damage) / 90)
            MeterBar(label: "FIRE RATE", value: 0.06 / weapon.sustainedInterval)
            MeterBar(label: "HANDLING", value: 0.28 / weapon.equipDuration)
            MeterBar(label: "RANGE", value: weapon.effectiveRange / 30)
            HStack {
                StatRow(label: "MAGAZINE", value: "\(weapon.magazineSize)")
                Spacer(minLength: 18)
                StatRow(label: "RESERVE", value: weapon.infiniteReserve ? "∞" : "\(weapon.reserveAmmo)")
            }
        }
        .padding(ui(16)).panel()
    }

    private var fireMode: String {
        let mode = weapon.burst.map { "\($0.count)-ROUND BURST" } ?? (weapon.isAutomatic ? "AUTOMATIC" : "SINGLE SHOT")
        return "\(weapon.weaponClass.displayName) · \(mode)"
    }

    /// What makes it feel different.
    private var trait: String? {
        if weapon.spinUp != nil { return "Speeds up while firing. Overheats if you never let go." }
        if weapon.loadsSingly == true { return "Loads shell by shell. Fire at any time to stop." }
        if weapon.steady != nil { return "Hold the aim until the ring closes for extra damage. Goes through several enemies." }
        if weapon.spread != nil { return "Long bursts open the reticle. Short ones stay precise." }
        return nil
    }
}
