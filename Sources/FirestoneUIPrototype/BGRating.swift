import Foundation
import SwiftUI
import Vision

struct BGRatingReading: Equatable {
  var score: Int?
  var delta: Int?
  var place: Int?
}

enum BGRatingVision {
  private struct Word {
    var text: String
    var x, y, h: CGFloat
  }
  static func number(_ text: String, signed: Bool = false) -> Int? {
    let value = text.replacingOccurrences(of: "−", with: "-")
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
    // Coordinates are relative to the game's center and playable height.
    let rect = result
      ? CGRect(x:w/2-h*0.40,y:CGFloat(cg.height)-h*0.93,width:h*0.80,height:h*0.83)
      : CGRect(x:w/2+h*0.30,y:CGFloat(cg.height)-h*0.87,width:h*0.30,height:h*0.17)
    guard let roi = cg.cropping(to:rect.integral) else { return nil }
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = result ? ["zh-Hans","en-US"] : ["en-US"]
    request.usesLanguageCorrection = false
    request.recognitionLevel = .accurate
    request.minimumTextHeight = result ? 0.016 : 0.055
    try? VNImageRequestHandler(cgImage:roi).perform([request])
    let words:[Word] = (request.results ?? []).compactMap { row in
      guard let best = row.topCandidates(1).first, best.confidence > 0.35 else { return nil }
      let b = row.boundingBox
      return Word(text:best.string,x:b.midX,y:1-b.midY,h:b.height)
    }
    if !result {
      let scores = words.filter { abs($0.x-0.51) < 0.165 && abs($0.y-0.53) < 0.19 && $0.h > 0.095 }
        .compactMap { number($0.text) }
      guard scores.count == 1 else { return nil }
      return .init(score:scores[0])
    }
    // Reject incidental numbers on the board. Only use a rating-labelled
    // result or a central signed change next to an explicit final placement.
    let label = words.first { $0.text.range(of:"rating|积分|评分|等级分|分数|等級分|積分|評分",options:[.regularExpression,.caseInsensitive]) != nil }
    let place = words.compactMap { token -> Int? in
      guard abs(token.x-0.5) < 0.25,token.text.range(of:"第\\s*[1-8]\\s*名|[1-8](st|nd|rd|th)\\s*place",options:[.regularExpression,.caseInsensitive]) != nil else { return nil }
      return Int(token.text.filter(\.isNumber))
    }.first
    guard label != nil || place != nil else { return nil }
    var scores = Set<Int>(), changes = Set<Int>()
    for word in words where abs(word.x-0.5) < 0.30 {
      guard let label else {
        if word.y > 0.4, let n = number(word.text,signed:true) { changes.insert(n) }
        continue
      }
      guard abs(word.y-label.y)<0.19 else { continue }
      let cleaned = word.text.replacingOccurrences(of:"(?i)rating|等级积分|等级分|积分|评分|分数|等級分|積分|評分|[:：()（）]",with:" ",options:.regularExpression)
      for part in cleaned.split(separator:" ") {
        if let n = number(String(part),signed:true) { changes.insert(n) }
        if let n = number(String(part)), part.count >= 3 { scores.insert(n) }
      }
    }
    let reading = BGRatingReading(score:scores.count == 1 ? scores.first : nil,
      delta:changes.count == 1 ? changes.first : nil,place:place)
    return reading == BGRatingReading() ? nil : reading
  }
}

@MainActor final class BGRatingScanner {
  private var task: Task<Void,Never>?
  private var last = Date.distantPast
  private var stage = ""
  private var candidate: BGRatingReading?
  private var repeats = 0
  func reset() {
    task?.cancel()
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
      Date().timeIntervalSince(last) > (result ? 0.8 : 1.4) else { return }
    last = Date()
    task = Task { [weak self] in
      let reading = await Task.detached(priority:.utility) {
        guard let image = await DeckSelectOCR.captureWindow() else { return BGRatingReading?.none }
        return BGRatingVision.read(image,result:result,titleFraction:title/area.height)
      }.value
      guard !Task.isCancelled, let self, self.stage == key else { return }
      self.task = nil
      guard LiveOverlay.gameRect() == area, let reading else { self.candidate = nil; self.repeats = 0; return }
      self.repeats = self.candidate == reading ? self.repeats + 1 : 1
      self.candidate = reading
      guard self.repeats >= 2 else { return }
      if result, let gameID { store.settle(reading,gameID:gameID) }
      else if let score = reading.score { store.lobbyScore(score) }
    }
  }
}
