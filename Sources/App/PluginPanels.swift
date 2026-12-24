import AppKit
import SwiftUI

// MARK: - Share

struct TransferRow: View {
    @Bindable var model: AppModel
    let transfer: ShareTransfer
    var deviceName: String? = nil
    @State private var speedSamples: [Double] = []
    @State private var lastBytes: Int64 = 0
    @State private var lastSampleTime = Date()
    @State private var currentSpeed: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if let url = localFileURL {
                    VaultThumbnailView(url: url)
                } else {
                    Image(systemName: transfer.direction == .incoming ? "arrow.down.circle" : "arrow.up.circle")
                        .foregroundStyle(.tint)
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(transfer.filename)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(transfer.direction == .incoming ? "from" : "to")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(deviceName ?? String(transfer.deviceId.prefix(8)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(startedAtText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(stateText)
                            .font(.caption)
                            .foregroundStyle(stateColor)
                    }
                    ProgressView(value: progressFraction)
                        .progressViewStyle(.linear)
                    HStack(spacing: 8) {
                        TransferSpeedGraph(samples: speedSamples, tint: stateColor)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(TransferMetricFormatter.speedText(bytesPerSecond: currentSpeed))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text("ETA \(TransferMetricFormatter.etaText(remainingBytes: max(0, transfer.totalBytes - transfer.bytesTransferred), bytesPerSecond: currentSpeed))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("\(byteText(transfer.bytesTransferred)) / \(byteText(transfer.totalBytes))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                if case .inProgress = transfer.state {
                    if transfer.isPaused == true {
                        Button("Resume") { model.resumeTransfer(transfer.id) }
                            .controlSize(.small)
                    } else {
                        Button("Pause") { model.pauseTransfer(transfer.id) }
                            .controlSize(.small)
                    }
                    Button("Cancel") { model.cancelTransfer(transfer.id) }
                        .controlSize(.small)
                }
                if canRetry {
                    Button("Retry") { model.retryTransfer(transfer) }
                        .controlSize(.small)
                }
                if let url = localFileURL, hasLocalFile {
                    Button("Preview") {
                        QuickLookPreviewController.shared.show(url: url, fileExists: true)
                    }
                    .controlSize(.small)
                    .help("Quick Look preview (Space)")
                    Button("Open") { model.openTransfer(transfer) }
                        .controlSize(.small)
                        .accessibilityLabel("Open \(transfer.filename)")
                    Button("Reveal") { model.revealTransfer(transfer) }
                        .controlSize(.small)
                        .accessibilityLabel("Reveal \(transfer.filename) in Finder")
                }
            }
        }
        .padding(.vertical, 3)
        .onAppear {
            lastBytes = transfer.bytesTransferred
            lastSampleTime = Date()
        }
        .onChange(of: transfer.bytesTransferred) { _, newValue in
            let now = Date()
            let dt = now.timeIntervalSince(lastSampleTime)
            let delta = Double(max(0, newValue - lastBytes))
            if dt > 0.05 {
                let instant = delta / dt
                currentSpeed = currentSpeed == 0 ? instant : currentSpeed * 0.55 + instant * 0.45
                speedSamples.append(currentSpeed / (1024 * 1024))
                if speedSamples.count > 24 { speedSamples.removeFirst(speedSamples.count - 24) }
                lastBytes = newValue
                lastSampleTime = now
            }
        }
        .onKeyPress(.space) {
            if let url = localFileURL, FileManager.default.fileExists(atPath: url.path) {
                QuickLookPreviewController.shared.show(url: url, fileExists: true)
                return .handled
            }
            return .ignored
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(transfer.filename), \(transfer.direction.rawValue), \(stateText)")
    }

    private var canRetry: Bool {
        guard transfer.direction == .outgoing, transfer.sourceURL != nil else { return false }
        switch transfer.state {
        case .failed, .cancelled: return true
        default: return false
        }
    }

    private var localFileURL: URL? {
        transfer.savedURL ?? transfer.sourceURL
    }

    private var hasLocalFile: Bool {
        guard let url = localFileURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private var startedAtText: String {
        transfer.startedAt.formatted(date: .abbreviated, time: .shortened)
    }

    private var progressFraction: Double {
        guard transfer.totalBytes > 0 else {
            if case .completed = transfer.state { return 1 }
            return 0
        }
        return min(1, max(0, Double(transfer.bytesTransferred) / Double(transfer.totalBytes)))
    }

    private var stateText: String {
        if transfer.isPaused == true, case .inProgress = transfer.state { return "Paused" }
        switch transfer.state {
        case .inProgress: return "In progress"
        case .completed: return "Completed"
        case .failed(let message): return "Failed: \(message)"
        case .cancelled: return "Cancelled"
        }
    }

    private var stateColor: Color {
        if transfer.isPaused == true, case .inProgress = transfer.state { return .orange }
        switch transfer.state {
        case .inProgress: return .secondary
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }

    private func byteText(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

struct SharePanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var shareText = ""
    @State private var shareURL = ""

    private var transfers: [ShareTransfer] {
        model.transfers(for: device.deviceId)
    }

    var body: some View {
        GroupBox("Share & Receive") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Text to send", text: $shareText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendText() }
                        .accessibilityLabel("Text to share")
                    Button("Send Text") { sendText() }
                        .disabled(shareText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                HStack {
                    TextField("https:// URL", text: $shareURL)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendURL() }
                        .accessibilityLabel("URL to share")
                    Button("Send URL") { sendURL() }
                        .disabled(shareURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                HStack {
                    Button {
                        model.chooseAndSendFiles(to: device.deviceId)
                    } label: {
                        Label("Send Files…", systemImage: "doc.badge.plus")
                    }
                    Text("Incoming files: \(model.downloadDirectoryPath)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if transfers.isEmpty {
                    Text("No transfers yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(transfers) { transfer in
                        TransferRow(model: model, transfer: transfer)
                        Divider()
                    }
                }
            }
            .padding(4)
        }
    }

    private func sendText() {
        let text = shareText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.sendText(text, to: device.deviceId)
        shareText = ""
    }

    private func sendURL() {
        let url = shareURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        model.sendURLString(url, to: device.deviceId)
        shareURL = ""
    }
}

// MARK: - Notifications

struct NotificationsPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var replies: [String: String] = [:]

    private var notifications: [DeviceNotification] {
        device.pluginState.notifications.sorted { ($0.time ?? .distantPast) > ($1.time ?? .distantPast) }
    }

    var body: some View {
        GroupBox("Notifications") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Phone notifications appear here and as macOS notifications. Reply to repliable notifications below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if notifications.isEmpty {
                    Text("No active notifications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(notifications) { notification in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(notification.title.isEmpty ? notification.appName : notification.title)
                                    .font(.callout.weight(.medium))
                                Text(notification.appName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let time = notification.time {
                                    Text(time, style: .time)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Button("Dismiss") {
                                    model.dismissNotification(notificationId: notification.id, deviceId: device.deviceId)
                                }
                                .controlSize(.small)
                            }
                            if !notification.text.isEmpty {
                                Text(notification.text)
                                    .font(.callout)
                                    .textSelection(.enabled)
                            }
                            if !notification.actions.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach(notification.actions, id: \.self) { action in
                                        Button(action) {
                                            model.activateNotificationAction(
                                                notificationId: notification.id,
                                                deviceId: device.deviceId,
                                                action: action
                                            )
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                            if notification.requestReplyId != nil {
                                HStack {
                                    TextField("Reply…", text: Binding(
                                        get: { replies[notification.id] ?? "" },
                                        set: { replies[notification.id] = $0 }
                                    ))
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { sendReply(notification) }
                                    .accessibilityLabel("Reply to \(notification.title)")
                                    Button("Reply") { sendReply(notification) }
                                        .disabled((replies[notification.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                        }
                        .padding(6)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .padding(4)
        }
    }

    private func sendReply(_ notification: DeviceNotification) {
        let message = (replies[notification.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        model.replyNotification(notificationId: notification.id, deviceId: device.deviceId, message: message)
        replies[notification.id] = ""
    }
}

// MARK: - Media / Volume

struct MediaPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var selectedPlayer = ""
    @State private var volume: Double = 50

    private var players: [String] { device.pluginState.remoteMprisPlayers }
    private var states: [MPRISPlayerState] { device.pluginState.remoteMprisStates }

    private var selectedState: MPRISPlayerState? {
        states.first { $0.player == selectedPlayer } ?? states.first
    }

    var body: some View {
        GroupBox("Remote Media") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Refresh") { model.refreshRemoteMedia(device.deviceId) }
                        .controlSize(.small)
                    if players.isEmpty {
                        Text("No media players reported by this device.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Player", selection: $selectedPlayer) {
                            ForEach(players, id: \.self) { player in
                                Text(player).tag(player)
                            }
                        }
                        .frame(maxWidth: 260)
                        .onChange(of: selectedPlayer) { _, newValue in
                            if !newValue.isEmpty {
                                model.requestRemoteNowPlaying(deviceId: device.deviceId, player: newValue)
                            }
                        }
                    }
                }
                if let state = selectedState {
                    HStack(alignment: .top, spacing: 10) {
                        if let albumArtData = state.albumArtData, let image = NSImage(data: albumArtData) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .accessibilityLabel("Album art")
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.title ?? "Unknown title")
                                .font(.headline)
                            Text([state.artist, state.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — "))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Label(state.isPlaying == true ? "Playing" : "Paused", systemImage: state.isPlaying == true ? "play.circle.fill" : "pause.circle")
                                .font(.caption)
                                .foregroundStyle(state.isPlaying == true ? .green : .secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        Button { model.sendRemoteMprisAction(.previous, deviceId: device.deviceId, player: selectedPlayer) } label: { Image(systemName: "backward.fill") }
                            .accessibilityLabel("Previous track")
                        Button { model.sendRemoteMprisAction(.playPause, deviceId: device.deviceId, player: selectedPlayer) } label: { Image(systemName: "playpause.fill") }
                            .accessibilityLabel("Play or pause")
                        Button { model.sendRemoteMprisAction(.next, deviceId: device.deviceId, player: selectedPlayer) } label: { Image(systemName: "forward.fill") }
                            .accessibilityLabel("Next track")
                    }
                    .themeAwareBorderedButtons(for: model.preferences.appearance)
                    .disabled(selectedPlayer.isEmpty)
                    HStack {
                        Image(systemName: "speaker.wave.2")
                        Slider(value: $volume, in: 0...100, step: 5) { editing in
                            if !editing {
                                model.setRemoteMprisVolume(deviceId: device.deviceId, player: selectedPlayer, volume: Int(volume))
                            }
                        }
                        Text("\(Int(volume))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 42, alignment: .trailing)
                    }
                    .disabled(selectedPlayer.isEmpty)
                    .onChange(of: selectedState?.volume) { _, newValue in
                        if let newValue { volume = Double(newValue) }
                    }
                } else if !players.isEmpty {
                    Button("Request Now Playing") {
                        model.requestRemoteNowPlaying(deviceId: device.deviceId, player: selectedPlayer)
                    }
                    .disabled(selectedPlayer.isEmpty)
                }
            }
            .padding(4)
        }
        .onAppear {
            if selectedPlayer.isEmpty { selectedPlayer = players.first ?? "" }
        }
        .onChange(of: players) { _, newPlayers in
            if selectedPlayer.isEmpty || !newPlayers.contains(selectedPlayer) {
                selectedPlayer = newPlayers.first ?? ""
            }
        }
    }
}

struct RemoteVolumeRow: View {
    @Bindable var model: AppModel
    let deviceId: String
    let output: AudioOutputDevice
    @State private var volume: Double
    @State private var muted: Bool

    init(model: AppModel, deviceId: String, output: AudioOutputDevice) {
        self.model = model
        self.deviceId = deviceId
        self.output = output
        _volume = State(initialValue: Double(output.volume))
        _muted = State(initialValue: output.muted)
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(output.description)
                    .font(.callout)
                Text(output.name)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 190, alignment: .leading)
            Slider(value: $volume, in: 0...Double(max(1, output.maxVolume)), step: 1) { editing in
                if !editing {
                    model.setRemoteVolume(deviceId: deviceId, name: output.name, volume: Int(volume))
                }
            }
            Text("\(output.volume)")
                .font(.caption.monospacedDigit())
                .frame(width: 34, alignment: .trailing)
            Toggle("Mute", isOn: $muted)
                .toggleStyle(.checkbox)
                .onChange(of: muted) { _, newValue in
                    model.setRemoteMuted(deviceId: deviceId, name: output.name, muted: newValue)
                }
        }
        .onChange(of: output.volume) { _, newValue in
            volume = Double(newValue)
        }
        .onChange(of: output.muted) { _, newValue in
            muted = newValue
        }
    }
}

struct VolumePanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice

    private var outputs: [AudioOutputDevice] { device.pluginState.remoteAudioOutputs }

    var body: some View {
        GroupBox("Remote System Volume") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Refresh") { model.refreshRemoteAudio(device.deviceId) }
                        .controlSize(.small)
                    if outputs.isEmpty {
                        Text("No remote audio outputs reported.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(outputs) { output in
                    RemoteVolumeRow(model: model, deviceId: device.deviceId, output: output)
                }
            }
            .padding(4)
        }
    }
}

// MARK: - SMS / Contacts

struct SMSPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var selectedThreadId: Int64?
    @State private var draft = ""
    @State private var didInitialRefresh = false

    private var conversations: [SMSConversation] { device.pluginState.smsConversations }
    private var selectedConversation: SMSConversation? {
        conversations.first { $0.threadId == selectedThreadId } ?? conversations.first
    }

    var body: some View {
        GroupBox("SMS") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Refresh Conversations") { model.refreshSMS(device.deviceId) }
                        .controlSize(.small)
                        .disabled(!canRequestSMS)
                        .help(canRequestSMS ? "Ask the phone for its SMS conversations" : "Pair and connect the phone before requesting SMS conversations")
                    if conversations.isEmpty {
                        Text("No conversations yet. SMS requires the Messaging permission on the phone.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !conversations.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(conversations) { conversation in
                                    Button {
                                        selectedThreadId = conversation.threadId
                                        model.requestSMSThread(device.deviceId, threadId: conversation.threadId)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(conversationTitle(conversation))
                                                .font(.callout.weight(.medium))
                                                .lineLimit(1)
                                            Text(conversation.lastMessage?.body ?? "")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(6)
                                        .background(
                                            selectedConversation?.threadId == conversation.threadId
                                                ? Color.accentColor.opacity(0.15)
                                                : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(width: 210, height: 220)
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            if let conversation = selectedConversation {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(conversation.messages) { message in
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(message.body)
                                                    .font(.callout)
                                                    .textSelection(.enabled)
                                                if !message.attachments.isEmpty {
                                                    ForEach(message.attachments) { attachment in
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "paperclip")
                                                            Text(attachment.mimeType ?? "attachment")
                                                            if let partId = attachment.partId, let uid = attachment.uniqueIdentifier {
                                                                Button("Download") {
                                                                    model.requestSMSAttachment(deviceId: device.deviceId, partId: partId, uniqueIdentifier: uid)
                                                                }
                                                                .controlSize(.mini)
                                                            }
                                                        }
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                    }
                                                }
                                            }
                                            .padding(6)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(
                                                message.isOutgoing ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor),
                                                in: RoundedRectangle(cornerRadius: 8)
                                            )
                                        }
                                    }
                                }
                                .frame(height: 170)
                                HStack {
                                    TextField("Message", text: $draft)
                                        .textFieldStyle(.roundedBorder)
                                        .onSubmit { send() }
                                        .accessibilityLabel("SMS message")
                                    Button("Send") { send() }
                                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversation.addresses.isEmpty)
                                }
                            }
                        }
                    }
                }
            }
            .padding(4)
        }
        .onAppear { refreshIfNeeded() }
        .onChange(of: device.isPaired) { _, _ in refreshIfNeeded() }
        .onChange(of: device.state) { _, _ in refreshIfNeeded() }
    }

    private var canRequestSMS: Bool {
        device.state == .connected
            && device.isPaired
            && model.isPluginSupported(pluginId: "sms", device: device)
    }

    private func refreshIfNeeded() {
        guard canRequestSMS, !didInitialRefresh, conversations.isEmpty else { return }
        didInitialRefresh = true
        model.refreshSMS(device.deviceId)
    }

    private func conversationTitle(_ conversation: SMSConversation) -> String {
        guard let address = conversation.addresses.first else { return "Unknown" }
        if let contact = device.pluginState.contacts.first(where: { $0.matches(phoneNumber: address) }) {
            return contact.name
        }
        return address
    }

    private func send() {
        guard let conversation = selectedConversation else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.sendSMS(deviceId: device.deviceId, addresses: conversation.addresses, body: text)
        draft = ""
    }
}

struct ContactsPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var searchText = ""

    private var contacts: [VCardContact] { device.pluginState.contacts }
    private var filteredContacts: [VCardContact] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return contacts }
        return contacts.filter { contact in
            contact.name.lowercased().contains(query)
                || contact.phoneNumbers.contains(where: { $0.lowercased().contains(query) })
                || contact.emails.contains(where: { $0.lowercased().contains(query) })
        }
    }

    var body: some View {
        GroupBox("Contacts") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Sync Contacts") { model.refreshContacts(device.deviceId) }
                        .controlSize(.small)
                    Text("\(contacts.count) contact(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !contacts.isEmpty {
                        TextField("Search contacts", text: $searchText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                            .accessibilityLabel("Search contacts")
                    }
                }
                if contacts.isEmpty {
                    Text("No contacts synced yet. Sync requires the Contacts permission on the phone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(filteredContacts) { contact in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(contact.name)
                                        .font(.callout.weight(.medium))
                                    if !contact.phoneNumbers.isEmpty {
                                        Text(contact.phoneNumbers.joined(separator: ", "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if !contact.emails.isEmpty {
                                        Text(contact.emails.joined(separator: ", "))
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                }
            }
            .padding(4)
        }
    }
}

// MARK: - Run Commands

struct CommandsPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @State private var commandName = ""
    @State private var commandLine = ""

    private var remoteCommands: [RunCommand] { device.pluginState.remoteCommands }
    private var outputs: [RunCommandOutput] { device.pluginState.runCommandOutputs }

    var body: some View {
        GroupBox("Run Commands") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Local allowlist — commands the phone is allowed to run on this Mac")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if model.localCommands.isEmpty {
                    Text("No local commands allowed yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.localCommands) { command in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(command.name)
                                    .font(.callout.weight(.medium))
                                Text(command.command)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                model.removeLocalCommand(id: command.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .controlSize(.small)
                            .accessibilityLabel("Remove command \(command.name)")
                        }
                    }
                }
                HStack {
                    TextField("Name", text: $commandName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    TextField("Command (run via /bin/sh -c)", text: $commandLine)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addCommand() }
                    Button("Add") { addCommand() }
                        .disabled(commandName.trimmingCharacters(in: .whitespaces).isEmpty || commandLine.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Divider()
                HStack {
                    Text("Remote commands offered by the device")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") { model.requestRemoteCommands(deviceId: device.deviceId) }
                        .controlSize(.small)
                }
                if remoteCommands.isEmpty {
                    Text("No remote commands reported.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(remoteCommands) { command in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(command.name)
                                    .font(.callout)
                                Text(command.command)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Run") {
                                model.executeRemoteCommand(id: command.id, deviceId: device.deviceId)
                            }
                            .controlSize(.small)
                        }
                    }
                }
                if !outputs.isEmpty {
                    Divider()
                    Text("Command output")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(outputs, id: \.commandId) { output in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("#\(output.commandId)")
                                    .font(.caption.monospacedDigit())
                                if let command = output.command {
                                    Text(command)
                                        .font(.system(.caption, design: .monospaced))
                                        .lineLimit(1)
                                }
                                Spacer()
                                if output.finished {
                                    Text(output.success == true ? "Exit \(output.exitCode ?? 0)" : "Failed (exit \(output.exitCode ?? -1))")
                                        .font(.caption)
                                        .foregroundStyle(output.success == true ? .green : .red)
                                } else if output.started {
                                    Text("Running…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if !output.stdout.isEmpty {
                                Text(output.stdout.joined(separator: "\n"))
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            if !output.stderr.isEmpty {
                                Text(output.stderr.joined(separator: "\n"))
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(6)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .padding(4)
        }
    }

    private func addCommand() {
        let name = commandName.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !line.isEmpty else { return }
        model.addLocalCommand(name: name, command: line)
        commandName = ""
        commandLine = ""
    }
}

// MARK: - SFTP

struct SFTPPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    private var info: SFTPConnectionInfo? { device.pluginState.sftpConnectionInfo }

    var body: some View {
        GroupBox("SFTP File Browser") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Request Connection") { model.startSFTP(device.deviceId) }
                        .controlSize(.small)
                    if device.pluginState.sftpAvailable {
                        Button {
                            model.openSFTP(device.deviceId)
                        } label: {
                            Label("Open SFTP Location", systemImage: "folder")
                        }
                        .controlSize(.small)
                    }
                    Spacer()
                    if let info {
                        Text("\(info.ip ?? "?"):\(String(info.port ?? 0)) · \(info.user ?? "?")")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                if let error = device.pluginState.sftpErrorMessage, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if device.pluginState.sftpAvailable {
                    Text("Connection ready. Uses your default SFTP handler (FileZilla, Cyberduck, etc.); Finder has no built-in SFTP support.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let info, !info.multiPaths.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(zip(info.multiPaths, info.pathNames.isEmpty ? info.multiPaths : info.pathNames)), id: \.0) { path, name in
                                Button(name) {
                                    model.openSFTP(device.deviceId, path: path)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                } else {
                    Text("No SFTP connection yet. Request one from the phone (requires the SFTP plugin enabled on the phone).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(4)
        }
    }
}

// MARK: - Remote Input / Telephony

struct RemoteInputPanel: View {
    @Bindable var model: AppModel
    let device: ManagedDevice

    var body: some View {
        GroupBox("Remote Input & Drawing Tablet") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(
                        model.accessibilityTrusted ? "Accessibility permission granted" : "Accessibility permission required",
                        systemImage: model.accessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield"
                    )
                    .foregroundStyle(model.accessibilityTrusted ? .green : .orange)
                    Spacer()
                    if !model.accessibilityTrusted {
                        Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                            .controlSize(.small)
                        Button("Re-check") { model.refreshPermissions() }
                            .controlSize(.small)
                    }
                }
                Text("Pointer movement, clicks, keyboard typing, presenter laser pointer and drawing tablet input require Accessibility permission for \(AppInfo.appName).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if let ready = device.pluginState.remoteKeyboardReady {
                        Label(ready ? "Keyboard ready" : "Keyboard not ready", systemImage: "keyboard")
                    }
                    if device.pluginState.presenterActive {
                        Label("Presenter pointer active", systemImage: "cursorarrow.rays")
                    }
                    if device.pluginState.digitizerActive {
                        Label("Drawing tablet active", systemImage: "pencil.tip")
                    }
                    if let ringing = device.pluginState.ringingDeviceId {
                        Label("Find This Device ringing", systemImage: "bell.and.waves.left.and.right")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(4)
        }
    }
}
