import Foundation
import Testing
import UIKit
@testable import testMugshot

struct SipCollageRendererTests {
    @Test func allPhotoCountsUseOrderedFinitePlacementsInBothSizes() {
        for format in SipCollageFormat.allCases {
            let bounds = CGRect(origin: .zero, size: format.pixelSize)
            for style in SipCollageStyle.allCases {
                for count in 1...10 {
                    let frames = SipCollageRenderer.frames(count: count, style: style, format: format)
                    #expect(frames.count == count)
                    #expect(frames.allSatisfy { bounds.contains($0) && $0.width > 0 && $0.height > 0 })
                    let overlay = style == .prints && count == 2
                    if !overlay {
                        for (index, frame) in frames.enumerated() {
                            #expect(!frames.dropFirst(index + 1).contains(where: { frame.intersects($0) }))
                        }
                    }
                }
            }
        }
        #expect(SipCollageRenderer.frames(count: 0, style: .receipt, format: .story).isEmpty)
        #expect(SipCollageRenderer.frames(count: 11, style: .receipt, format: .story).isEmpty)
    }

    @Test func cropOffsetsAreRelativeToOverflowAndCannotExposeEmptyBorders() {
        let target = CGRect(x: 10, y: 30, width: 120, height: 120)
        let landscape = CGSize(width: 200, height: 100)
        #expect(SipCollageCrop().imageRect(size: landscape, in: target) ==
                CGRect(x: -50, y: 30, width: 240, height: 120))
        let crop = SipCollageCrop(x: 5, y: -2, zoom: 4)
        let scaled = crop.imageRect(size: landscape, in: target)
        #expect(abs(scaled.maxX - target.maxX) < 0.01)
        #expect(scaled.minY == target.minY)
        #expect(abs(scaled.height - 360) < 0.01)
    }

    @Test func receiptReservesTitleSpaceAndRetainsAllTenFrames() throws {
        let item = fixture(white: 0.35, title: "Orange iced latte")
        let long = fixture(white: 0.6, title: "Orange blossom cold brew with a double vanilla cream float")
        let shortFrames = SipCollageRenderer.frames(items: Array(repeating: item, count: 10), style: .receipt, format: .story)
        let longFrames = SipCollageRenderer.frames(items: Array(repeating: long, count: 10), style: .receipt, format: .story)
        #expect(shortFrames.count == 10)
        #expect(longFrames.count == 10)
        #expect(shortFrames.last?.maxY == 1361)
        #expect(longFrames.last?.maxY == 1295)
        let hero = try #require(shortFrames.first)
        #expect(hero.minX == 86)
        #expect(hero.minY == 434)
    }

    @Test func renderedPanelsKeepEveryPhotoInSelectionOrder() throws {
        // Check the pixels, including the tenth image, rather than just the editor's hit targets.
        let items = (0..<10).map { fixture(white: CGFloat($0) / 10, title: "Latte") }
        for style in SipCollageStyle.allCases {
            for format in SipCollageFormat.allCases {
                try autoreleasepool {
                    let image = SipCollageRenderer.render(items: items, style: style, format: format, sticker: false)
                    let raster = try #require(image.cgImage)
                    #expect(image.scale == 1)
                    #expect(raster.width == 1080)
                    #expect(raster.height == (format == .post ? 1350 : 1920))
                    let frames = SipCollageRenderer.frames(items: items, style: style, format: format)
                    var previous = -1
                    for frame in frames {
                        let point = CGRect(x: floor(frame.midX), y: floor(frame.midY), width: 1, height: 1)
                        let pixel = try #require(raster.cropping(to: point))
                        let probe = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                                           bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(),
                                                           bitmapInfo: CGImageAlphaInfo.none.rawValue))
                        probe.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                        let value = try #require(probe.data?.load(as: UInt8.self))
                        #expect(Int(value) > previous)
                        previous = Int(value)
                    }
                }
            }
        }
    }

    @Test func roundedPreviewSizesAndPhotoFreeFallbackUseTheSelectedAspect() {
        let blank = SipCollageItem(image: nil, drink: "Morning tea", cafe: "", sipRating: nil, cafeRating: nil)
        let preview = SipCollageRenderer.render(items: [blank], format: .post, width: 360)
        #expect(preview.size == CGSize(width: 360, height: 450))
        #expect(preview.pngData() != nil)
        let item = fixture(white: 0.5, title: "Morning tea")
        let group = SipCollageRenderer.render(items: [item, item, item], format: .post, group: true, width: 360)
        #expect(group.size == CGSize(width: 360, height: 640))
    }

    private func fixture(white: CGFloat, title: String) -> SipCollageItem {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor(white: white, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return SipCollageItem(image: image, drink: title, cafe: "Caffe del Ponte", sipRating: 4.5, cafeRating: 3.5)
    }
}
