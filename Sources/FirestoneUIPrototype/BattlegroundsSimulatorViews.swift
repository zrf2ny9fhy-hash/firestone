import AppKit
import SwiftUI

struct BattlegroundsSimulatorView: View {
    @EnvironmentObject private var backend: BattlegroundsSimulatorBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Turn \(backend.turn)").font(FSFont.ui(14)).foregroundStyle(FS.text)
                Spacer()
                Button { store.flash("Place minions on both boards, then press Simulate") } label: {
                    Image(systemName: "questionmark.circle").font(.system(size: 18)).foregroundStyle(FS.text)
                }.buttonStyle(.plain).help("Simulator help")
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(spacing: 8) {
                        heroRow(health: backend.topHealth)
                        boardRow(backend.topBoard, top: true)
                        globals(top: true)
                        resultsRow
                        globals(top: false)
                        boardRow(backend.displayedBottomBoard, top: false)
                        heroRow(health: backend.bottomHealth)
                        actionFooter
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func heroRow(health: Int) -> some View {
        HStack(spacing: 10) {
            Spacer()
            heroPowerBadge
            RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .top, endPoint: .bottom))
                .frame(width: 66, height: 78)
                .overlay(Image(systemName: "person.fill").font(.system(size: 30)).foregroundStyle(FS.background))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(FS.accent, lineWidth: 2))
                .overlay(alignment: .bottomTrailing) {
                    Text(verbatim: "\(health)").font(FSFont.ui(20, weight: .bold)).foregroundStyle(FS.loss).padding(3)
                        .background(FS.background, in: RoundedRectangle(cornerRadius: 3)).offset(x: 8, y: 8)
                }
            heroPowerBadge
            Spacer()
        }
    }

    private var heroPowerBadge: some View {
        ZStack {
            Circle().fill(FS.surfaceRaised.opacity(0.7)).frame(width: 36, height: 36).overlay(Circle().stroke(FS.accent, lineWidth: 1))
            Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(FS.accent)
            Text("11").font(FSFont.ui(10, weight: .bold)).foregroundStyle(FS.textBright)
                .padding(2).background(FS.background, in: Circle()).offset(x: 16, y: -14)
        }.frame(width: 48, height: 48)
    }

    private func boardRow(_ minions: [SimulatorMinion], top: Bool) -> some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            ForEach(Array(minions.enumerated()), id: \.element.id) { index, minion in
                minionCard(minion, highlighted: top && index == 0)
            }
            Spacer(minLength: 0)
        }
    }

    private func minionCard(_ minion: SimulatorMinion, highlighted: Bool) -> some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(hex: 0x5b4a78), Color(hex: 0x22182d)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 64, height: 74)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(highlighted ? FS.accent : FS.text.opacity(0.25), lineWidth: highlighted ? 2 : 1))
            VStack(spacing: 2) {
                Circle().fill(FS.accent.opacity(0.35)).frame(width: 24, height: 24)
                    .overlay(Image(systemName: minion.symbol).font(.system(size: 11)).foregroundStyle(FS.textBright))
            }
            HStack {
                Text(verbatim: "\(minion.attack)").font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 3).background(FS.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 2))
                Spacer()
                Text(verbatim: "\(minion.health)").font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 3).background(FS.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 2))
            }.padding(.horizontal, 2).padding(.bottom, 1)
            if minion.golden {
                Text("★").font(.system(size: 11)).foregroundStyle(FS.accent).offset(y: -62)
            }
        }.frame(width: 64, height: 78)
    }

    private func globals(top: Bool) -> some View {
        HStack(spacing: 18) {
            Spacer()
            VStack(alignment: .leading, spacing: 5) {
                Text("Global effects").font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.textDim)
                globalField("Undead Army", value: top ? $backend.topGlobalUndead : $backend.bottomGlobalUndead)
                globalField("Eternal Legion", value: top ? $backend.topGlobalEternal : $backend.bottomGlobalEternal)
            }.frame(width: 150, alignment: .leading)
            Spacer().frame(width: 520)
            Spacer()
        }
    }

    private func globalField(_ title: String, value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            Text(title).font(FSFont.ui(11)).foregroundStyle(FS.text).frame(width: 76, alignment: .leading)
            TextField("0", value: value, format: .number).textFieldStyle(.plain).multilineTextAlignment(.center)
                .font(FSFont.ui(12)).foregroundStyle(FS.textBright)
                .frame(width: 44, height: 22).background(FS.surfaceRaised.opacity(0.45))
                .overlay(Rectangle().stroke(FS.line, lineWidth: 1))
        }
    }

    private var resultsRow: some View {
        HStack(spacing: 14) {
            Button("Simulate") { Task { await backend.simulate() } }
                .buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                .frame(width: 112, height: 30).background(FS.tabInactive.opacity(0.65))
            Spacer()
            HStack(spacing: 15) {
                resultColumn("Win", "99.2%", FS.win)
                resultColumn("Tie", "0.8%", FS.text)
                resultColumn("Loss", "0.0%", FS.loss)
            }
            Rectangle().fill(FS.line).frame(width: 1, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("⚔ 11.5").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textBright)
                Text("⚔ 5.0").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.loss)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("☠ 99.2%").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.win)
                Text("☠ 0.0%").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.loss)
            }
            Spacer()
            Button("Reposition") { backend.repositioned.toggle() }
                .buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                .frame(width: 112, height: 30).background(FS.tabInactive.opacity(0.65))
        }.padding(.horizontal, 10)
    }

    private func resultColumn(_ title: String, _ value: String, _ colour: Color) -> some View {
        VStack(spacing: 3) {
            Text(title).font(FSFont.ui(11)).foregroundStyle(FS.text)
            Text(value).font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(colour)
            Image(systemName: "play.fill").font(.system(size: 7)).foregroundStyle(FS.text).frame(width: 17, height: 13).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
        }
    }

    private var actionFooter: some View {
        HStack(spacing: 14) {
            Spacer()
            Button("Import") { store.flash("Import board from clipboard is not wired") }.buttonStyle(.plain).foregroundStyle(FS.accent)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("BGSIM-TURN9-7-15-MOCK", forType: .string)
                store.flash("Simulator setup copied to clipboard")
            }.buttonStyle(.plain).foregroundStyle(FS.accent)
            Button("Reset") { backend.reset(); store.flash("Simulator reset to the reference board") }.buttonStyle(.plain).foregroundStyle(FS.accent)
        }.font(FSFont.ui(13)).padding(.top, 2)
    }
}
