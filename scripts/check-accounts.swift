import SwiftUI
import AVFoundation
@testable import FirestoneUIPrototype

@main @MainActor struct AccountChecks {
    static func main() async throws {
        _ = NSApplication.shared
        let root = ReferenceLibraryCache.directoryURL
        precondition(root.lastPathComponent.hasPrefix("Firestone-check-"))
        defer { try? FileManager.default.removeItem(at:root) }
        let movieURL = root.appendingPathComponent("fixture.mp4")
        let movie = try WindowMovie(url:movieURL,width:640,height:360)
        for i in 0..<30 {
            var buffer:CVPixelBuffer?
            precondition(CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_32BGRA,nil,&buffer)==kCVReturnSuccess)
            let frame = buffer!
            CVPixelBufferLockBaseAddress(frame,[])
            memset(CVPixelBufferGetBaseAddress(frame),Int32(i*6),CVPixelBufferGetDataSize(frame))
            CVPixelBufferUnlockBaseAddress(frame,[])
            movie.append(frame,at:CMTime(value:Int64(i),timescale:15))
            try await Task.sleep(for:.milliseconds(24))
        }
        let done = await movie.finish()
        precondition(done)
        let asset = AVURLAsset(url:movieURL)
        let video = try await asset.loadTracks(withMediaType:.video)
        let audio = try await asset.loadTracks(withMediaType:.audio)
        let duration = try await asset.load(.duration)
        precondition(video.count==1 && audio.isEmpty && duration.seconds>1)
        precondition(MatchRecording.match(LiveSnapshot()) == nil)
        print("PASS generated frame encoding, MP4 readback, no audio, no recording in lobby")
        let suite = "account-test-"+UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let binding = AccountBinding(prefs)
        try binding.claim("a")
        try binding.claim("a")
        do { try binding.claim("b"); fatalError("changed owner") } catch CloudFailure.differentOwner {}
        binding.release("b")
        precondition(binding.owner == "a")
        binding.release("a")
        try binding.claim("b")
        var account = PlayerSession(id:"a",nickname:"fixture",token:"fixture",expires:Int(Date().timeIntervalSince1970)+90)
        precondition(account.shouldOfferUpload(owner:nil,automatic:false))
        precondition(account.shouldOfferUpload(owner:"a",automatic:false))
        precondition(!account.shouldOfferUpload(owner:"a",automatic:true))
        precondition(!account.shouldOfferUpload(owner:"b",automatic:false))
        account.code = "unsaved"
        precondition(!account.shouldOfferUpload(owner:nil,automatic:false))
        print("PASS login reminder, bound owner, enabled account and unsaved code")
        let t = Date(timeIntervalSince1970:1000)
        var plan = CloudUploadPlan()
        plan.network(false,now:t)
        plan.changed(now:t)
        precondition(!plan.ready(enabled:true,busy:false,now:t.addingTimeInterval(600)))
        plan.network(true,now:t)
        precondition(!plan.ready(enabled:false,busy:false,now:t))
        precondition(!plan.ready(enabled:true,busy:true,now:t))
        precondition(plan.ready(enabled:true,busy:false,now:t))
        plan.begin(now:t)
        plan.finish(success:false,now:t)
        precondition(!plan.ready(enabled:true,busy:false,now:t.addingTimeInterval(29)))
        precondition(plan.ready(enabled:true,busy:false,now:t.addingTimeInterval(30)))
        plan.network(false,now:t)
        plan.network(true,now:t)
        precondition(plan.ready(enabled:true,busy:false,now:t))
        plan.begin(now:t)
        plan.finish(success:true,now:t)
        precondition(!plan.ready(enabled:true,busy:false,now:t.addingTimeInterval(299)))
        plan.changed(now:t)
        precondition(plan.ready(enabled:true,busy:false,now:t.addingTimeInterval(4)))
        var restarted = CloudUploadPlan()
        restarted.network(true,now:t)
        precondition(restarted.ready(enabled:true,busy:false,now:t))
        print("PASS offline deferral, reconnect, pause, busy, retry, change and restart")
        let original = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FirestoneUIPrototype")
        var match = LiveMatch()
        match.type = "GT_RANKED"
        match.me = 1
        match.outcome = true
        let deck = DeckSummary(id:"fixture",deckName:"fixture",archetype:"",heroClass:"Mage",format:"Standard",
                               rank:"Diamond",totalGames:0,totalWins:0,daysAgo:0,usedLabel:"",cards:[],replays:[])
        let g = LocalGame(FinishedMatch(key:"fixture",match:match,deck:nil),deck:deck)
        let rows = try CommandLine.arguments.contains("--personal") ? CloudLocal.collect(root:original)
            : [CloudRow("constructed",g.id,g.started,"test","test",g)]
        var inserted = 0
        for row in rows {
            let data = Data(row.payload!.utf8)
            var invalid = row
            invalid.id = String(repeating:"0",count:64)
            do { _ = try CloudRestore.insert(invalid,data); fatalError("accepted wrong ID") } catch CloudFailure.invalid {}
            if try CloudRestore.insert(row,data) { inserted += 1 }
            if try CloudRestore.insert(row,data) { fatalError("overwrote local record") }
        }
        let ids = try CloudRestore.excluded()
        let verified = try CloudLocal.collect()
        let keys = Set(rows.map(\.id))
        print("restored",inserted,"verified",verified.count,"excluded from contribution",ids.count,"input",rows.count)
        precondition(ids == keys && Set(verified.map(\.id)) == keys)
        print("PASS owner lock, ID validation, missing-only restore, community exclusions")
    }
}
