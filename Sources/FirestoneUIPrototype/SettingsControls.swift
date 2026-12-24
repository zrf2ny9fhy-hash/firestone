import SwiftUI
import AppKit

struct FirestoneSwitch: ToggleStyle {
  var tint:Color = SC.gold
  func makeBody(configuration: Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      HStack(spacing:8) {
        configuration.label
        Capsule().fill(.black.opacity(0.3))
          .overlay(Capsule().stroke(tint.opacity(0.75),lineWidth:1))
          .overlay(alignment:configuration.isOn ? .trailing : .leading) {
            Circle().fill(tint.opacity(configuration.isOn ? 1 : 0.26)).frame(width:10,height:10).padding(4)
          }.frame(width:31,height:19)
          .animation(.easeOut(duration:0.12),value:configuration.isOn)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "开" : "关")
  }
}

struct SettingsRange:View {
  let item:SettingsItemDef
  @Binding var value:Double
  @State private var editing = false
  @State private var hovered = false
  @FocusState private var focus:Bool
  private var low:Double { item.min ?? 0 }
  private var high:Double { item.max ?? 100 }
  private var sizes:Bool { item.id.hasSuffix("Scale") }
  private var text:String { String(Int(value))+(item.unit ?? (sizes ? "%" : "")) }
  var body:some View {
    GeometryReader { geo in
      let w = max(1,geo.size.width-14)
      let pos = w*(value-low)/(high-low)
      ZStack(alignment:.topLeading) {
        Rectangle().fill(SC.line).frame(width:w,height:2).offset(x:7,y:13)
        Rectangle().fill(SC.gold).frame(width:pos,height:2).offset(x:7,y:13)
        if sizes {
          ForEach(0..<3,id:\.self) { n in
            VStack(spacing:1) {
              Circle().fill(SC.side).overlay(Circle().stroke(SC.line)).frame(width:13,height:13)
              Text(["小","中","大"][n]).font(FSFont.ui(11)).foregroundStyle(SC.dim)
            }.frame(width:14).offset(x:CGFloat(n)*w/2,y:7)
          }
        }
        Circle().fill(SC.gold).frame(width:14,height:14).offset(x:pos,y:7)
        if hovered || focus {
          Text(text).font(FSFont.ui(10)).padding(.horizontal,4).background(SC.side)
            .offset(x:min(max(0,pos-15),max(0,w-38)),y:-8).allowsHitTesting(false)
        } else if !sizes && high > 100 {
          Text(text).font(FSFont.ui(10)).foregroundStyle(SC.dim).offset(x:min(pos+12,w-36),y:21)
        }
        Slider(value:$value,in:low...high,step:1).opacity(0.001)
          .focused($focus).accessibilityLabel(item.label).accessibilityValue(text)
          .frame(height:28).allowsHitTesting(false)
      }.frame(width:geo.size.width,height:36,alignment:.topLeading).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged { e in
          focus = true
          let target = (low+(high-low)*min(1,max(0,(e.location.x-7)/w))).rounded()
          if value != target { value = target }
        })
        .onHover { hovered = $0 }
        .contextMenu { Button("输入精确数值…") { editing = true } }
        .popover(isPresented:$editing) {
          HStack {
            Text(item.label)
            TextField(item.label,value:$value,format:.number.grouping(.never)).frame(width:86)
              .onSubmit { editing = false }
            Text(item.unit ?? "")
          }.padding()
        }.help(text+" · 右键可输入精确数值")
    }.frame(height:36)
  }
}

struct SettingsChoice: View {
  @ObservedObject var backend:SettingsCenterBackend
  let item:SettingsItemDef
  @Binding var value:String
  @State private var hover = false
  @State private var expanded = false
  @State private var active: String?
  var body:some View {
    Button { expanded.toggle() } label: {
      HStack(spacing:3) {
        Text(backend.tr(value)).lineLimit(1).minimumScaleFactor(0.75)
        Spacer(minLength:0)
        Image(systemName:expanded ? "chevron.up" : "chevron.down").font(.system(size:10,weight:.bold))
      }.padding(.horizontal,10).frame(width:156,height:33).background(SC.panel2)
        .border(hover || expanded ? SC.gold : SC.line).contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hover = $0 }
      .accessibilityLabel(backend.tr(item.label)).accessibilityValue(backend.tr(value))
      .accessibilityIdentifier("settings.choice."+item.id)
      .popover(isPresented:$expanded,arrowEdge:.bottom) {
        let options = item.options ?? []
        ScrollView {
          VStack(spacing:0) {
            ForEach(options,id:\.self) { option in
              Button {
                expanded = false
                value = option
              } label: {
                HStack {
                  Text(backend.tr(option)).lineLimit(1).minimumScaleFactor(0.7)
                  Spacer()
                  if option == value { Image(systemName:"checkmark") }
                }.padding(.horizontal,9).frame(width:200,height:29)
                  .background(active == option ? SC.panel2 : SC.side)
                  .foregroundStyle(option == value ? SC.gold : Color.primary).contentShape(Rectangle())
              }.buttonStyle(.plain).onHover { active = $0 ? option : nil }
            }
          }
        }.frame(width:200,height:CGFloat(min(10,options.count))*29)
          .background(SC.side).onExitCommand { expanded = false }.onDisappear { active = nil }
      }
  }
}
