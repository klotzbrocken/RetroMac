import SwiftUI

/// What fits the theme: its apps and games, setting one up, and the BIOS setup.
extension LookTab {
    func setup(_ theme: ThemeBundle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { back() } label: { Label(L("Back"), systemImage: "chevron.left").font(.system(size: 12.5)).foregroundColor(.rmAccentText) }
                    .buttonStyle(.plain)
                Spacer(minLength: 0)
                Text(L("Escape leaves it, F10 saves into your changes.")).font(.rmSecondary).foregroundColor(.rmTextSecondary)
            }
            .frame(height: 24)
            LookBootView(theme: theme, what: .setup, bios: session.all.bios, onSave: { session.all.bios = $0 }, onSetup: {}, onEnd: { back() })
                .aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity)
        }
    }

    // MARK: - Matching apps and games

    @ViewBuilder var offerList: some View {
        let parts = [("Apps", offers.filter { !$0.isGame }), ("Games", offers.filter(\.isGame))].filter { !$0.1.isEmpty }
        ForEach(parts, id: \.0) { name, list in
            RMCard(title: "Matching " + name.lowercased(), subtitle: "Installing and opening happen at once; what is installed stays with Discard.", bodyPadding: 0) {
                VStack(spacing: 0) { ForEach(list) { card($0).padding(.horizontal, RMSpacing.card) } }
            }
        }
    }

    private func card(_ o: LookOffer) -> some View {
        let error = o.isGame ? games.errors[o.id] : apps.errors[o.id]
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: icon(o)).resizable().scaledToFit().frame(width: 32, height: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).lineLimit(1)
                    Text(error ?? detail(o)).font(.rmSecondary).foregroundColor(error == nil ? .rmTextSecondary : .rmDanger)
                        .lineLimit(error == nil ? 2 : nil).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if let t = o.game { gameActions(t) } else { appActions(o) }
            }
            .frame(minHeight: 52)
            Rectangle().fill(Color.rmDivider).frame(height: 1)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(o.name)
    }

    private func installed(_ o: LookOffer) -> URL? { o.app.flatMap(AppCatalog.installedURL) }
    private func icon(_ o: LookOffer) -> NSImage {
        if o.isGame {
            return DesktopIconsController.loadIconImage(for: .init(name: o.name, icon: "", type: o.id), theme: theme, size: 32)
        }
        if let url = installed(o) { return NSWorkspace.shared.icon(forFile: url.path) }
        if o.id == "ferramp", let url = theme?.iconResource("reamp.png"), let img = NSImage(contentsOf: url) { return img }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
    private func detail(_ o: LookOffer) -> String {
        if let t = o.game, games.activeID == t.id { return games.status }
        if o.isGame || installed(o) != nil || o.app.map(AppCatalog.isInstalled) == true { return L(o.purpose) }
        if apps.activeID == o.id { return L("Installing now\u{2026}") }
        let from: String
        switch o.app?.source {
        case .github, .terminal, nil: from = "GitHub"
        case .direct(let url): from = url.host ?? ""
        case .appStore: from = "Mac App Store"
        case .castaway: from = o.app?.page.host ?? ""
        }
        return L(o.purpose) + " \u{00B7} " + from
    }

    @ViewBuilder private func appActions(_ o: LookOffer) -> some View {
        if apps.activeID == o.id {
            ProgressView().controlSize(.small).accessibilityLabel(L("Installing now\u{2026}"))
        } else if let a = o.app {
            if AppCatalog.isInstalled(a) {
                Button(L("Open")) { apps.open(a) }.buttonStyle(RMDefaultButtonStyle())
            } else if case .appStore(let url) = a.source {
                Button("App Store") { NSWorkspace.shared.open(url) }.buttonStyle(RMDefaultButtonStyle())
            } else {
                Button(L(apps.errors[a.id] == nil ? "Install" : "Try again")) { apps.install(a) }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(apps.activeID != nil)
            }
        }
    }

    @ViewBuilder private func gameActions(_ t: InternetArchive.Title) -> some View {
        let busy = games.activeID != nil, here = games.installed.contains(t.id), failed = games.errors[t.id] != nil
        if games.activeID == t.id {
            if games.indeterminate || games.fraction == 0 { ProgressView().controlSize(.small).accessibilityLabel(L("Installing now\u{2026}")) }
            else { ProgressView(value: games.fraction).frame(width: 80).accessibilityLabel(L("Installing now\u{2026}")) }
        } else if here {
            if t.shareware != nil, !InternetArchive.isFullVersion(t, InternetArchive.installedFiles(t)) {
                Button(L(failed ? "Choose another folder\u{2026}" : "Add full version\u{2026}")) { games.importFullVersion(t) }
                    .buttonStyle(RMGhostButtonStyle()).disabled(busy)
            }
            if t.engine.isInstalled || t.engine == .bundled { Button(L("Play")) { quiet(); games.play(t) }.buttonStyle(RMDefaultButtonStyle()) }
            else { Button(String(format: L("Install %@"), t.engine.name)) { games.download(t) }.buttonStyle(RMDefaultButtonStyle()).disabled(busy) }
        } else if t.shareware == nil, !t.freelyDistributable {
            // One way only: straight to the file dialog, which names what is wanted.
            Button(L(failed ? "Choose another folder\u{2026}" : "Set up\u{2026}")) { games.importFullVersion(t) }
                .buttonStyle(RMDefaultButtonStyle()).disabled(busy)
        } else {
            Button(L("Set up\u{2026}")) { open = .game(t.id) }.buttonStyle(RMDefaultButtonStyle()).disabled(busy)
        }
    }

    func gameSetup(_ t: InternetArchive.Title) -> some View {
        let failed = games.errors[t.id], busy = games.activeID != nil
        let done = { if games.errors[t.id] == nil, open == .game(t.id) { back() } }
        let engine = t.engine.isInstalled || t.engine == .bundled ? "" : " + \(t.engine.name) \(t.engine.sizeNote)"
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("How do you want to play?")).font(.rmBody).foregroundColor(.rmTextSecondary)
            HStack(alignment: .top, spacing: 12) {
                if !t.freelyDistributable {
                    option(L(failed == nil ? "Choose game files\u{2026}" : "Choose another folder\u{2026}"), L("Full version from your own copy") + engine) {
                        games.importFullVersion(t, done: done)
                    }
                }
                if let s = t.shareware {
                    option(L(s.source == .quake2Demo ? "Install demo" : "Install shareware"), "\(s.episode), \(s.sizeNote)" + engine) {
                        games.downloadShareware(t, done: done)
                    }
                } else if t.freelyDistributable {
                    option(String(format: L("Install %@"), t.name), InternetArchive.sizeText(t.bytes) + engine) { games.download(t) }
                }
            }
            .disabled(busy)
            if games.activeID == t.id {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Installing now\u{2026}") + " " + games.status).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            if let failed { Text(failed).font(.rmSecondary).foregroundColor(.rmDanger).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: games.installed) { now in if now.contains(t.id), games.errors[t.id] == nil { done() } }
    }
    private func option(_ name: String, _ note: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
                Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: RMRadius.card).fill(Color.rmSurface))
            .overlay(RoundedRectangle(cornerRadius: RMRadius.card).strokeBorder(Color.rmBorderStrong, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
