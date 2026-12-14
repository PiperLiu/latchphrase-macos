import Foundation

/// AppKit selections use UTF-16 offsets. Prompt slicing uses UTF-8 indices so that it
/// preserves every byte between the selected lines, including mixed line endings.
public enum TextLines {
  public static func count(_ text: String) -> Int {
    var count = 1
    enumerateBreaks(text) { _, _ in
      count += 1; return true
    }
    return count
  }

  static func enumerateBreaks(_ text: String, _ visit: (String.Index, String.Index) -> Bool) {
    let bytes = text.utf8
    var i = bytes.startIndex
    while i != bytes.endIndex {
      let start = i, byte = bytes[i]
      bytes.formIndex(after: &i)
      switch byte {
      case 10: break
      case 13:
        if i < bytes.endIndex && bytes[i] == 10 { bytes.formIndex(after: &i) }
      case 0xC2 where bytes[i] == 0x85:
        bytes.formIndex(after: &i)
      case 0xE2 where bytes[i] == 0x80:
        let next = bytes.index(after: i)
        guard bytes[next] == 0xA8 || bytes[next] == 0xA9 else { continue }
        i = bytes.index(after: next)
      default: continue
      }
      if !visit(start, i) { return }
    }
  }

  public struct Index {
    public private(set) var starts: [Int]
    public init(_ text: String) {
      var offsets = [0]
      var previous = text.utf16.startIndex
      var offset = 0
      enumerateBreaks(text) { _, end in
        offset += text.utf16.distance(from: previous, to: end)
        offsets.append(offset)
        previous = end
        return true
      }
      starts = offsets
    }

    /// Splice the changed logical lines and adjust subsequent UTF-16 offsets. Include
    /// neighbors so inserting or splitting a CRLF is indistinguishable from a full scan.
    @discardableResult
    public mutating func update(_ text: String, edited: NSRange, changeInLength delta: Int) -> NSRange {
      let source = text as NSString
      let previousEnd = NSMaxRange(edited) - delta
      let first = line(at: max(0, edited.location - 1)) - 1
      let following = min(starts.count, line(at: previousEnd) + 1)
      let hasSuffix = following < starts.count
      let lower = starts[first]
      let upper = hasSuffix ? starts[following] + delta : source.length
      guard lower >= 0, lower <= edited.location, previousEnd >= edited.location,
        upper >= NSMaxRange(edited), upper <= source.length
      else {
        self = Index(text)
        return NSRange(location: 0, length: source.length)
      }
      let range = NSRange(location: lower, length: upper - lower)
      let newStarts = Index(source.substring(with: range)).starts
      if delta != 0 {
        for i in following..<starts.count { starts[i] += delta }
      }
      starts.replaceSubrange(
        first..<following, with: newStarts.dropLast(hasSuffix ? 1 : 0).map { $0 + lower })
      return range
    }

    public func line(at offset: Int) -> Int {
      var low = 0, high = starts.count
      while low < high {
        let mid = (low + high) / 2
        if starts[mid] <= offset { low = mid + 1 } else { high = mid }
      }
      return max(1, low)
    }
  }
}
