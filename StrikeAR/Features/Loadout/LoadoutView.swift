import StrikeCore
import SwiftUI

struct LoadoutView: View {
    @Environment(AppModel.self) private var app
    @State private var isEditingSecondary = false
    @State private var loadout = Loadout()

    private var selected: WeaponID { isEditingSecondary ? loadout.secondary : loadout.primary }

    var body: some View {
        ZStack {
            WeaponShowcase(weapon: selected, reducedMotion: app.settings.reducedMotion).ignoresSafeArea()
            LinearGradient(colors: [Palette.obsidian.opacity(0.9), .clear, Palette.obsidian.opacity(0.85)], startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea().allowsHitTesting(false)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(9)) {
                    HStack(spacing: ui(12)) {
                        Button {
                            app.audio.play(.menuBack)
                            app.route = .menu
                        } label: { GameIconView(icon: .back).frame(width: ui(18), height: ui(18)).frame(width: ui(44), height: ui(44)) }
                            .buttonStyle(TacticalButtonStyle(role: .quiet)).accessibilityLabel("Back").accessibilityIdentifier("BACK")
                        Text("LOADOUT").font(.display(28))
                    }
                    SegmentPicker(options: [(false, "PRIMARY"), (true, "SECONDARY")], selection: $isEditingSecondary)
                    ForEach(WeaponCatalog.standard.all) { weapon in row(weapon) }
                }
                .frame(width: ui(270))
                Spacer()
                WeaponDetails(weapon: WeaponCatalog.standard[selected]).frame(width: ui(250))
            }
            .padding(.vertical, ui(14)).padding(.horizontal, ui(20))
        }
        .onAppear { loadout = app.profile.loadout }
        .onChange(of: loadout) { _, new in
            app.profile.loadout = new
            app.store.save()
        }
    }

    private func row(_ weapon: WeaponDefinition) -> some View {
        let isSelected = weapon.id == selected
        return Button {
            app.audio.play(.weaponSwitch)
            equip(weapon.id)
        } label: {
            HStack {
                Text(weapon.name).font(.display(20))
                Spacer()
                Text(weapon.weaponClass.displayName).font(.label(12)).opacity(0.7)
            }
            .padding(.horizontal, ui(14)).frame(maxWidth: .infinity, minHeight: ui(46))
        }
        .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Choosing the other slot's weapon swaps the two.
    private func equip(_ id: WeaponID) {
        if isEditingSecondary {
            if id == loadout.primary { loadout.primary = loadout.secondary }
            loadout.secondary = id
        } else {
            if id == loadout.secondary { loadout.secondary = loadout.primary }
            loadout.primary = id
        }
    }
}

struct WeaponDetails: View {
    let weapon: WeaponDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            Text(weapon.name).font(.display(34, weight: .black))
            Text(weapon.summary).font(.label(14, weight: .medium)).foregroundStyle(Palette.muted)
            Rectangle().fill(Palette.line).frame(height: ui(1))
            MeterBar(label: "DAMAGE", value: Double(weapon.damage) / 90)
            MeterBar(label: "FIRE RATE", value: 0.075 / weapon.fireInterval)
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
}
