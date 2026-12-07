// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

// Renders the launch-screen images from the bundled brand icon.
//
// App icons (iOS AppIcon set, Android mipmaps, adaptive and monochrome
// layers) and web icons come finished from the Campi Anhalt developer kit and
// are copied, not generated (`apps/mobile/README.md`, "Branding"). Only the
// launch logos need a transparent margin around the squircle icon, which the
// kit does not provide; this script draws them deterministically.
//
// Run from apps/mobile: swift tool/generate_brand_assets.swift

import AppKit
import Foundation

private let fileManager = FileManager.default
private let mobileRoot = URL(fileURLWithPath: fileManager.currentDirectoryPath)
private let sourceURL = mobileRoot
  .appendingPathComponent("assets/branding/campi-anhalt-icon.png")

guard let source = NSImage(contentsOf: sourceURL) else {
  fatalError("Cannot read brand icon at \(sourceURL.path)")
}

private var proposedSourceRect = CGRect(origin: .zero, size: source.size)
guard let sourceImage = source.cgImage(
  forProposedRect: &proposedSourceRect,
  context: nil,
  hints: nil
) else {
  fatalError("Cannot decode brand icon")
}

/// Draws the squircle icon centred on a transparent square canvas.
private func render(
  size: Int,
  contentScale: CGFloat,
  to relativePath: String
) throws {
  guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: size * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
  ) else {
    fatalError("Cannot create graphics context for \(relativePath)")
  }

  context.interpolationQuality = .high
  context.clear(CGRect(x: 0, y: 0, width: size, height: size))

  let renderedSize = CGFloat(size) * contentScale
  let inset = (CGFloat(size) - renderedSize) / 2
  context.draw(
    sourceImage,
    in: CGRect(x: inset, y: inset, width: renderedSize, height: renderedSize)
  )

  guard let outputImage = context.makeImage() else {
    fatalError("Cannot create output image for \(relativePath)")
  }
  let bitmap = NSBitmapImageRep(cgImage: outputImage)
  guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Cannot encode \(relativePath)")
  }

  let output = mobileRoot.appendingPathComponent(relativePath)
  try fileManager.createDirectory(
    at: output.deletingLastPathComponent(),
    withIntermediateDirectories: true
  )
  try png.write(to: output, options: .atomic)
}

// Android before 12 draws this bitmap centred on the launch background
// (120 dp canvas). Android 12+ uses the adaptive foreground instead.
private let androidLaunch: [(String, Int)] = [
  ("mdpi", 120),
  ("hdpi", 180),
  ("xhdpi", 240),
  ("xxhdpi", 360),
  ("xxxhdpi", 480),
]

for (density, size) in androidLaunch {
  try render(
    size: size,
    contentScale: 0.8,
    to: "android/app/src/main/res/drawable-\(density)/launch_logo.png"
  )
}

// iOS LaunchScreen.storyboard shows this image centred at its point size
// (168 pt canvas, icon about 96 pt like on Android).
for (name, size) in [
  ("LaunchImage.png", 168),
  ("LaunchImage@2x.png", 336),
  ("LaunchImage@3x.png", 504),
] {
  try render(
    size: size,
    contentScale: 0.57,
    to: "ios/Runner/Assets.xcassets/LaunchImage.imageset/\(name)"
  )
}
