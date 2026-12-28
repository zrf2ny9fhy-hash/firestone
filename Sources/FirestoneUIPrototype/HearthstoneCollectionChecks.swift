import Foundation

@MainActor enum HearthstoneCollectionChecks {
    // Synthetic v3 snapshot. NumSeen deliberately disagrees with the number owned.
    static func fixture(_ copies:UInt8) -> Data {
        func word(_ value:Int) -> Data {
            withUnsafeBytes(of:UInt32(value).littleEndian) { Data($0) }
        }
        func stack(_ finish:UInt8,_ n:UInt8) -> Data {
            let definition = Data([8,0xea,0xbb,2,16,finish]) // CFM_315
            let stack = Data([10,UInt8(definition.count)]) + definition + Data([18,0,24,n,32,6])
            return Data([10,UInt8(stack.count)]) + stack
        }
        let collection = stack(0,copies) + stack(1,1) + stack(2,1) + stack(3,1)
        var file = word(3) + word(1) + word(1) + Data(count:8)
        for _ in 0..<5 { file += word(1) + word(2) + Data([10,0]) }
        file += Data([0]) + word(0) + Data([1])
        file += word(collection.count) + collection
        file += word(0) + Data([0]) + word(0) + Data([0])
        return file
    }
    static func run(_ verify:(Bool,String)throws->Void) async throws {
        let sample = fixture(2)
        let inventory = try HearthstoneCollection.decode(sample)
        try verify(inventory.copies == ["CFM_315":5],"finish aggregation and ownership")
        var newer = sample, malformed = sample
        newer[0] = 4
        malformed[8] = 255
        for bad in [newer,malformed,Data(sample.dropLast()),sample + Data([0])] {
            try verify((try? HearthstoneCollection.decode(bad)) == nil,"invalid offline collection")
        }

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:dir) }
        let older = dir.appendingPathComponent("offlineData_first_REGION_US.cache")
        let latest = dir.appendingPathComponent("offlineData_second_REGION_CN.cache")
        try fixture(1).write(to:older)
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1)],ofItemAtPath:older.path)
        try sample.write(to:latest)
        let result = try HearthstoneCollection.read(directory:dir)
        try verify(result?.multiple == true && result?.stamp.url.lastPathComponent == latest.lastPathComponent &&
                   result?.collection.copies == inventory.copies,"single latest account")
        let model = RecommendationModel(directory:dir)
        await model.load()
        try verify(model.inventory?.copies == inventory.copies && model.rows.first?.shortage != nil,"automatic comparison")
        try newer.write(to:latest,options:.atomic)
        await model.load(collectionOnly:true)
        try verify(model.collectionWarning.contains("版本") && model.inventory?.copies == inventory.copies,"retain last comparison")
        let json = dir.appendingPathComponent("manual.json")
        try Data(#"[{"id":"CFM_315","count":1}]"#.utf8).write(to:json)
        await model.load(file:json)
        try verify(model.source == .temporary && model.inventory?.copies["CFM_315"] == 1,"temporary manual choice")
        try fixture(0).write(to:latest,options:.atomic)
        await model.load(automatic:true)
        try verify(model.source == .game && model.inventory?.copies["CFM_315"] == 3,"restore automatic comparison")
        print("PASS offline collection, account isolation, failure recovery and automatic deck matching")
    }
}
