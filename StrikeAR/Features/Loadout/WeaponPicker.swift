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

enum LoadoutSlot: Hashable { case primary, secondary }

extension Loadout {
    subscript(slot: LoadoutSlot) -> WeaponID { slot == .primary ? primary : secondary }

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

/// The armory with turning models. Used from the menu and inside the lobby.
struct ArmoryView: View {
    @Binding var loadout: Loadout
    @State var slot = LoadoutSlot.primary
    let onClose: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            WeaponShowcase(weapon: loadout[slot], reducedMotion: app.settings.reducedMotion).ignoresSafeArea()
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
                    }
                    SegmentPicker(options: [(LoadoutSlot.primary, "PRIMARY"), (.secondary, "SECONDARY")], selection: $slot)
                    WeaponList(selected: loadout[slot]) { id in
                        app.audio.play(.weaponSwitch)
                        loadout = loadout.equipping(id, in: slot)
                    }
                }
                .frame(width: ui(250))
                Spacer()
                WeaponDetails(weapon: WeaponCatalog.standard[loadout[slot]]).frame(width: ui(236))
            }
            .padding(.vertical, ui(14)).padding(.horizontal, ui(20))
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
}
