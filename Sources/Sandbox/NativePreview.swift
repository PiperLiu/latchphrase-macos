import AVFAudio
import AppKit
import ImageIO
import SwiftUI

struct MarkdownPreview: View {
  let source: String
  var fontSize: CGFloat = 14
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 16) {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
          if block.hasPrefix("```") {
            Text(block.components(separatedBy: "\n").dropFirst().dropLast().joined(separator: "\n"))
              .font(.system(size: fontSize, design: .monospaced))
              .frame(maxWidth: .infinity, alignment: .leading).padding(14)
              .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
          } else if block.hasPrefix("#") {
            let level = block.prefix(while: { $0 == "#" }).count
            Text(block.dropFirst(level).trimmingCharacters(in: .whitespaces))
              .font(
                .system(size: fontSize * (level == 1 ? 1.95 : (level == 2 ? 1.45 : 1.14)), weight: .semibold)
              )
              .padding(.top, 8)
          } else {
            Text(inline(block)).font(.system(size: fontSize + 1)).lineSpacing(6)
          }
        }
      }.frame(maxWidth: 720, alignment: .leading).padding(32).frame(maxWidth: .infinity)
    }
    .environment(\.openURL, OpenURLAction { _ in .discarded })
  }
  var blocks: [String] {
    var result: [String] = []; var code: [String]?; var paragraph: [String] = []
    for line in source.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(
      String.init)
    {
      if line.hasPrefix("```") {
        if var current = code {
          current.append(line); result.append(current.joined(separator: "\n")); code = nil
        } else {
          if !paragraph.isEmpty { result.append(paragraph.joined(separator: "\n")); paragraph = [] };
          code = [line]
        }
      } else if code != nil {
        code?.append(line)
      } else if line.isEmpty || line.hasPrefix("#") {
        if !paragraph.isEmpty { result.append(paragraph.joined(separator: "\n")); paragraph = [] }
        if !line.isEmpty { result.append(line) }
      } else {
        paragraph.append(line)
      }
    }
    if !paragraph.isEmpty { result.append(paragraph.joined(separator: "\n")) }
    if let code { result.append(code.joined(separator: "\n") + "\n```") }
    return result
  }
  func inline(_ value: String) -> AttributedString {
    var attributed =
      (try? AttributedString(
        markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(value)
    for run in attributed.runs where run.link != nil { attributed[run.range].link = nil }
    return attributed
  }
}

struct ImagePreview: View {
  let data: Data
  @State private var zoom = 1.0
  var boundedImage: NSImage? {
    guard
      let source = CGImageSourceCreateWithData(
        data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0, width <= 16384, height <= 16384,
      width * height <= 40_000_000
    else { return nil }
    // Decode only frame zero. NSImage(data:) otherwise retains every TIFF representation / GIF frame,
    // including frames whose dimensions were never checked above.
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 4096,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let raster = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
      raster.width <= 4096, raster.height <= 4096
    else { return nil }
    let image = NSImage(size: NSSize(width: raster.width, height: raster.height))
    image.addRepresentation(NSBitmapImageRep(cgImage: raster))
    return image
  }
  var body: some View {
    VStack(spacing: 0) {
      ScrollView([.horizontal, .vertical]) {
        if let image = boundedImage {
          Image(nsImage: image).resizable().scaledToFit()
            .frame(width: min(760, image.size.width) * zoom).padding(32)
        } else {
          ContentUnavailableView(L("Cannot decode image"), systemImage: "photo")
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack {
        Image(systemName: "minus.magnifyingglass"); Slider(value: $zoom, in: 0.25...3).frame(width: 160);
        Image(systemName: "plus.magnifyingglass"); Text("\(Int(zoom * 100))%").monospacedDigit()
      }.padding(10)
    }
  }
}

struct AudioPreview: View {
  let data: Data
  let name: String
  @State private var player: AVAudioPlayer?
  @State private var playing = false
  @State private var failure = false
  var body: some View {
    VStack(spacing: 20) {
      Image(systemName: "waveform").font(.system(size: 64, weight: .ultraLight)).foregroundStyle(.secondary)
      Text(name).font(.title3)
      if failure {
        Text(L("This audio format could not be opened."))
      } else {
        Button(playing ? L("Pause") : L("Play"), systemImage: playing ? "pause.fill" : "play.fill") {
          if playing { player?.pause() } else { player?.play() }; playing.toggle()
        }.buttonStyle(.borderedProminent)
        Text(L("Played from memory. No audio file is extracted.")).font(.caption).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .onAppear {
        do { player = try AVAudioPlayer(data: data); player?.prepareToPlay() } catch { failure = true }
      }
      .onDisappear {
        player?.stop(); player = nil
      }
  }
}
