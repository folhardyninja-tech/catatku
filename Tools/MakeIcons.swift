#!/usr/bin/env swift
//
//  MakeIcons.swift
//  Membuat ikon aplikasi Catatku:
//    icon-light.png : latar merah, tanda $ putih   (mode terang)
//    icon-dark.png  : latar hitam, tanda $ merah   (mode gelap)
//
//  Jalankan dari akar repo:  swift Tools/MakeIcons.swift
//  Hasilnya ditulis ke Catatku/Assets.xcassets/AppIcon.appiconset/
//

import CoreGraphics
import CoreText
import Foundation
import ImageIO

let side = 1024
let outputDir = "Catatku/Assets.xcassets/AppIcon.appiconset"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func color(_ hex: String) -> CGColor {
    let value = UInt32(hex, radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                   green: CGFloat((value >> 8) & 0xFF) / 255,
                   blue: CGFloat(value & 0xFF) / 255,
                   alpha: 1)
}

/// Bentuk tanda dolar dari font sistem, supaya tajam di ukuran apa pun.
let dollar: CGPath = {
    let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, 400, nil)
        ?? CTFontCreateWithName("Helvetica-Bold" as CFString, 400, nil)
    var characters = Array("$".utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count),
          let path = CTFontCreatePathForGlyph(font, glyphs[0], nil) else {
        fail("Tidak bisa membuat bentuk tanda dolar.")
    }
    return path
}()

func makeIcon(background: String, glyph: String, to name: String) {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil,
                              width: side,
                              height: side,
                              bitsPerComponent: 8,
                              bytesPerRow: 0,
                              space: space,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fail("Tidak bisa membuat kanvas gambar.")
    }

    let canvas = CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side))
    ctx.setFillColor(color(background))
    ctx.fill(canvas)

    // Tanda dolar mengisi sekitar 54% tinggi ikon dan diletakkan di tengah.
    let box = dollar.boundingBoxOfPath
    let scale = canvas.height * 0.54 / box.height
    let width = box.width * scale
    let height = box.height * scale

    ctx.saveGState()
    ctx.translateBy(x: (canvas.width - width) / 2, y: (canvas.height - height) / 2)
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -box.minX, y: -box.minY)
    ctx.addPath(dollar)
    ctx.setFillColor(color(glyph))
    ctx.fillPath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { fail("Tidak bisa membentuk gambar \(name).") }

    let url = URL(fileURLWithPath: outputDir).appendingPathComponent(name)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL,
                                                          "public.png" as CFString,
                                                          1,
                                                          nil) else {
        fail("Tidak bisa menulis \(url.path).")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fail("Gagal menyimpan \(url.path).")
    }
    print("Ikon dibuat: \(url.path)")
}

makeIcon(background: "E5302C", glyph: "FFFFFF", to: "icon-light.png")
makeIcon(background: "0B0B0F", glyph: "FF453A", to: "icon-dark.png")
