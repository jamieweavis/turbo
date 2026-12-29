import AppKit
import SwiftUI

/// Lists every permission Turbo can ask for. Opens at launch while Accessibility is missing,
/// and from General settings at any time.
///
/// A plain AppKit window rather than a SwiftUI `Window` scene: scenes are unreliable
/// for menu-bar-only (accessory) apps, which have no Dock icon to reopen them from.
@MainActor
final class OnboardingWindowController: NSObject {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        RegularAppWindows.show(window)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: PermissionsView(model: model))
        // The content runs under the title bar and leaves room for it itself. Otherwise the
        // window can come out taller than its content by the title bar's height.
        hosting.safeAreaRegions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "Turbo Permissions"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct PermissionsView: View {
    let model: AppModel

    @State private var camera: CameraAccess = .notDetermined

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)

            Text("Manage Permissions")
                .font(.largeTitle.bold())
                .padding(.top, 14)

            VStack(spacing: 0) {
                accessibilityRow
                Divider()
                automationRow
                Divider()
                appManagementRow
                Divider()
                cameraRow
            }
            .padding(.horizontal, 14)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
            .padding(.top, 20)
        }
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 24)
        .frame(width: 520)
        .onAppear(perform: refresh)
        // Coming back from System Settings, or reopening the window. Accessibility has its own poll.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private var accessibilityRow: some View {
        PermissionRow(
            title: "Accessibility",
            systemImage: "accessibility",
            reason: "Remaps mouse buttons, smooths scrolling, handles brightness keys, manages windows and expands snippets.",
            isOptional: false,
            section: .accessibility,
            status: model.accessibility.isGranted ? .granted : .missing
        ) {
            model.accessibility.request()
        }
    }

    private var automationRow: some View {
        let player = model.mediaKeys.chosenPlayer
        let status: PermissionStatus = switch model.mediaKeys.access {
        case .granted: .granted
        case _ where player == nil: .unavailable("Not installed")
        case .notDetermined, .notRunning, .denied: .missing
        }
        return PermissionRow(
            title: "Automation",
            systemImage: "playpause",
            reason: player.map { "Sends your media keys to \($0.name), which opens if it isn't running. Other music apps ask when first used." }
                ?? "Sends your media keys to the music app chosen in Media Keys settings.",
            isOptional: true,
            section: .automation,
            status: status
        ) {
            // Once refused, macOS doesn't ask again.
            if model.mediaKeys.access == .denied {
                PrivacySettings.open(.automation)
            } else {
                model.mediaKeys.requestAccess()
            }
        }
    }

    private var appManagementRow: some View {
        PermissionRow(
            title: "App Management",
            systemImage: "paintbrush",
            reason: "Gives apps your custom icons. macOS doesn't say if it's allowed, so this is ticked once an icon has been applied.",
            isOptional: true,
            section: .appManagement,
            status: model.appIcons.isAllowed ? .granted : .missing
        ) {
            PrivacySettings.open(.appManagement)
        }
    }

    private var cameraRow: some View {
        let status: PermissionStatus = switch camera {
        case .authorized: .granted
        case .restricted: .unavailable("Restricted")
        case .notDetermined, .denied: .missing
        }
        return PermissionRow(
            title: "Camera",
            systemImage: "camera",
            reason: "Shows you in Camera Preview, only while it's open.",
            isOptional: true,
            section: .camera,
            status: status
        ) {
            // Once refused, macOS doesn't ask again.
            if camera == .denied {
                PrivacySettings.open(.camera)
            } else {
                Task {
                    _ = await model.core.requestCameraAccess()
                    camera = model.core.cameraAccess()
                }
            }
        }
    }

    private func refresh() {
        camera = model.core.cameraAccess()
        model.mediaKeys.refresh()
        model.appIcons.sync()
    }
}

private enum PermissionStatus: Equatable {
    case granted
    case missing
    /// Can't be granted; says why.
    case unavailable(String)
}

private struct PermissionRow: View {
    let title: String
    let systemImage: String
    let reason: String
    let isOptional: Bool
    let section: PrivacySettings
    let status: PermissionStatus
    let onGrant: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(title).font(.headline)
                    Button {
                        PrivacySettings.open(section)
                    } label: {
                        Image(systemName: "arrow.up.right.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Open \(title) in System Settings")
                    .accessibilityLabel("Open \(title) in System Settings")
                    if isOptional {
                        Text("Optional")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary.opacity(0.6), in: .capsule)
                    }
                }
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch status {
            case .granted:
                Label("Granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .missing:
                Button("Grant…", action: onGrant)
                    .buttonBorderShape(.capsule)
                    .accessibilityLabel("Grant \(title)")
            case .unavailable(let why):
                Text(why).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
    }
}
