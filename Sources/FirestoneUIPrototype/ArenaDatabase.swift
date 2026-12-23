import Foundation
import SQLite3

/// The existing portable book remains available to older clients. Bind the
/// SQLite row to its file revision so edits or resets invalidate the cache.
final class ArenaDatabase {
  private var db: OpaquePointer?
  init?(root: URL) {
    do {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    } catch { return nil }
    let file = root.appendingPathComponent("arena.sqlite")
    guard sqlite3_open(file.path, &db) == SQLITE_OK else { return nil }
    sqlite3_busy_timeout(db, 500)
    guard
      sqlite3_exec(
        db,
        """
        CREATE TABLE IF NOT EXISTS arena_book(
            id INTEGER PRIMARY KEY CHECK (id=1), modified REAL NOT NULL,
            size INTEGER NOT NULL, snapshot BLOB NOT NULL)
        """, nil, nil, nil) == SQLITE_OK
    else { return nil }
  }
  deinit { sqlite3_close(db) }

  private func revision(_ url: URL) -> (Double, Int64)? {
    guard let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
      let date = info.contentModificationDate, let count = info.fileSize
    else { return nil }
    return (date.timeIntervalSince1970, Int64(count))
  }
  func read(matching file: URL) -> DraftBook? {
    guard let (stamp, size) = revision(file) else { return nil }
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard
      sqlite3_prepare_v2(
        db, "SELECT snapshot FROM arena_book WHERE id=1 AND modified=? AND size=?", -1, &stmt, nil)
        == SQLITE_OK
    else { return nil }
    sqlite3_bind_double(stmt, 1, stamp)
    sqlite3_bind_int64(stmt, 2, size)
    guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_blob(stmt, 0) else {
      return nil
    }
    let bytes = Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 0)))
    return try? JSONDecoder().decode(DraftBook.self, from: bytes)
  }
  @discardableResult func store(_ bytes: Data, matching file: URL) -> Bool {
    guard let (stamp, size) = revision(file), size == bytes.count else { return false }
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard
      sqlite3_prepare_v2(
        db, "INSERT OR REPLACE INTO arena_book(id,modified,size,snapshot) VALUES(1,?,?,?)", -1,
        &stmt, nil) == SQLITE_OK
    else { return false }
    sqlite3_bind_double(stmt, 1, stamp)
    sqlite3_bind_int64(stmt, 2, size)
    return bytes.withUnsafeBytes {
      sqlite3_bind_blob64(
        stmt, 3, $0.baseAddress, UInt64($0.count),
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK
        && sqlite3_step(stmt) == SQLITE_DONE
    }
  }
}
