import SwiftUI
@testable import FirestoneUIPrototype

// Same workspace alongside stable Firestone. No overlay, cloud or updater.
@main
struct Lab: App {
    @State private var mode = AIMode.bg
    @State private var openBudget = CommandLine.arguments.contains("--budget-review")

    init() {
        FSFonts.registerAll()
        if CommandLine.arguments.contains("--check-budget") {
            do {
                let a = try AIBudgetArchive.load()
                if let d = a.items.first(where:{ $0.step.task == "plan" }) {
                    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
                    defer { try? FileManager.default.removeItem(at:tmp) }
                    var test = AIBudgetArchive(folder:tmp,build:a.build,items:[d],annotations:[:])
                    try test.annotate(d,reason:"腾位置")
                    let file = tmp.appendingPathComponent("sale-intents.json")
                    let saved = try JSONDecoder().decode([String:String].self,from:Data(contentsOf:file))
                    guard saved[d.key] == "腾位置" else { exit(1) }
                    try test.annotate(d,reason:"")
                    guard test.annotations.isEmpty else { exit(1) }
                }
                print("PASS Swift budget replay",a.build,a.items.count,a.items.filter(\.correct).count)
                exit(0)
            } catch { print(error); exit(1) }
        }
        if CommandLine.arguments.contains("--check") {
            do {
                guard try AICheck.run(),
                      TrainingRoom.url("12345", huya:false)?.absoluteString == "https://www.douyu.com/12345",
                      TrainingRoom.url("https://www.huya.com/demo?trace=1", huya:true)?.absoluteString == "https://www.huya.com/demo",
                      TrainingRoom.url("https://www.huya.com.evil.invalid/demo", huya:true) == nil,
                      TrainingRoom.url("https://www.douyu.com/123", huya:true) == nil,
                      TrainingRoom.url("https://user@www.huya.com/demo", huya:true) == nil else { exit(1) }
                print("PASS official room URLs")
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
                    .sheet(isPresented:$openBudget) { AIBudgetReview() }
            }.frame(minWidth:940,minHeight:650).preferredColorScheme(.dark)
        }.defaultSize(width:1120,height:800)
    }
}
