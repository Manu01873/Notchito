import ServiceManagement
import SwiftUI
import NotchCore

/// In the macOS 27 SDK `@State` is a macro whose plug-in only comes with Xcode. The property
/// wrapper behind it still works, and this name keeps the app building with just Apple's
/// command line tools.
private typealias LocalState = SwiftUI.State

struct OpenView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Tab.main, id: \.self) { TabButton(model: model, tab: $0) }
                Spacer()
                TabButton(model: model, tab: .settings)
            }
            .padding(.horizontal, 12)
            .frame(height: model.metrics.notch.height + 2)

            Group {
                if model.isReceiving {
                    DropView(zone: model.dropZone)
                } else {
                    switch model.tab {
                    case .home: HomeView(model: model)
                    case .files: FilesView(model: model, shelf: model.shelf)
                    case .clipboard: ClipboardView(clipboard: model.clipboard)
                    case .timer: TimerView(timer: model.timer)
                    case .settings: SettingsView(claude: model.claude)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct TabButton: View {
    @ObservedObject var model: NotchModel
    let tab: Tab

    var body: some View {
        Button {
            model.isTyping = false
            model.tab = tab
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(model.tab == tab ? .white : Palette.dim)
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tab.name)
        .accessibilityLabel(tab.name)
    }
}

struct PillButton: View {
    let title: String
    var isPrimary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isPrimary ? .black : .white)
                .padding(.horizontal, 12)
                .frame(height: 27)
                .background(isPrimary ? Color.white : Palette.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// A line of text with one button, for empty states and permissions.
private struct Prompt: View {
    let text: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 9) {
            Text(text).foregroundStyle(Palette.dim).multilineTextAlignment(.center)
            if let button { PillButton(title: button, action: action) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Home

private struct HomeView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                MusicView(spotify: model.spotify)
                Rectangle().fill(Palette.faint).frame(width: 1)
                RemindersView(model: model, reminders: model.reminders).frame(width: 206)
            }
            .frame(height: 142)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            ClaudeRow(claude: model.claude, close: model.close)
        }
    }
}

private struct MusicView: View {
    @ObservedObject var spotify: SpotifyPlayer

    var body: some View {
        if let track = spotify.track {
            HStack(spacing: 15) {
                CoverView(spotify: spotify, size: 112, radius: 12)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(track.artist).foregroundStyle(Palette.dim).lineLimit(1).padding(.top, 2)
                    Spacer(minLength: 6)
                    ProgressRow(spotify: spotify)
                    HStack(spacing: 14) {
                        control("backward.fill", L("Previous", "Anterior"), 15, spotify.previous)
                        control(spotify.isPlaying ? "pause.fill" : "play.fill", spotify.isPlaying ? L("Pause", "Pausa") : L("Play", "Tocar"), 20, spotify.playPause)
                        control("forward.fill", L("Next", "Seguinte"), 15, spotify.next)
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(height: 112)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if spotify.isBlocked {
            Prompt(text: L("macOS isn't letting the app see Spotify.", "O macOS não deixa ver o Spotify."), button: L("Allow", "Autorizar")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
            }
        } else if spotify.isInstalled {
            Prompt(text: L("Nothing playing", "Nada a tocar"), button: L("Open Spotify", "Abrir o Spotify"), action: spotify.open)
        } else {
            Prompt(text: L("Install the Spotify app to see your music here.", "Instala a app do Spotify para veres a música aqui."))
        }
    }

    private func control(_ symbol: String, _ name: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

private struct ProgressRow: View {
    @ObservedObject var spotify: SpotifyPlayer
    @LocalState private var dragged: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !spotify.isPlaying || dragged != nil)) { context in
            let duration = spotify.playhead.duration
            // While paused the context's date stands still, and so does the song.
            let position = dragged.map { $0 * duration } ?? spotify.playhead.current(at: max(context.date, spotify.playhead.date))
            VStack(spacing: 3) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(white: 0.18))
                        Capsule().fill(Color(white: 0.92))
                            .frame(width: duration > 0 ? geometry.size.width * position / duration : 0)
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { dragged = fraction($0.location.x, geometry.size.width) }
                            .onEnded {
                                spotify.seek(to: fraction($0.location.x, geometry.size.width) * duration)
                                dragged = nil
                            })
                }
                .frame(height: 12)
                HStack {
                    Text(Clock.format(position))
                    Spacer()
                    Text(Clock.format(duration))
                }
                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.dim)
            }
        }
    }

    private func fraction(_ x: CGFloat, _ width: CGFloat) -> Double {
        width > 0 ? Double(max(0, min(x / width, 1))) : 0
    }
}

private struct RemindersView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var reminders: RemindersStore
    @LocalState private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(L("Reminders", "Lembretes"), action: reminders.openApp)
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                Spacer()
                if reminders.access == .allowed {
                    Button {
                        model.isTyping.toggle()
                    } label: {
                        Image(systemName: model.isTyping ? "xmark" : "plus")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.dim)
                            .frame(width: 22, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isTyping ? L("Cancel", "Cancelar") : L("New reminder", "Novo lembrete"))
                }
            }
            .frame(height: 20)
            .padding(.bottom, 4)
            content
        }
        .onChange(of: model.isTyping) { _, typing in
            guard typing else { return }
            draft = ""
            model.focus()
            isFocused = true
        }
    }

    @ViewBuilder private var content: some View {
        switch reminders.access {
        case .unknown:
            Prompt(text: L("See your reminders here.", "Vê aqui os teus lembretes."), button: L("Allow", "Autorizar"), action: reminders.requestAccess)
        case .denied:
            Prompt(text: L("Reminders access is off.", "Falta autorizar os Lembretes."), button: L("Open Settings", "Abrir definições"), action: reminders.requestAccess)
        case .allowed:
            if model.isTyping {
                TextField(L("New reminder", "Novo lembrete"), text: $draft)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .padding(.horizontal, 9).frame(height: 30)
                    .background(Palette.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit {
                        reminders.add(draft)
                        model.isTyping = false
                    }
                    .onExitCommand { model.isTyping = false }
            }
            if let problem = reminders.problem {
                Text(problem).font(.system(size: 11)).foregroundStyle(Palette.dim)
            }
            if reminders.items.isEmpty, !model.isTyping {
                Prompt(text: L("No reminders", "Sem lembretes"))
            }
            ForEach(reminders.items.prefix(RemindersStore.visible - (model.isTyping ? 1 : 0))) { item in
                ReminderRow(item: item) { reminders.complete(item) }
            }
        }
    }
}

private struct ReminderRow: View {
    let item: RemindersStore.Item
    let complete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: complete) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14)).foregroundStyle(item.isDone ? .white : Palette.dim)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Complete \(item.title)", "Concluir \(item.title)"))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).lineLimit(1).strikethrough(item.isDone).opacity(item.isDone ? 0.5 : 1)
                if let due = item.dueText() {
                    Text(due).font(.system(size: 11))
                        .foregroundStyle(item.isLate() ? Color(red: 1, green: 0.42, blue: 0.38) : Palette.dim)
                }
            }
        }
        .frame(height: 38, alignment: .topLeading)
    }
}

private struct ClaudeRow: View {
    @ObservedObject var claude: ClaudeBridge
    let close: () -> Void

    var body: some View {
        if let session = claude.featured {
            HStack(spacing: 10) {
                ClaudeMark(size: 15)
                Text("Claude").fontWeight(.medium)
                Text(session.summary).foregroundStyle(Palette.dim).lineLimit(1)
                Spacer(minLength: 8)
                PillButton(title: L("Open Claude", "Abrir o Claude"), isPrimary: session.needsYou) {
                    claude.open()
                    close()
                }
            }
            .padding(.leading, 13).padding(.trailing, 9)
            .frame(height: 44)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }
}

// MARK: Files

private struct DropView: View {
    let zone: DropZone?

    var body: some View {
        HStack(spacing: 12) {
            box("folder", L("Keep here", "Guardar aqui"), zone == .keep, Color(white: 0.22))
            box("square.and.arrow.up", "AirDrop", zone == .airDrop, Palette.airDrop)
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 18)
    }

    private func box(_ symbol: String, _ title: String, _ isTarget: Bool, _ color: Color) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 20))
            Text(title).fontWeight(.medium)
        }
        .foregroundStyle(isTarget ? .white : Color(white: 0.75))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isTarget ? color : Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct FilesView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var shelf: Shelf

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if shelf.items.isEmpty {
                Prompt(text: shelf.problem ?? (shelf.isCopying ? L("Copying...", "A guardar...") : L("Drag files to the notch\nto keep them here.", "Arrasta ficheiros para o notch\npara os guardares aqui.")))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(shelf.items) { ShelfTile(item: $0, shelf: shelf) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                airDropBox
            }
        }
        .padding(.horizontal, 20).padding(.top, 10)
    }

    private var airDropBox: some View {
        VStack(spacing: 4) {
            Button {
                let urls = shelf.items.map(\.url)
                model.close()
                AirDrop.send(urls)
            } label: {
                let isTarget = model.dropZone == .airDrop
                VStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17))
                    Text("AirDrop").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(isTarget ? .white : Color(white: 0.7))
                .frame(width: 150, height: 66)
                .background(isTarget ? Palette.airDrop : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(white: 0.25), style: StrokeStyle(lineWidth: 1.5, dash: isTarget ? [] : [4, 3]))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Drop a file here, or click to send them all", "Larga aqui um ficheiro, ou clica para enviar todos"))
            Button(L("Clear all", "Limpar tudo"), action: shelf.clear)
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Palette.dim)
        }
    }
}

private struct ShelfTile: View {
    let item: Shelf.Item
    @ObservedObject var shelf: Shelf
    @LocalState private var isHovered = false

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card)
                if let image = shelf.thumbnails[item.url] {
                    Image(nsImage: image).resizable().scaledToFit().padding(6)
                }
                FileDragArea(url: item.url, icon: shelf.thumbnails[item.url], shelf: shelf)
            }
            .frame(width: 86, height: 66)
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    Button { shelf.remove(item) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15)).symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color(white: 0.3))
                            .padding(3).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Remove \(item.name)", "Tirar \(item.name)"))
                }
            }
            Text(item.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 86)
        }
        .onHover { isHovered = $0 }
        .task(id: item.id) { await shelf.loadThumbnail(for: item) }
    }
}

// MARK: Clipboard

private struct ClipboardView: View {
    @ObservedObject var clipboard: ClipboardMonitor
    @LocalState private var copied: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if clipboard.needsPermission {
                Prompt(
                    text: L("To keep what you copy, allow Notchito to paste\nfrom other apps, in Privacy & Security.", "Para guardar o que copias, autoriza o Notchito\na colar de outras apps, em Privacidade e Segurança."),
                    button: L("Open Settings", "Abrir definições"), action: clipboard.openPrivacySettings)
            } else if clipboard.history.entries.isEmpty {
                Prompt(text: L("What you copy shows up here.", "O que copiares aparece aqui."))
            } else {
                HStack {
                    Text(L("History", "Histórico")).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button(L("Clear", "Limpar"), action: clipboard.clear)
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Palette.dim)
                }
                .padding(.horizontal, 20).frame(height: 28)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(clipboard.history.entries) { entry in
                            ClipboardRow(
                                entry: entry, thumbnail: clipboard.thumbnails[entry.id], isCopied: copied == entry.id,
                                copy: {
                                    clipboard.copy(entry)
                                    copied = entry.id
                                },
                                remove: { clipboard.remove(entry) })
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .onAppear(perform: clipboard.checkPermission)
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let thumbnail: NSImage?
    let isCopied: Bool
    let copy: () -> Void
    let remove: () -> Void
    @LocalState private var isHovered = false

    private var symbol: String {
        switch entry.content {
        case .text: return "textformat"
        case .link: return "link"
        case .files: return "doc"
        case .image: return "photo"
        }
    }

    var body: some View {
        HStack(spacing: 11) {
            Button(action: copy) {
                HStack(spacing: 11) {
                    Group {
                        if let thumbnail {
                            Image(nsImage: thumbnail).resizable().scaledToFit()
                        } else {
                            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Palette.dim)
                        }
                    }
                    .frame(width: 26, height: 22)
                    Text(entry.title).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(isCopied ? L("Copied", "Copiado") : Clock.ago(entry.date, now: Date()))
                        .font(.system(size: 11.5)).foregroundStyle(isCopied ? .white : Palette.dim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isHovered {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.dim)
                        .frame(width: 18, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Remove from history", "Apagar do histórico"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(isHovered ? Color(white: 0.11) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
    }
}

// MARK: Timer

private struct TimerView: View {
    @ObservedObject var timer: StudyTimer

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("Study session", "Sessão de estudo")).foregroundStyle(Palette.dim)
                Group {
                    if timer.countdown == nil { Text("0:00").foregroundStyle(Palette.dim) } else { CountdownText(timer: timer) }
                }
                .font(.system(size: 42, weight: .semibold)).monospacedDigit()
            }
            Spacer()
            if let countdown = timer.countdown {
                PillButton(title: L("Cancel", "Cancelar"), action: timer.cancel)
                PillButton(title: countdown.isRunning ? L("Pause", "Pausa") : L("Resume", "Continuar"), isPrimary: true, action: timer.togglePause)
            } else {
                ForEach(StudyTimer.presets, id: \.self) { minutes in
                    PillButton(title: "\(minutes) min") { timer.start(minutes: minutes) }
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }
}

// MARK: Settings

private struct SettingsView: View {
    @ObservedObject var claude: ClaudeBridge
    @LocalState private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @LocalState private var loginProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(L("Open at login", "Abrir quando ligas o Mac"), loginProblem) {
                Toggle(L("Open at login", "Abrir quando ligas o Mac"), isOn: Binding(get: { opensAtLogin }, set: setLogin))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            row(L("Claude alerts", "Avisos do Claude"), claude.problem ?? L("Only Claude Code sessions on this Mac. Adds hooks to Claude Code's settings, after making a copy.", "Só sessões do separador Code neste Mac. Junta avisos às definições do Claude Code e guarda uma cópia antes.")) {
                PillButton(title: claude.isConnected ? L("Turn off", "Desligar") : L("Turn on", "Ligar")) {
                    claude.isConnected ? claude.disconnect() : claude.connect()
                }
            }
            HStack {
                Spacer()
                PillButton(title: L("Quit Notchito", "Sair do Notchito")) { NSApp.terminate(nil) }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    private func row(_ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            control()
        }
        .frame(minHeight: 36)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = L("macOS didn't allow it. See System Settings, General, Login Items.", "O macOS não deixou mudar. Vê em Definições do Sistema, Geral, Itens de início.")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
