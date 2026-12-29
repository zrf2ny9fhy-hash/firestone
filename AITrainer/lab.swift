import SwiftUI
@testable import FirestoneUIPrototype

// Same workspace alongside stable Firestone. No overlay, cloud or updater.
@main
struct Lab: App {
    @State private var mode = AIMode.bg

    init() {
        FSFonts.registerAll()
        if CommandLine.arguments.contains("--check") {
            do {
                guard try AICheck.run() else { exit(1) }
                print("PASS AI coaching")
                exit(0)
            } catch { exit(1) }
        }
    }

    var body: some Scene {
        Window("Firestone · AI 实验",id:"lab") {
            VStack(spacing:0) {
                HStack(spacing:24) {
                    Text("FIRESTONE").font(FSFont.ui(16,weight:.bold)).foregroundStyle(FS.accent)
                    ForEach(AIMode.allCases) { item in
                        Button { mode = item } label: {
                            Text(item.title).font(FSFont.ui(16,weight:.semibold))
                                .foregroundStyle(mode == item ? FS.accent : FS.text)
                                .frame(width:105,height:52)
                                .overlay(alignment:.bottom) {
                                    if mode == item { Rectangle().fill(FS.accent).frame(height:3) }
                                }
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                    Text("本机实验版").foregroundStyle(FS.textDim)
                }.padding(.horizontal,28).background(FS.rail)
                AIWorkspace(mode:mode,standalone:true).id(mode)
            }.frame(minWidth:940,minHeight:650).preferredColorScheme(.dark)
        }.defaultSize(width:1120,height:800)
    }
}
