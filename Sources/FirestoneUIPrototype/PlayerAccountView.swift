import SwiftUI

struct PlayerAccountView:View {
    @ObservedObject private var model = CloudHistory.shared
    @ObservedObject private var community = IndependentStats.shared
    @EnvironmentObject private var library:ReferenceLibraryBackend
    @ObservedObject private var training = AnalyticsSharing.training
    @ObservedObject private var analytics = AnalyticsSharing.shared
    @State private var register = true
    @State private var nickname = ""
    @State private var code = ""
    @State private var copied = false
    @State private var manage = false
    @State private var statistics = false
    @State private var showMovies = false
    @State private var count:Int?
    @AppStorage("cloud.v2.legacyPaused") private var paused = false

    private func card<Content:View>(_ title:String,_ icon:String,@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Label(title,systemImage:icon).font(FSFont.ui(16,weight:.semibold)).foregroundStyle(FS.textBright)
            content()
        }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
            .background(FS.surface.opacity(0.65),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(FS.textDim.opacity(0.17)))
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:12) {
                    Image(systemName:"person.crop.circle").font(.system(size:36)).foregroundStyle(FS.accent)
                    VStack(alignment:.leading,spacing:3) {
                        Text(model.player?.nickname ?? "账号与数据").font(FSFont.ui(22,weight:.semibold)).foregroundStyle(FS.textBright)
                        if let user = model.player {
                            Text("个人账号  ·  "+user.id.prefix(8)).foregroundStyle(FS.textDim)
                        } else { Text("游客模式  ·  无需登录即可使用本机战绩和浮窗") }
                    }
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                }
                if model.text != "尚未读取云端战绩" {
                    Text(model.text).foregroundStyle(FS.accent).fixedSize(horizontal:false,vertical:true)
                }
                Group {
                    if let user = model.player {
                        if let secret = user.code { pending(secret) }
                        else {
                            if !user.expired { history(user) }
                            security(user)
                        }
                    } else { guest }
                }.disabled(model.busy)
                HStack {
                    Button("录像设置与播放") { showMovies = true }.sheet(isPresented:$showMovies) { RecordingLibrary() }
                    Text(PlayerService.videoAvailable ? "视频上传需独立授权" : "视频仅保存在本机").foregroundStyle(FS.textDim)
                }
                card("统计与社区贡献","person.3") {
                    HStack {
                        Text("统一设置三个模式")
                        Spacer()
                        FSFilterMenu(selection:Binding(get:{community.choice.rawValue},set:{community.choice = StatsChoice(rawValue:$0) ?? .auto}),
                                     options:StatsChoice.selectable.map(\.rawValue),width:155)
                    }
                    Text("自动选择优先 Firestone，缺少样本时回退到社区或本机。更改统一设置会重置各模式选择。Firestone 仅限授权汇总展示，不进入社区库或 AI 训练。原版排行榜、个人高胜套牌和乱斗接口保持关闭。").foregroundStyle(FS.textDim)
                    Text("基础汇总、扩展统计和 AI 训练逐局样本分别授权。登录、个人同步均不会开启贡献，云端补回的记录会跳过。")
                    HStack {
                        Text((community.consent ? "基础已开启" : "基础已关闭") + "  ·  " + (analytics.enabled ? "扩展已开启" : "扩展已关闭") + (training.enabled ? "  ·  AI 训练已开启" : "  ·  AI 训练已关闭")).foregroundStyle(FS.accent)
                        Spacer()
                        Button("管理贡献与数据源") { statistics = true }
                    }
                }
            }.font(FSFont.ui(13)).foregroundStyle(FS.text).lineSpacing(3)
                .textFieldStyle(.roundedBorder).controlSize(.regular)
                .frame(maxWidth:680).padding(26).frame(maxWidth:.infinity)
        }.background(FS.background)
        .sheet(isPresented:$model.offerUpload) {
            if let user = model.player { LoginPermissions(user:user,model:model) }
        }
        .sheet(isPresented:$statistics) {
            VStack {
                StatisticsSettings()
                Button("完成") { statistics = false }.keyboardShortcut(.cancelAction)
            }.padding().frame(width:650,height:540).background(FS.background)
        }
        .onChange(of:model.player?.token) { _ in code = ""; nickname = ""; manage = false; copied = false }
        .task(id:model.busy) {
            if !model.busy { count = await Task.detached { try? CloudLocal.collect().count }.value }
        }
    }
    @ViewBuilder private var guest:some View {
        card("个人云端","icloud") {
            Picker("",selection:$register) {
                Text("注册新账号").tag(true)
                Text("已有登录码").tag(false)
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:320)
            if register {
                Text("输入昵称即可生成个人登录码。昵称可以重复，换电脑时用登录码找回战绩。")
                HStack {
                    TextField("昵称，最多 24 个字符",text:$nickname)
                    Button("生成登录码") { Task { await model.signIn(register:true,input:nickname) } }
                        .buttonStyle(.borderedProminent).disabled(nickname.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || nickname.unicodeScalars.count > 24)
                }
            } else {
                HStack {
                    SecureField("粘贴完整登录码 FS1-…",text:$code)
                    Button("登录") { Task { await model.signIn(register:false,input:code) } }
                        .buttonStyle(.borderedProminent).disabled(code.isEmpty)
                }
            }
            Text("这是本应用的独立账号。注册只提交昵称，登录后需单独确认绑定本机战绩。")
            if model.owner != nil { Text("本机战绩已绑定，请使用原账号登录。").foregroundStyle(FS.accent) }
            if model.connected { Text("登录后会暂停原有私人备份，旧库和凭据保留。") }
        }
        HStack {
            Button(model.connected ? "查看原有私人备份" : "自建备份设置") { model.show(library) }
            if paused {
                Button("恢复原有私人备份") {
                    if SettingsWindow.confirm("恢复原有连接？","将恢复原来的自动上传设置，请确认本机战绩属于该备份的所有者。") { model.resumeLegacy() }
                }
            }
        }
    }
    private func pending(_ secret:String) -> some View {
        card("保存你的登录码","key.fill") {
            Text("它相当于密码。请存入密码管理器，不要发给其他人。确认后将无法再次查看，暂不支持邮箱找回。")
            Text(secret).font(.system(size:14,design:.monospaced)).textSelection(.enabled)
                .foregroundStyle(FS.accent).padding(12).background(FS.background,in:RoundedRectangle(cornerRadius:6))
            HStack {
                Button(copied ? "已复制" : "复制登录码") {
                    let board = NSPasteboard.general
                    board.clearContents()
                    copied = board.setString(secret,forType:.string)
                }
                Spacer()
                Button("我已保存登录码") { model.savedCode(); copied = false }.buttonStyle(.borderedProminent)
            }
        }
    }
    private func history(_ user:PlayerSession) -> some View {
        card("个人战绩","icloud") {
            HStack {
                Text(count.map { "本机可备份  \($0) 条" } ?? "正在读取本机记录")
                Spacer()
                Button("查看云端战绩") { model.show(library) }
            }
            if model.owner != nil && model.owner != user.id {
                Text(CloudFailure.differentOwner.rawValue).foregroundStyle(FS.accent)
            } else {
                Text("包含构筑、乱斗、战棋和竞技场的对局详情。先存本机，开启自动上传后联网补传至个人账号。服务管理员有数据库访问权限。补回时只添加缺失记录。")
                HStack {
                    Button(model.canUpload ? (model.autoSync ? "立即上传" : "开启自动上传") : "绑定并自动上传") { sync(false) }.buttonStyle(.borderedProminent)
                    Button(model.canUpload ? "补回缺失记录" : "绑定并从云端补回") { sync(true) }
                    Spacer()
                    if model.canUpload {
                        Toggle("自动上传",isOn:$model.autoSync).toggleStyle(.switch).controlSize(.small)
                    }
                }
                Text("每个 macOS 用户只能绑定一个账号。退出登录不会清除本机记录，多人共用电脑请分开使用 macOS 用户。").foregroundStyle(FS.textDim)
            }
        }
    }
    private func sync(_ restore:Bool) {
        let title = restore ? "从个人云端补回缺失记录？" : "开启自动上传并同步本机全部战绩？"
        let body = "请确认这台电脑上的战绩都属于你。绑定后其他账号不能在此同步。" +
            (restore ? "已有记录将保留，补回的战绩不会用于社区贡献。" : "战绩先保存在本机，联网后自动上传。可随时关闭，社区贡献设置不变。")
        if SettingsWindow.confirm(title,body) { Task { await model.connectHistory(restore:restore) } }
    }
    private func security(_ user:PlayerSession) -> some View {
        card("登录与安全","lock.shield") {
            if let pending = user.pendingRotation {
                Text("更换结果尚未确认。请保留原登录码，复制备用码后使用原码重试更换。若已在其他设备完成更换，请使用该设备保存的新码。")
                Button("复制备用码") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(pending,forType:.string)
                }
            }
            HStack {
                if !user.expired {
                    Button(manage ? "收起" : "更换登录码或删除账号") { manage.toggle(); code = "" }
                }
                Spacer()
                Button("退出登录") { Task { await model.signOut() } }
            }
            if manage && !user.expired {
                SecureField("输入当前登录码进行验证",text:$code)
                HStack {
                    Button("更换登录码") {
                        if SettingsWindow.confirm("更换登录码？","旧码会立即失效，其他设备将退出。请及时保存新码。") {
                            let old = code.trimmingCharacters(in:.whitespacesAndNewlines)
                            code = ""
                            Task { await model.rotate(old) }
                        }
                    }
                    Spacer()
                    Button("删除个人云端账号",role:.destructive) {
                        if SettingsWindow.confirm("永久删除账号及其云端战绩？","无法撤销。本机记录和独立社区贡献均会保留。") {
                            let old = code.trimmingCharacters(in:.whitespacesAndNewlines)
                            code = ""
                            Task { await model.signOut(deleteCode:old) }
                        }
                    }
                }.disabled(code.isEmpty)
            }
        }
    }
}

private struct LoginPermissions:View {
    let user:PlayerSession
    @ObservedObject var model:CloudHistory
    @ObservedObject private var community = IndependentStats.shared
    @ObservedObject private var analytics = AnalyticsSharing.shared
    @ObservedObject private var training = AnalyticsSharing.training
    @ObservedObject private var recorder = MatchRecording.shared
    @State private var backup = false
    @State private var basic = false
    @State private var extended = false
    @State private var samples = false
    @State private var record = false
    @State private var movies = false
    @State private var videoAI = false

    private func option(_ title:String,_ detail:String,_ value:Binding<Bool>) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Toggle(title,isOn:value).toggleStyle(.checkbox).font(FSFont.ui(14,weight:.semibold)).foregroundStyle(FS.textBright)
            Text(detail).padding(.leading,22).foregroundStyle(FS.text).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("选择保存和分享方式").font(FSFont.ui(21,weight:.semibold)).foregroundStyle(FS.accent)
            Text("欢迎，"+user.nickname+"。所有新增选项均可跳过。已有设置保持不变。")
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    option("自动上传个人战绩和事件回放","确认本机历史都属于你后再开启。将绑定本机，上传已有和后续战绩至个人云端，断网先存本地。服务管理员有数据库访问权限。", $backup)
                    if !community.consent {
                        option("贡献基础社区统计","本机历史的职业、英雄、卡牌、选择、胜负和名次计数，不含逐局记录。", $basic)
                    }
                    if !analytics.enabled {
                        option("贡献扩展统计","按版本、段位、职业、对手职业、时长、回合、单卡和卡表指纹提交分类计数。", $extended)
                    }
                    if !training.enabled {
                        option("允许开发者导出逐局样本，用于 AI 训练","包括已有和后续对局的完整卡表、分段、留换和抽打、选将、阵容、竞技场选牌及结果。无昵称、日志或视频。同设备样本可关联，仍有识别风险。已导出的副本和已训练模型不会自动撤回。", $samples)
                    }
                    Text("扩展与训练各取最近 60 场构筑或乱斗、40 场战棋和 12 轮竞技场。各项贡献通过随机设备标识更新，网络服务可见 IP，30 天未更新后过期。在账号页可分别关闭并删除服务器贡献。").foregroundStyle(FS.textDim)
                    if !recorder.enabled {
                        option("本机自动录制炉石窗口","仅录对局窗口，不录声音或桌面。可能含昵称、聊天内容，约 12 MB/分钟。需要 macOS 屏幕录制权限。", $record)
                    }
                    if PlayerService.videoAvailable {
                        option("将新录制的视频备份至个人云端","视频可能包含昵称与聊天内容。需同时开启个人战绩上传。",$movies).disabled(!backup)
                        option("单独允许开发者使用新视频训练 AI","开发者可以导出并查看视频，撤回不影响已导出的副本或已训练模型。",$videoAI).disabled(!backup || !movies)
                    } else { Text("视频云存储未启用。本机视频不会上传或用于 AI 训练。").foregroundStyle(FS.textDim) }
                }.padding(.trailing,8)
            }
            HStack {
                Button("跳过，保留原设置") { model.offerUpload = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("确认所选") {
                    guard user.token == model.player?.token else { return }
                    model.offerUpload = false
                    if basic && !community.consent { community.setConsent(true) }
                    if extended && !analytics.enabled { analytics.set(true) }
                    if samples && !training.enabled { training.set(true) }
                    if record { recorder.set(true) }
                    if backup {
                        if movies && PlayerService.videoAvailable { VideoBackup.shared.enable(user,training:videoAI) }
                        Task { if user.token == model.player?.token { await model.connectHistory(restore:false) } }
                    }
                }.buttonStyle(.borderedProminent).disabled(model.busy || analytics.busy || training.busy)
            }
        }.font(FSFont.ui(13)).foregroundStyle(FS.text).padding(22).frame(width:580,height:560).background(FS.background)
    }
}
