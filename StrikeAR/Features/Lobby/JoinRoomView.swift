import StrikeCore
import SwiftUI
import VisionKit

struct JoinRoomView: View {
    @Environment(AppModel.self) private var app
    @State private var browser = RoomBrowser()
    @State private var selected: DiscoveredRoom?
    @State private var code = ""
    @State private var isScanning = false
    @State private var scanProblem: String?

    var body: some View {
        ScreenScaffold(title: "JOIN ROOM", onBack: { app.route = .menu }) {
            TacticalButton("SCAN INVITE", icon: .aim, role: .quiet) { startScanning() }.frame(width: ui(190))
        } content: {
            HStack(alignment: .top, spacing: ui(16)) {
                roomList.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(ui(16)).panel()
                codeEntry.frame(width: ui(300)).frame(maxHeight: .infinity, alignment: .topLeading).padding(ui(16)).panel()
            }
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
        .fullScreenCover(isPresented: $isScanning) {
            InviteScanner { invitation in
                isScanning = false
                join(invitation.serviceName, code: invitation.code)
            } onCancel: { isScanning = false }
        }
        .alert("Scanning unavailable", isPresented: Binding(get: { scanProblem != nil }, set: { if !$0 { scanProblem = nil } })) {
            Button("OK") {}
        } message: { Text(scanProblem ?? "") }
    }

    private var roomList: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            Text("NEARBY ROOMS").font(.label(13)).foregroundStyle(Palette.muted)
            if let problem = browser.problem {
                Text(problem).font(.label(15, weight: .medium)).foregroundStyle(Palette.amber)
            } else if browser.rooms.isEmpty {
                HStack(spacing: ui(10)) {
                    ProgressView().tint(Palette.amber)
                    Text("Looking for rooms on this Wi-Fi").font(.label(15, weight: .medium)).foregroundStyle(Palette.muted)
                }
            }
            ScrollView {
                VStack(spacing: ui(8)) {
                    ForEach(browser.rooms) { room in
                        TacticalButton(room.name, icon: .host, role: room == selected ? .primary : .standard) { selected = room }
                    }
                }
            }
        }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: ui(10)) {
            Text("ROOM CODE").font(.label(13)).foregroundStyle(Palette.muted)
            TextField("", text: $code, prompt: Text("ABC234").foregroundStyle(Palette.line))
                .font(.numeric(34)).textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
                .padding(.horizontal, ui(14)).frame(height: ui(56))
                .background(ChamferedRectangle(cut: ui(9)).fill(Palette.obsidian))
                .overlay(ChamferedRectangle(cut: ui(9)).strokeBorder(Palette.line))
                .accessibilityIdentifier("ROOM CODE")
                .onChange(of: code) { _, new in
                    let clean = RoomCode.normalize(new)
                    if clean != new { code = clean }
                }
            Text("Shown on the host's screen.").font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
            Spacer(minLength: 0)
            TacticalButton("JOIN", icon: .join, role: .primary, height: 52) {
                if let selected { app.enter(.joining(selected.endpoint, name: selected.name, roomCode: code, profile: app.profile)) }
            }
            .disabled(selected == nil || !RoomCode.isValid(code))
        }
    }

    private func startScanning() {
        if RuntimeEnvironment.isSimulator || !DataScannerViewController.isSupported {
            scanProblem = "This device cannot scan codes. Pick the room and type its code instead."
        } else if !DataScannerViewController.isAvailable {
            scanProblem = "Allow camera access in Settings to scan an invite, or type the room code."
        } else {
            isScanning = true
        }
    }

    private func join(_ name: String, code: String) {
        // Prefer the browsed endpoint; fall back to resolving the name directly.
        let endpoint = browser.rooms.first { $0.name == name }?.endpoint ?? RoomBrowser.endpoint(forServiceNamed: name)
        app.enter(.joining(endpoint, name: name, roomCode: code, profile: app.profile))
    }
}

/// System QR scanner. Runs only here, never alongside the AR camera.
struct InviteScanner: View {
    let onInvitation: (RoomInvitation) -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Scanner(onInvitation: onInvitation).ignoresSafeArea()
            TacticalButton("CANCEL", icon: .close, role: .quiet, action: onCancel).frame(width: ui(150)).padding(ui(20))
        }
    }

    private struct Scanner: UIViewControllerRepresentable {
        let onInvitation: (RoomInvitation) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(onInvitation: onInvitation) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            try? scanner.startScanning()
            return scanner
        }

        func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

        static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
            controller.stopScanning()
        }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            private let onInvitation: (RoomInvitation) -> Void
            private var isDone = false
            init(onInvitation: @escaping (RoomInvitation) -> Void) { self.onInvitation = onInvitation }

            func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
                for item in addedItems {
                    guard !isDone, case .barcode(let code) = item, let payload = code.payloadStringValue,
                          let invitation = RoomInvitation(payload: payload) else { continue }
                    isDone = true
                    onInvitation(invitation)
                }
            }
        }
    }
}
