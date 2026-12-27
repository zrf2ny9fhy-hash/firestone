import AppKit
import SwiftUI

/// Offsets are relative to a scene's reference layout, not the desktop.
/// Transparent overlays never need to intercept game events outside edit mode.
@MainActor final class OverlayPosition: ObservableObject {
  static let shared = OverlayPosition()
  @Published private(set) var editing = false
  @Published private var offsets: [String: [Double]]
  private let defaults: UserDefaults
  private var timer: Timer?
  private var positionsLocked = false
  private let storage = "hud.positions.v1"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    offsets = defaults.dictionary(forKey: storage) as? [String: [Double]] ?? [:]
  }

  var snapshot:[String:[Double]] { offsets }
  func restore(_ values:[String:[Double]]) {
    offsets = values
    defaults.set(values,forKey:storage)
  }

  // Do not rewrite either stored attack position. Remember the original window
  // aspect and title inset once for legacy positions, before the next resize.
  func arenaAttackReference(window:CGSize,field:CGFloat) -> CGSize {
    let key = "hud.arena.attack.reference"
    if let pair = defaults.array(forKey:key) as? [Double], pair.count == 2,
       pair.allSatisfy({ $0.isFinite && $0 > 0 }) {
      return CGSize(width:pair[0],height:pair[1])
    }
    let reference = CGSize(width:window.width/field,height:window.height/field)
    if !CommandLine.arguments.contains("--ui-check") {
      defaults.set([Double(reference.width),Double(reference.height)],forKey:key)
    }
    return reference
  }
  func watch() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 0.075, repeats: true) { _ in
      MainActor.assumeIsolated {
        let locked = SettingsCenterBackend.shared.flag("lockWidgetPositions",false)
        let edit = NSEvent.modifierFlags.contains(.option) && !locked
        // place() initializes new panels. Only a mode change needs to
        // refresh input on all existing windows between placements.
        if self.editing != edit || self.positionsLocked != locked {
          self.positionsLocked = locked
          if self.editing != edit { self.editing = edit }
          for case let p as OverlayPanel in NSApp.windows where p.isVisible { p.refreshInput() }
        }
        CounterHover.shared.poll()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }
  func delta(_ key: String, in size: CGSize) -> CGPoint {
    guard let pair = offsets[key], pair.count == 2 else { return .zero }
    return CGPoint(x: pair[0] * size.width, y: pair[1] * size.height)
  }
  func save(_ key: String, delta: CGPoint, in size: CGSize) {
    guard size.width > 0, size.height > 0 else { return }
    offsets[key] = [delta.x / size.width, delta.y / size.height]
    defaults.set(offsets, forKey: storage)
  }
  func reset(_ key: String) {
    offsets[key] = nil
    defaults.set(offsets, forKey: storage)
  }
  func resetAll() {
    offsets = [:]
    defaults.removeObject(forKey: storage)
  }

  static func clamp(_ frame: CGRect, in bounds: CGRect) -> CGRect {
    var r = frame
    r.origin.x = max(bounds.minX, min(bounds.maxX - r.width, r.minX))
    r.origin.y = max(bounds.minY, min(bounds.maxY - r.height, r.minY))
    return r
  }
}

// Make room for a 110% card and its glow without changing the layout width.
// Rounding once per side keeps the inset reversible for every integral width.
enum TrackerGutter {
  static func side(forColumn width:CGFloat) -> CGFloat { (width / 10).rounded() }
  static func side(forWindow width:CGFloat) -> CGFloat { (width / 12).rounded() }
  static func columnWidth(_ width:CGFloat) -> CGFloat { width - 2 * side(forWindow:width) }
}

/// Option-drag is handled before NSHostingView, so moving a control can never
/// click the control beneath it (particularly the reconnect button).
final class OverlayPanel: NSPanel {
  var acceptsTextEntry = false
  override var canBecomeKey:Bool { acceptsTextEntry || super.canBecomeKey }
  private var origin = CGRect.zero, bounds = CGRect.zero
  private var offsetSpace = CGSize.zero
  private var key = ""
  private var pass = false
  private var topAnchored = false
  private(set) var gutter: CGFloat = 0
  var trackerFrame: CGRect { frame.insetBy(dx:gutter,dy:0) }
  private func offset(of frame:CGRect) -> CGPoint {
    CGPoint(x:frame.minX+gutter-origin.minX, y:topAnchored ? frame.maxY-origin.maxY : frame.minY-origin.minY)
  }
  private var directStart: (mouse: CGPoint, frame: CGRect)?
  private var moveBounds:CGRect {
    guard key.hasPrefix("bg."), key.hasSuffix(".pool"),
          !SettingsCenterBackend.shared.flag("bgsMinionsListKeepInBounds") else { return bounds }
    return NSScreen.screens.max(by: { a,b in
      let x = a.frame.intersection(bounds), y = b.frame.intersection(bounds)
      return x.width*x.height < y.width*y.height
    })?.visibleFrame ?? bounds
  }
  func dragDirectly(end: Bool) {
    guard !SettingsCenterBackend.shared.flag("lockWidgetPositions",false), !key.isEmpty, !moving else { return }
    let mouse = NSEvent.mouseLocation
    if directStart == nil {
      guard !end else { return }
      directStart = (mouse, frame)
    }
    guard let initial = directStart else { return }
    let f = OverlayPosition.clamp(
      initial.frame.offsetBy(dx: mouse.x - initial.mouse.x, dy: mouse.y - initial.mouse.y),
      in: moveBounds)
    setFrameOrigin(f.origin)
    if end {
      directStart = nil
      OverlayPosition.shared.save(
        key, delta: offset(of:f), in: offsetSpace)
    }
  }
  private var start: (mouse: CGPoint, frame: CGRect)?
  private var outlined = false
  private var freeMove = false
  var freeDragEnabled: Bool { freeMove && !pass && !SettingsCenterBackend.shared.flag("lockWidgetPositions",false) }
  // Header and content scale with window width via hudWidth. Intercept only
  // the header, so buttons and the scroll view still receive normal events.
  private var dragHeaderRatio: CGFloat = 0
  private var dragTrailingRatio: CGFloat = 0
  private func inDragHeader(_ event:NSEvent) -> Bool {
    guard !pass, dragHeaderRatio > 0 else { return false }
    let point = event.locationInWindow
    return point.y >= frame.height - frame.width * dragHeaderRatio
      && point.y <= frame.height && point.x >= 0 && point.x < frame.width * (1 - dragTrailingRatio)
  }
  var moving: Bool { start != nil }
  func place(_ key: String, base: CGRect, in area: CGRect, pass: Bool, freeMove: Bool = false, dragHeaderRatio: CGFloat = 0, dragTrailingRatio: CGFloat = 0,
             alignTop: Bool = false, avoiding deck: CGRect? = nil, contentAspect: CGFloat = 0, cardOverflow:Bool = false, fixedSize:Bool = false, preScaled:Bool = false, opacity:CGFloat = 1, offsetSpace:CGSize? = nil) {
    if self.key != key || bounds != area {
      start = nil
      directStart = nil
    }
    self.key = key
    topAnchored = alignTop
    self.pass = pass
    self.freeMove = freeMove
    self.dragHeaderRatio = dragHeaderRatio
    self.dragTrailingRatio = dragTrailingRatio
    let prefs = SettingsCenterBackend.shared
    let zoom = preScaled || key.isEmpty || base.size == area.size || key.hasPrefix("arena.") ? 1 : prefs.factor("globalWidgetScale")
    var scaled = base.zoomed(zoom, in:area, alignTop:alignTop)
    if dragHeaderRatio > 0 { scaled.origin.y = base.maxY - scaled.height }
    let base = scaled
    let alpha = min(1,prefs.factor("globalWidgetOpacity") * opacity)
    if alphaValue != alpha { alphaValue = alpha }
    origin = base
    bounds = area
    self.offsetSpace = offsetSpace ?? area.size
    refreshInput()
    guard !moving, directStart == nil else { return }
    let d = OverlayPosition.shared.delta(key, in: self.offsetSpace)
    var target = key.isEmpty ? base : base.offsetBy(dx:d.x,dy:d.y)
    if alignTop {
      // Scrolling takes overflow. A longer list must not push its header up.
      // hudWidth scales by the final integral window width. Leave a small
      // margin for the last row's hover highlight, even at fractional zoom.
      let top = min(target.maxY,bounds.maxY)
      let width = OverlayPosition.clamp(target,in:bounds).integral.width
      let desired = contentAspect > 0 ? ceil(width * contentAspect) + 4 : target.height
      let height = min(desired,max(80,top - bounds.minY))
      target.origin.y = top - height
      target.size.height = height
    }
    if !key.isEmpty { target = OverlayPosition.clamp(target, in:moveBounds) }
    // Keep the timer and grouped counters clear of the deck, without rewriting saved offsets.
    if let deck, target.integral.intersects(deck) {
      if deck.minX - target.width - 5 >= area.minX { target.origin.x = deck.minX - target.width - 5 }
      else if deck.maxX + target.width + 5 <= area.maxX { target.origin.x = deck.maxX + 5 }
    }
    // CGRect.integral rounds both edges outwards. For two identical attack
    // discs that can change the diameter as a function of the drag offset.
    if fixedSize {
      target = CGRect(x:target.minX.rounded(),y:target.minY.rounded(),
                      width:ceil(target.width),height:ceil(target.height))
    } else {
      target = target.integral
    }
    gutter = cardOverflow ? TrackerGutter.side(forColumn:target.width) : 0
    if gutter > 0 {
      target = OverlayPosition.clamp(target.insetBy(dx:-gutter,dy:0), in:moveBounds)
    }
    if frame != target { setFrame(target, display:true) }
  }

  func refreshInput() {
    if moving && SettingsCenterBackend.shared.flag("lockWidgetPositions",false) { start = nil }
    let edit = OverlayPosition.shared.editing
    let ignore = pass && !edit && !moving
    if ignoresMouseEvents != ignore { ignoresMouseEvents = ignore }
    guard outlined != edit, !key.isEmpty else { return }
    outlined = edit
    contentView?.wantsLayer = true
    contentView?.layer?.borderColor = NSColor.systemOrange.cgColor
    contentView?.layer?.borderWidth = edit ? 1.5 : 0
  }
  // The compact column has no system scroller. Route wheel and trackpad deltas
  // to its clip view, including momentum, without enabling a transient track.
  private func scrollColumn(_ event: NSEvent) -> Bool {
    guard gutter > 0, !pass, event.scrollingDeltaY != 0, let contentView else { return false }
    func findScroll(_ view:NSView) -> NSScrollView? {
      if let view = view as? NSScrollView { return view }
      for child in view.subviews {
        if let scroll = findScroll(child) { return scroll }
      }
      return nil
    }
    guard let scroll = findScroll(contentView) else { return false }
    let clip = scroll.contentView
    let document = clip.documentRect
    let limit = document.maxY - clip.bounds.height
    guard limit > document.minY else { return true }
    let unit = event.hasPreciseScrollingDeltas ? clip.bounds.height / max(1,frame.height) : 28
    var point = clip.bounds.origin
    point.y = min(limit, max(document.minY, point.y - event.scrollingDeltaY * unit))
    clip.scroll(to:point)
    scroll.reflectScrolledClipView(clip)
    return true
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .scrollWheel && scrollColumn(event) { return }
    if !key.isEmpty && !SettingsCenterBackend.shared.flag("lockWidgetPositions",false) {
      switch event.type {
      case .leftMouseDown
      where event.modifierFlags.contains(.option) || OverlayPosition.shared.editing
        || freeDragEnabled || inDragHeader(event):
        if event.clickCount == 2 {
          OverlayPosition.shared.reset(key)
          let reset = CGRect(x:origin.minX.rounded()-gutter,
                             y:topAnchored ? origin.maxY.rounded()-frame.height : origin.minY.rounded(),
                             width:frame.width,height:frame.height)
          setFrame(OverlayPosition.clamp(reset, in: moveBounds), display: true)
        } else {
          start = (convertPoint(toScreen:event.locationInWindow), frame)
        }
        return
      case .leftMouseDragged, .leftMouseUp:
        if let start {
          let mouse = convertPoint(toScreen:event.locationInWindow)
          let f = OverlayPosition.clamp(
            start.frame.offsetBy(dx: mouse.x - start.mouse.x, dy: mouse.y - start.mouse.y),
            in: moveBounds)
          setFrameOrigin(f.origin)
          if event.type == .leftMouseUp {
            self.start = nil
            OverlayPosition.shared.save(
              key, delta: offset(of:f), in: offsetSpace
            )
            refreshInput()
          }
          return
        }
      default: break
      }
    }
    super.sendEvent(event)
  }
  override func orderOut(_ sender: Any?) {
    start = nil
    directStart = nil
    super.orderOut(sender)
  }
}

// Small indicators share a click-through window. Only their own rectangle
// is draggable and each has a separate offset.
struct HUDMarker: ViewModifier {
  @ObservedObject var layout = OverlayPosition.shared
  let key: String
  let point: CGPoint
  let size: CGSize
  @GestureState private var movement = CGSize.zero
  @MainActor static func center(key:String,point:CGPoint,size:CGSize) -> CGPoint {
    let d = OverlayPosition.shared.delta(key,in:size)
    return CGPoint(x:min(size.width - 16,max(16,point.x + d.x)),
                   y:min(size.height - 12,max(12,point.y + d.y)))
  }
  func body(content: Content) -> some View {
    let p = Self.center(key:key,point:point,size:size)
    let cx = p.x, cy = p.y
    return content.overlay {
      if layout.editing {
        Rectangle().fill(Color.orange.opacity(0.16)).border(Color.orange)
          .contentShape(Rectangle())
          .onTapGesture(count: 2) { layout.reset(key) }
          .gesture(
            DragGesture(coordinateSpace: .global).updating($movement) { value, state, _ in
              state = value.translation
            }.onEnded { value in
              let x = min(size.width - 16, max(16, cx + value.translation.width))
              let y = min(size.height - 12, max(12, cy + value.translation.height))
              layout.save(key, delta: CGPoint(x: x - point.x, y: y - point.y), in: size)
            })
      }
    }.position(x: cx + movement.width, y: cy + movement.height)
  }
}
extension View {
  func hudMarker(_ key: String, x: CGFloat, y: CGFloat, in size: CGSize) -> some View {
    modifier(HUDMarker(key: key, point: CGPoint(x: x, y: y), size: size))
  }
}

extension CGRect {
  func zoomed(_ factor:CGFloat, in area:CGRect, alignTop:Bool = false) -> CGRect {
    guard factor != 1, width > 0, height > 0 else { return self }
    if alignTop {
      let scale = max(0.05,min(factor,area.width/width))
      let h = min(height*scale,area.height)
      return CGRect(x:midX-width*scale/2,y:maxY-h,width:width*scale,height:h)
    }
    let scale = max(0.05,min(factor,area.width/width,area.height/height))
    return insetBy(dx:width*(1-scale)/2, dy:height*(1-scale)/2)
  }
}
