import SwiftUI
import UniformTypeIdentifiers

/// The whole interface: a preview of the wallpaper, three buttons and two switches.
struct ControlView: View {
    @ObservedObject var model: LiveWallModel
    var onChoose: () -> Void
    var onClose: () -> Void
    var onQuit: () -> Void

    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            preview
            caption
            buttons
            toggles
            footer
        }
        .padding(16)
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            Task { await model.setVideo(from: url) }
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    private var header: some View {
        HStack {
            Text("LiveWall").font(LW.title())
            Spacer()
            Button(action: onClose) { Image(systemName: "xmark") }
                .buttonStyle(GlassIconButtonStyle())
                .help("Close — the wallpaper keeps playing")
        }
    }

    private var preview: some View {
        ZStack {
            if let image = model.thumbnail, model.hasVideo {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .overlay(alignment: .center) {
                        if model.pauseReason == .user {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(14)
                                .background(.black.opacity(0.35), in: Circle())
                        }
                    }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: 22, weight: .light))
                    Text(model.hasVideo ? "Loading…" : "Drop a video here")
                        .font(LW.body())
                }
                .foregroundStyle(Color.primary.opacity(0.55))
            }
        }
        .frame(width: 268, height: 151)
        .frostedGlassCard(cornerRadius: 12)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(dropTargeted ? 0.6 : 0), lineWidth: 1.5)
        )
        .animation(.snappy(duration: 0.15), value: dropTargeted)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.hasVideo ? (model.videoName ?? "") : "No wallpaper yet")
                .font(LW.body())
                .lineLimit(1)
                .truncationMode(.middle)
            Text(model.hasVideo ? (model.videoInfo ?? " ") : "MP4 or MOV. Plays silently on every display.")
                .font(LW.caption())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(model.hasVideo ? "Change…" : "Choose Video…", action: onChoose)
                .buttonStyle(GlassPillButtonStyle(prominent: !model.hasVideo))
            Button(model.userPaused ? "Play" : "Pause") { model.togglePause() }
                .buttonStyle(GlassPillButtonStyle())
                .disabled(!model.hasVideo)
            Button("Remove") { model.removeVideo() }
                .buttonStyle(GlassPillButtonStyle())
                .disabled(!model.hasVideo)
        }
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            toggleRow("Open at login", isOn: $model.launchAtLogin)
            Divider().opacity(0.5)
            toggleRow("Match lock screen", isOn: $model.syncLockScreen)
            Divider().opacity(0.5)
            toggleRow("Pause on battery", isOn: $model.pauseOnBattery)
        }
        .padding(.horizontal, 12)
        .frostedGlassCard()
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(LW.body())
            Spacer()
            MinimalPillSwitch(isOn: isOn)
        }
        .padding(.vertical, 9)
    }

    private var footer: some View {
        HStack {
            Text(statusText)
                .font(LW.caption())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Quit", action: onQuit)
                .buttonStyle(.plain)
                .font(LW.caption())
                .foregroundStyle(Color.primary.opacity(0.7))
                .help("Quit LiveWall and stop the wallpaper (⌘Q)")
        }
        .frame(height: 14)
    }

    private var statusText: String {
        if let error = model.errorMessage { return error }
        guard model.hasVideo else { return "Not playing" }
        return model.pauseReason?.message ?? "Playing"
    }
}
