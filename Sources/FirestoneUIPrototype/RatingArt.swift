import SwiftUI

struct SmallLadderMedal: View {
    let rank:String?
    let mode:String
    var body: some View {
        if LadderMedal.parts(rank) != nil && ["Standard","Wild","标准","狂野"].contains(mode) {
            LadderMedal(rank:rank,mode:mode).scaleEffect(0.54).frame(width:23,height:23)
        }
    }
}

struct BGCrown: View {
    let duos: Bool
    var width: CGFloat = 22
    var body: some View {
        if let art = LadderMedal.asset(duos ? "battlegrounds-duo" : "battlegrounds") {
            Image(nsImage:art).resizable().interpolation(.high).scaledToFit()
                .frame(width:width,height:width*244/282)
                .accessibilityLabel(duos ? "双人战棋" : "单人战棋")
        }
    }
}

struct BGRatingMedal: View {
    let score: Int?
    let duos: Bool
    var body: some View {
        ZStack {
            BGCrown(duos:duos,width:48)
            Text(score.map(String.init) ?? "–")
                .font(.system(size:12,weight:.black,design:.rounded)).monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.77).frame(width:39)
                .shadow(color:.black,radius:0.6,x:-1,y:1).shadow(color:.black,radius:0.6,x:1,y:1)
                .shadow(color:.black,radius:0.6,x:0,y:-1).offset(y:6)
        }.frame(width:49,height:42)
    }
}

struct ArenaEmblem: View {
    var underground: Bool
    var size: CGFloat = 30
    var body: some View {
        if let image = LadderMedal.asset(underground ? "arena_underground" : "arena_new", ext:"webp") {
            Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
                .frame(width:size,height:size).accessibilityLabel(underground ? "地下竞技场" : "竞技场")
        }
    }
}

struct ArenaWinsMedal: View {
    let wins: Int?
    var size: CGFloat = 32
    var body: some View {
        Group {
            if let wins, (0...12).contains(wins), let image = LadderMedal.asset("arena\(wins)wins") {
                Image(nsImage:image).resizable().interpolation(.high).scaledToFit().accessibilityLabel("\(wins) 胜")
            } else { Text("–") }
        }.frame(width:size,height:size)
    }
}
