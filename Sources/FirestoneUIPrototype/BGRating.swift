import Foundation
import SwiftUI
import Vision

struct BGRatingReading: Equatable {
  var score: Int?
  var delta: Int?
  var place: Int?

  // The total can still be counting up when the signed change is already final.
  func stableChange(since prior:Self?, before:Int?) -> Self? {
    guard let before, let prior, let place, place == prior.place,
          let delta, delta != 0, prior.delta == delta,
          let first = prior.score, let last = score, first != last else { return nil }
    let final = before + delta
    let interval = min(before,final)...max(before,final)
    guard interval.contains(first), interval.contains(last),
          abs(final-last) < abs(final-first) else { return nil }
    return .init(delta:delta,place:place)
  }
}

enum BGRatingVision {
  struct Word {
    var text: String
    var x, y, h: CGFloat
  }
  static func number(_ text: String, signed: Bool = false) -> Int? {
    let value = text.folding(options:.widthInsensitive, locale:nil).replacingOccurrences(of: "−", with: "-")
      .replacingOccurrences(of:"–",with:"-").replacingOccurrences(of:"—",with:"-")
      .replacingOccurrences(of: "＋", with: "+").replacingOccurrences(of: "，", with: ",")
      .replacingOccurrences(of: ",", with: "").replacingOccurrences(of:" ",with:"")
    let pattern = signed ? "^[+-][0-9]{1,3}$" : "^[0-9]{1,5}$"
    guard value.range(of:pattern,options:.regularExpression) != nil,
          let n = Int(value), (signed ? -600...600 : 0...30000).contains(n) else { return nil }
    return n
  }

  static func read(_ cg: CGImage, result: Bool, titleFraction: CGFloat) -> BGRatingReading? {
    let w = CGFloat(cg.width), h = CGFloat(cg.height)*(1-titleFraction)
    guard w > 600,h > 360 else { return nil }
    let top = CGFloat(cg.height)-h
    // A label and a number can be one OCR line or two separate lines.
    let bounds = result
      ? CGRect(x:w/2-h*0.55,y:top+h*0.055,width:h*1.10,height:h*0.89)
      : CGRect(x:w/2+h*0.275,y:top+h*0.10,width:h*0.35,height:h*0.205)
    let rect = bounds.integral.intersection(CGRect(x:0,y:0,width:w,height:CGFloat(cg.height)))
    guard let roi = cg.cropping(to:rect) else { return nil }
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["zh-Hans","en-US"]
    request.usesLanguageCorrection = false
    request.recognitionLevel = .accurate
    request.minimumTextHeight = 0.012
    try? VNImageRequestHandler(cgImage:roi).perform([request])
    let words:[Word] = (request.results ?? []).compactMap { row in
      guard let best = row.topCandidates(1).first, best.confidence > 0.3 else { return nil }
      let b = row.boundingBox
      return Word(text:best.string,x:(rect.minX+b.midX*rect.width-w/2)/h,
                  y:(rect.minY+(1-b.midY)*rect.height-top)/h,h:b.height*rect.height/h)
    }
    return parse(words,result:result)
  }

  static func parse(_ input:[Word],result:Bool) -> BGRatingReading? {
    let labels = #"(?i)rating|mmr|积分|積分|评分|評分|等级分?|等級分?|分数|分數|战棋分"#
    func clean(_ text:String) -> String {
      text.precomposedStringWithCompatibilityMapping.folding(options:.widthInsensitive,locale:nil).replacingOccurrences(of:" ",with:"")
        .replacingOccurrences(of:"−",with:"-").replacingOccurrences(of:"–",with:"-")
        .replacingOccurrences(of:"—",with:"-").replacingOccurrences(of:",",with:"")
    }
    let tokens = input.filter { $0.h >= 0.009 }.map { Word(text:clean($0.text),x:$0.x,y:$0.y,h:$0.h) }
    let anchors = tokens.filter { $0.text.range(of:labels,options:.regularExpression) != nil }
    var place:Int?
    if result {
      for word in tokens where abs(word.x) < 0.19 && (0.28...0.76).contains(word.y) {
        if let r = word.text.range(of:#"(?i)第[1-8一二三四五六七八]名|[1-8](st|nd|rd|th)place|排名[:：]?[1-8]"#,options:.regularExpression) {
          place = word.text[r].compactMap(\.wholeNumberValue).first
          break
        }
      }
      guard !anchors.isEmpty || place != nil else { return nil }
    }
    var changes = Set<Int>(), scores = Set<Int>()
    for word in tokens {
      if !result && (abs(word.x-0.448) > 0.10 || abs(word.y-0.218) > 0.065) { continue }
      let linked = anchors.contains { abs(word.x-$0.x) < 0.21 && abs(word.y-$0.y) < 0.115 }
      let scoreSlot = !result && abs(word.x-0.453) < 0.054 && abs(word.y-0.22) < 0.042 && word.h > 0.014
      let center = result && place != nil && abs(word.x) < 0.185 && (0.34...0.785).contains(word.y)
      guard linked || scoreSlot || center else { continue }
      if let n = number(word.text), (linked || scoreSlot || (center && n >= 100)) {
        scores.insert(n)
        continue
      }
      if result, let delta = number(word.text,signed:true) { changes.insert(delta); continue }
      guard word.text.range(of:labels,options:.regularExpression) != nil
         || word.text.range(of:#"^[0-9]{1,5}\(?[+-][0-9]{1,3}\)?$"#, options:.regularExpression) != nil else { continue }
      let parts = word.text.replacingOccurrences(of:#"[^0-9+-]+"#,with:" ",options:.regularExpression)
        .replacingOccurrences(of:"+",with:" +").replacingOccurrences(of:"-",with:" -")
      for part in parts.split(separator:" ") {
        if result, let n = number(String(part),signed:true) { changes.insert(n) }
        else if let n = number(String(part)) { scores.insert(n) }
      }
    }
    let reading = BGRatingReading(score:scores.count == 1 ? scores.first : nil,
      delta:changes.count == 1 ? changes.first : nil,place:place)
    return reading == BGRatingReading() ? nil : reading
  }
}

// The number may still be animating. Require two observations of the
// rating screen, but leave numeric stability checks to the score recorder.
struct BGSettlementDetector {
  private var previous = false
  mutating func observe(_ reading:BGRatingReading?) -> Bool {
    let visible = reading?.score != nil || reading?.delta != nil
    defer { previous = visible }
    return previous && visible
  }
}

@MainActor final class BGRatingScanner {
  private var settlement = BGSettlementDetector()
  private var task: Task<Void,Never>?
  private var last = Date.distantPast
  private var stage = ""
  private var candidate: BGRatingReading?
  private var repeats = 0
  func reset() {
    task?.cancel()
    settlement = BGSettlementDetector()
    task = nil
    candidate = nil
    repeats = 0
    stage = ""
    last = .distantPast
  }
  func update(stage next:String, gameID:String?, title:CGFloat, area:CGRect, store:BGStore) {
    let key = next+"|"+(gameID ?? "")
    if stage != key {
      reset()
      stage = key
      if next == "lobby" { DeckSelectOCR.requestPermissionIfNeeded() }
    }
    let result = next == "result"
    guard result || next == "lobby", task == nil,
      CGPreflightScreenCaptureAccess() else {
      if (result || next == "lobby") && task == nil { store.ratingUnavailable("请允许 Firestone 录制屏幕") }
      return
    }
    guard
      Date().timeIntervalSince(last) > (result ? 0.32 : (repeats < 2 ? 0.52 : 2.0)) else { return }
    last = Date()
    task = Task { [weak self] in
      let reading = await Task.detached(priority:.utility) {
        guard let image = await DeckSelectOCR.captureWindow() else { return BGRatingReading?.none }
        let reading = BGRatingVision.read(image,result:result,titleFraction:title/area.height)
        // A fast concession can skip the result card and remain in GAMEPLAY.
        if result && reading == nil {
          return BGRatingVision.read(image,result:false,titleFraction:title/area.height)
        }
        return reading
      }.value
      guard !Task.isCancelled, let self, self.stage == key else { return }
      self.task = nil
      let current = LiveOverlay.gameRect() == area ? reading : nil
      // A lobby score also covers a skipped result while the scene lags.
      if result, let gameID, self.settlement.observe(current) {
        store.observeSettlement(gameID:gameID)
      }
      guard let reading = current else {
        self.candidate = nil; self.repeats = 0
        if !result && store.lobbyRating == nil { store.ratingUnavailable("等待显示战棋大厅积分") }
        return
      }
      if result, let gameID, let game = store.live?.game, game.id == gameID,
         let confirmed = reading.stableChange(since:self.candidate,before:game.before) {
        store.settle(confirmed,gameID:gameID)
      }
      self.repeats = self.candidate == reading ? self.repeats + 1 : 1
      self.candidate = reading
      guard self.repeats >= 2 else { return }
      if result, let gameID, reading.place != nil || reading.delta != nil { store.settle(reading,gameID:gameID) }
      else if let score = reading.score { store.lobbyScore(score) }
    }
  }
}
