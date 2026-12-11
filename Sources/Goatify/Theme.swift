import SwiftUI

enum Theme {
  static let window = Color(red: 28 / 255, green: 29 / 255, blue: 34 / 255).opacity(0.94)
  static let popover = Color(red: 40 / 255, green: 41 / 255, blue: 47 / 255).opacity(0.98)
  static let green = Color(red: 30 / 255, green: 215 / 255, blue: 96 / 255)
  static let autoplay = Color(red: 138 / 255, green: 215 / 255, blue: 165 / 255)
  static let error = Color(red: 1, green: 0.45, blue: 0.42)
  static let text = Color(white: 0.95)
  static let bright = Color(white: 0.85)
  static let secondary = Color(red: 163 / 255, green: 167 / 255, blue: 174 / 255)
  static let muted = Color(red: 139 / 255, green: 144 / 255, blue: 151 / 255)
  static let faint = Color(red: 125 / 255, green: 130 / 255, blue: 138 / 255)
  static let dim = Color(red: 111 / 255, green: 116 / 255, blue: 124 / 255)
  static let raised = Color.white.opacity(0.06)
  static let selected = Color.white.opacity(0.08)
  static let line = Color.white.opacity(0.07)
  static let track = Color.white.opacity(0.1)
  static let progress = Color(white: 0.91)
}

extension View {
  func hairline(_ edge: VerticalEdge) -> some View {
    overlay(alignment: edge == .top ? .top : .bottom) { Theme.line.frame(height: 1) }
  }
}

// The Command Line Tools lack SwiftUI's macro plugin, and `@State` resolves to its macro, so the property wrapper is reached through this alias.
typealias ViewState<Value> = State<Value>
