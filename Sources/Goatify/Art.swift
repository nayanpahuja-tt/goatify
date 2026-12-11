import AppKit
import SwiftUI

@MainActor
enum ArtCache {
  private static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/dev.goatify.app/art")
  private static let allowed = /^https:\/\/i\.scdn\.co\/image\/([A-Za-z0-9]+)$/
  static var images: [String: NSImage] = [:]
  private static var loading: [String: Task<NSImage?, Never>] = [:]

  static func cached(_ url: URL?) -> NSImage? {
    guard let url, let id = id(url) else { return nil }
    return images[id]
  }

  private static func id(_ url: URL) -> String? {
    url.absoluteString.wholeMatch(of: allowed).map { String($0.1) }
  }

  static func image(_ url: URL?) async -> NSImage? {
    guard let url, let id = id(url) else { return nil }
    if let image = images[id] { return image }
    if let task = loading[id] { return await task.value }
    let file = dir.appendingPathComponent("\(id).jpg")
    let task = Task<NSImage?, Never> {
      if let image = NSImage(contentsOf: file) { return image }
      guard let (data, response) = try? await URLSession.shared.data(from: url),
            (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data) else { return nil }
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try? data.write(to: file, options: .atomic)
      return image
    }
    loading[id] = task
    let image = await task.value
    loading[id] = nil
    if let image { images[id] = image }
    return image
  }
}

struct ArtView<Placeholder: View>: View {
  let url: URL?
  let size: CGSize
  let radius: CGFloat
  @ViewBuilder let placeholder: () -> Placeholder
  @ViewState private var image: NSImage?

  var body: some View {
    ZStack {
      if let shown = image ?? ArtCache.cached(url) {
        Image(nsImage: shown).resizable().aspectRatio(contentMode: .fill)
      } else {
        placeholder()
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    .task(id: url) { image = await ArtCache.image(url) }
  }
}

extension ArtView where Placeholder == ArtPlaceholder {
  init(url: URL?, side: CGFloat, radius: CGFloat, symbol: String = "music.note") {
    self.init(url: url, size: CGSize(width: side, height: side), radius: radius) { ArtPlaceholder(symbol: symbol) }
  }
}

struct ArtPlaceholder: View {
  var symbol = "music.note"

  var body: some View {
    ZStack {
      Theme.raised
      Image(systemName: symbol).foregroundStyle(Theme.dim)
    }
  }
}
