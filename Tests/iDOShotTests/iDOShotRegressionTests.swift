import XCTest
import AppKit
import CoreGraphics
import AVFoundation
import ImageIO
import Carbon
@testable import iDOShotCore

final class iDOShotRegressionTests: XCTestCase {

    // MARK: - Helpers

    private func makeSolidOrQuadrantImage(width: Int, height: Int, quadrants: Bool = false, rgb: (UInt8, UInt8, UInt8) = (24, 120, 220)) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        if quadrants {
            let halfW = CGFloat(width) / 2.0
            let halfH = CGFloat(height) / 2.0
            // Note: CGContext has bottom-left origin:
            // Top-Left in image = (0, halfH)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)) // Top-Left = RED
            ctx.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)) // Top-Right = GREEN
            ctx.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)) // Bottom-Left = BLUE
            ctx.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)) // Bottom-Right = YELLOW
            ctx.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))
        } else {
            ctx.setFillColor(CGColor(
                srgbRed: CGFloat(rgb.0) / 255.0,
                green: CGFloat(rgb.1) / 255.0,
                blue: CGFloat(rgb.2) / 255.0,
                alpha: 1.0
            ))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return ctx.makeImage()!
    }

    // MARK: - 1. Geometry & Retina Multi-Display Regression Tests

    func testQuartzAppKitRoundTripAndNegativeSecondaryDisplayCoordinates() {
        let primaryH: CGFloat = 1080
        // Secondary screen positioned to the left and above primary in Quartz coordinates
        let quartzRect = CGRect(x: -1440, y: -220, width: 800, height: 600)
        let appKitRect = ScreenGeometry.quartzToAppKit(quartzRect, primaryScreenHeight: primaryH)
        XCTAssertEqual(appKitRect.origin.x, -1440)
        XCTAssertEqual(appKitRect.origin.y, 1080 - (-220) - 600)
        let roundTrip = ScreenGeometry.appKitToQuartz(appKitRect, primaryScreenHeight: primaryH)
        XCTAssertEqual(roundTrip, quartzRect)
    }

    func testRetina2xViewSelectionToTopLeftPixelCrop() {
        let img = makeSolidOrQuadrantImage(width: 400, height: 300, quadrants: true)
        let viewSize = CGSize(width: 200, height: 150) // 2x Retina scale

        // Top-left in AppKit view has y = 75..<150
        let topLeftCrop = ScreenGeometry.cropCGImage(
            img,
            viewSelection: CGRect(x: 10, y: 85, width: 60, height: 50),
            viewSize: viewSize
        )
        XCTAssertNotNil(topLeftCrop)
        XCTAssertEqual(topLeftCrop?.width, 120)
        XCTAssertEqual(topLeftCrop?.height, 100)
        let tlSample = ScreenToolsEngine.sampleColor(in: topLeftCrop!, pixelX: 20, pixelY: 20)!
        XCTAssertGreaterThan(tlSample.red, 240)
        XCTAssertLessThan(tlSample.green, 15)
        XCTAssertLessThan(tlSample.blue, 15)

        // Bottom-right in AppKit view has x = 100..<200, y = 0..<75 -> YELLOW
        let bottomRightCrop = ScreenGeometry.cropCGImage(
            img,
            viewSelection: CGRect(x: 120, y: 10, width: 50, height: 40),
            viewSize: viewSize
        )!
        let brSample = ScreenToolsEngine.sampleColor(in: bottomRightCrop, pixelX: 10, pixelY: 10)!
        XCTAssertGreaterThan(brSample.red, 240)
        XCTAssertGreaterThan(brSample.green, 240)
        XCTAssertLessThan(brSample.blue, 15)
    }

    func testSelectionHandlesResizingAndSquareConstraint() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let square = ScreenGeometry.normalizedSelection(
            from: CGPoint(x: 100, y: 100),
            to: CGPoint(x: 260, y: 190),
            constrainSquare: true,
            clampedTo: bounds
        )
        XCTAssertEqual(square.width, 160)
        XCTAssertEqual(square.height, 160)

        for handle in SelectionHandle.allCases {
            let resized = ScreenGeometry.resizeRect(
                CGRect(x: 200, y: 200, width: 300, height: 200),
                handle: handle,
                delta: CGSize(width: 25, height: -20),
                minSize: 12,
                clampedTo: bounds
            )
            XCTAssertGreaterThanOrEqual(resized.width, 12)
            XCTAssertGreaterThanOrEqual(resized.height, 12)
            XCTAssertTrue(bounds.contains(resized))
        }
    }

    func testWindowHitTestingFrontToBackOrdering() {
        let frontWin = DetectedWindowInfo(
            windowID: 1,
            ownerPID: 100,
            ownerName: "Safari",
            windowTitle: "Apple",
            quartzFrame: .zero,
            appKitFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
            layer: 0
        )
        let backWin = DetectedWindowInfo(
            windowID: 2,
            ownerPID: 101,
            ownerName: "Terminal",
            windowTitle: "zsh",
            quartzFrame: .zero,
            appKitFrame: CGRect(x: 80, y: 80, width: 700, height: 600),
            layer: 0
        )
        let hit = ScreenGeometry.hitTestWindow(at: CGPoint(x: 250, y: 250), windows: [frontWin, backWin])
        XCTAssertEqual(hit?.windowID, 1)
        let hitBack = ScreenGeometry.hitTestWindow(at: CGPoint(x: 700, y: 550), windows: [frontWin, backWin])
        XCTAssertEqual(hitBack?.windowID, 2)
    }

    // MARK: - 2. Global Shortcuts & Preferences Regression Tests

    func testDefaultShortcutsHaveZeroConflictsAndValidModifiers() {
        var defaultsMap: [ShortcutSlot: ShortcutChord] = [:]
        for slot in ShortcutSlot.allCases {
            let chord = ShortcutChord.defaultChord(for: slot)
            XCTAssertTrue(chord.isEnabled)
            XCTAssertTrue(chord.hasRequiredModifier)
            XCTAssertFalse(chord.displayString.isEmpty)
            defaultsMap[slot] = chord
        }
        XCTAssertTrue(ShortcutChord.findConflicts(in: defaultsMap).isEmpty)
    }

    func testShortcutConflictDetectionAndIsolatedPreferencesPersistence() {
        let suiteName = "com.idoshot.tests.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(defaults: ud)
        store.jpegQuality = 2.5 // clamps to 1.0
        XCTAssertEqual(store.jpegQuality, 1.0, accuracy: 0.001)
        store.recordingFPS = 999 // invalid -> falls back to 60
        XCTAssertEqual(store.recordingFPS, 60)
        store.gifFPS = 2 // clamps to 5
        XCTAssertEqual(store.gifFPS, 5)

        let duplicateChord = ShortcutChord(keyCode: UInt16(kVK_ANSI_K), carbonModifiers: UInt32(cmdKey | shiftKey))
        store.setShortcut(duplicateChord, for: .captureAndEdit)
        store.setShortcut(duplicateChord, for: .quickCopy)

        let conflicts = ShortcutChord.findConflicts(in: store.allShortcutsSnapshot())
        XCTAssertEqual(conflicts, Set([.captureAndEdit, .quickCopy]))

        store.resetShortcuts()
        XCTAssertTrue(ShortcutChord.findConflicts(in: store.allShortcutsSnapshot()).isEmpty)
    }

    // MARK: - 3. Vector & Filter Annotation Engine Regression Tests

    func testAll12AnnotationToolsUndoRedoCropAndBackdrop() {
        let base = makeSolidOrQuadrantImage(width: 600, height: 400, quadrants: true)
        let doc = AnnotationDocument(baseImage: base)

        doc.addItem(AnnotationItem(tool: .arrow, startPoint: CGPoint(x: 40, y: 40), endPoint: CGPoint(x: 200, y: 120), doubleHeadedArrow: true))
        doc.addItem(AnnotationItem(tool: .curvedArrow, startPoint: CGPoint(x: 60, y: 200), endPoint: CGPoint(x: 260, y: 280)))
        doc.addItem(AnnotationItem(tool: .rectangle, startPoint: CGPoint(x: 280, y: 40), endPoint: CGPoint(x: 420, y: 140), isFilled: false))
        doc.addItem(AnnotationItem(tool: .ellipse, startPoint: CGPoint(x: 300, y: 180), endPoint: CGPoint(x: 440, y: 280), isFilled: true))
        doc.addItem(AnnotationItem(tool: .line, startPoint: CGPoint(x: 20, y: 350), endPoint: CGPoint(x: 550, y: 350), isDashed: true))
        doc.addItem(AnnotationItem(tool: .freehand, startPoint: CGPoint(x: 50, y: 50), endPoint: CGPoint(x: 90, y: 90), points: [CGPoint(x: 50, y: 50), CGPoint(x: 70, y: 65), CGPoint(x: 90, y: 90)]))
        doc.addItem(AnnotationItem(tool: .highlighter, startPoint: CGPoint(x: 100, y: 310), endPoint: CGPoint(x: 260, y: 310), points: [CGPoint(x: 100, y: 310), CGPoint(x: 260, y: 310)]))
        doc.addItem(AnnotationItem(tool: .text, startPoint: CGPoint(x: 120, y: 150), endPoint: CGPoint(x: 120, y: 150), text: "iDOShot Premium", isBubbleText: true))
        doc.addItem(AnnotationItem(tool: .counter, startPoint: CGPoint(x: 480, y: 80), endPoint: CGPoint(x: 480, y: 80), counterValue: doc.nextCounterValue))
        doc.addItem(AnnotationItem(tool: .counter, startPoint: CGPoint(x: 520, y: 80), endPoint: CGPoint(x: 520, y: 80), counterValue: doc.nextCounterValue))
        doc.addItem(AnnotationItem(tool: .blur, startPoint: CGPoint(x: 280, y: 130), endPoint: CGPoint(x: 340, y: 170), filterIntensity: 16))
        doc.addItem(AnnotationItem(tool: .pixelate, startPoint: CGPoint(x: 180, y: 130), endPoint: CGPoint(x: 230, y: 170), filterIntensity: 14))

        XCTAssertEqual(doc.items.count, 12)
        XCTAssertEqual(doc.nextCounterValue, 3)

        // Hit-test & move
        let hitCounter = doc.topItem(at: CGPoint(x: 520, y: 80))
        XCTAssertEqual(hitCounter?.tool, .counter)
        doc.moveItem(id: hitCounter!.id, by: CGSize(width: 15, height: 10))

        // Non-destructive crop
        doc.setCrop(CGRect(x: 50, y: 40, width: 400, height: 300))
        let croppedOut = doc.renderCompositedImage(includeBackdrop: false)
        XCTAssertEqual(croppedOut?.width, 400)
        XCTAssertEqual(croppedOut?.height, 300)

        // Studio backdrop adds 2 * padding
        doc.setBackdrop(.auroraOcean, padding: 40)
        let framedOut = doc.renderCompositedImage(includeBackdrop: true)
        XCTAssertEqual(framedOut?.width, 480)
        XCTAssertEqual(framedOut?.height, 380)

        // Undo backdrop & crop -> restores 600x400 while preserving all 12 items
        XCTAssertTrue(doc.undo()) // undo backdrop
        XCTAssertTrue(doc.undo()) // undo crop
        let restored = doc.renderCompositedImage(includeBackdrop: false)
        XCTAssertEqual(restored?.width, 600)
        XCTAssertEqual(restored?.height, 400)
        XCTAssertEqual(doc.items.count, 12)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.activeCanvasRect.width, 400)
    }

    // MARK: - 4. Local Apple Vision OCR & Smart Redaction Regression Tests

    func testLocalVisionOCRExtractsFrenchTextAndStructuredTable() {
        let width = 760
        let height = 280
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 32, weight: .bold),
            .foregroundColor: NSColor.black
        ]
        ("Produit" as NSString).draw(at: CGPoint(x: 40, y: 190), withAttributes: attrs)
        ("Tarif" as NSString).draw(at: CGPoint(x: 420, y: 190), withAttributes: attrs)
        ("Capture Pro" as NSString).draw(at: CGPoint(x: 40, y: 100), withAttributes: attrs)
        ("Gratuit" as NSString).draw(at: CGPoint(x: 420, y: 100), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()

        let img = ctx.makeImage()!
        let analysis = VisionEngine.analyzeTextAndBarcodes(in: img)
        XCTAssertFalse(analysis.isEmpty)
        XCTAssertTrue(analysis.plainText.localizedCaseInsensitiveContains("Gratuit"))
        XCTAssertNotNil(analysis.tsvTableOutput)
        XCTAssertTrue(analysis.markdownOutput.contains("|"))
    }

    func testSensitivePIIClassifierAccuracyAndNoShortNumberFalsePositives() {
        let sample = """
        Contact : jean.dupont@exemple.fr ou +33 6 12 34 56 78
        Serveur : 192.168.1.42 • IBAN FR7630006000011234567890189
        password: SuperSecret2026!
        Version 2026 à 120 Hz (3 fichiers)
        """
        let matches = VisionEngine.classifySensitiveMatches(in: sample)
        let kinds = Set(matches.map(\.kind))
        XCTAssertTrue(kinds.contains(.email))
        XCTAssertTrue(kinds.contains(.phone))
        XCTAssertTrue(kinds.contains(.ipAddress))
        XCTAssertTrue(kinds.contains(.financialOrID))
        XCTAssertTrue(kinds.contains(.secretCode))

        // Ensure "2026" and "120" on the last line were NOT misclassified
        let normalMatches = VisionEngine.classifySensitiveMatches(in: "Version 2026 à 120 Hz")
        XCTAssertTrue(normalMatches.isEmpty)
    }

    // MARK: - 5. Screen Tools (Color Picker & Multi-Segment Pixel Ruler) Regression Tests

    func testColorPickerExactSamplingAndFormatters() {
        let img = makeSolidOrQuadrantImage(width: 40, height: 40, quadrants: false, rgb: (255, 59, 48))
        let sample = ScreenToolsEngine.sampleColor(in: img, pixelX: 999, pixelY: -10)! // tests clamping too
        XCTAssertEqual(sample.pixelX, 39)
        XCTAssertEqual(sample.pixelY, 0)
        XCTAssertEqual(sample.hexString, "#FF3B30")
        XCTAssertEqual(sample.rgbString, "rgb(255, 59, 48)")
        XCTAssertTrue(sample.swiftUIString.hasPrefix("Color(red: 1.000"))
        XCTAssertTrue(sample.hslString.hasPrefix("hsl("))
    }

    func testMultiSegmentPixelRulerAndOrthogonalSnapping() {
        var session = MeasurementSession(scaleFactor: 2.0)
        session.addPoint(CGPoint(x: 100, y: 100))
        session.addPoint(CGPoint(x: 400, y: 500)) // 300-400-500 triangle
        XCTAssertEqual(session.segments.count, 1)
        XCTAssertEqual(session.totalPixelLength, 500.0, accuracy: 0.01)
        XCTAssertEqual(session.totalPointLength, 250.0, accuracy: 0.01)

        // Add snapped horizontal point (+200 px X, slight +8 px Y drift snapped to 0°)
        session.addPoint(CGPoint(x: 600, y: 508), snapOrthogonal: true)
        XCTAssertEqual(session.segments.count, 2)
        XCTAssertEqual(session.points.last?.y ?? 0, 500, accuracy: 1.0)
        XCTAssertEqual(session.totalPixelLength, 700.0, accuracy: 1.0)

        let base = makeSolidOrQuadrantImage(width: 800, height: 700)
        let diagram = ScreenToolsEngine.renderMeasurementImage(session: session, over: base)
        XCTAssertEqual(diagram?.width, 800)

        XCTAssertTrue(session.undoLastPoint())
        XCTAssertEqual(session.segments.count, 1)
    }

    // MARK: - 6. Vertical Scroll Stitch Engine Regression Tests

    func testScrollStitchSessionAssemblesScrolledViewportWithStickyFooter() {
        let docW = 280
        let docH = 960
        let viewH = 320
        let footerH = 28

        // Build a rich patterned synthetic document (top-left rows 0..<docH)
        func renderViewport(scrollOffset: Int) -> CGImage {
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            var rgba = [UInt8](repeating: 255, count: docW * viewH * 4)
            for row in 0..<viewH {
                let isFooter = row >= (viewH - footerH)
                for col in 0..<docW {
                    let idx = (row * docW + col) * 4
                    if isFooter {
                        // Fixed dark navy sticky footer
                        rgba[idx] = 20
                        rgba[idx + 1] = 30
                        rgba[idx + 2] = 55
                        rgba[idx + 3] = 255
                    } else {
                        let docY = scrollOffset + row
                        // Unique deterministic non-repeating multi-frequency pattern per document row
                        let r = UInt8((docY * 37 + col * 13) % 251)
                        let g = UInt8(((docY / 9) * 53 + (col / 7) * 29) % 241)
                        let b = UInt8(((docY ^ col) * 19) % 239)
                        rgba[idx] = r
                        rgba[idx + 1] = g
                        rgba[idx + 2] = b
                        rgba[idx + 3] = 255
                    }
                }
            }
            let provider = CGDataProvider(data: Data(rgba) as CFData)!
            return CGImage(
                width: docW,
                height: viewH,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: docW * 4,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )!
        }

        let stitcher = ScrollStitchSession(width: docW, maxTotalHeight: docH * 2)
        XCTAssertEqual(stitcher.appendFrame(renderViewport(scrollOffset: 0)), .initialFrame)
        XCTAssertEqual(stitcher.appendFrame(renderViewport(scrollOffset: 0)), .noMovement)

        let step1 = stitcher.appendFrame(renderViewport(scrollOffset: 84))
        XCTAssertEqual(step1, .appended(deltaPixels: 84, totalHeight: viewH + 84))

        let step2 = stitcher.appendFrame(renderViewport(scrollOffset: 84 + 96))
        XCTAssertEqual(step2, .appended(deltaPixels: 96, totalHeight: viewH + 84 + 96))

        let stitched = stitcher.makeStitchedImage()
        XCTAssertNotNil(stitched)
        XCTAssertEqual(stitched?.width, docW)
        XCTAssertEqual(stitched?.height, viewH + 180)
    }

    // MARK: - 7. MP4 H.264 (Odd Dimensions) & Animated GIF Recording Regression Tests

    func testOddDimensionsMP4H264RecordingWithPauseResume() async throws {
        let outURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idoshot-test-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: outURL) }

        // Odd dimensions 321x243 previously break H.264 encoders if not normalized to even
        let recorder = try MP4VideoRecorder(outputURL: outURL, width: 321, height: 243, fps: 30)
        XCTAssertEqual(recorder.width, 320)
        XCTAssertEqual(recorder.height, 242)

        let frameA = makeSolidOrQuadrantImage(width: 321, height: 243, quadrants: true)
        for i in 0..<5 {
            recorder.appendFrame(frameA, timestamp: 100.0 + Double(i) * 0.033, waitForReady: true)
        }
        recorder.pause(at: 100.20)
        // Ignored while paused
        recorder.appendFrame(frameA, timestamp: 101.0, waitForReady: true)
        recorder.resume(at: 102.20)

        for i in 0..<5 {
            recorder.appendFrame(frameA, timestamp: 102.25 + Double(i) * 0.033, waitForReady: true)
        }

        let finalURL = try await recorder.finish()
        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertEqual(recorder.writtenFrameCount, 10)

        let asset = AVURLAsset(url: finalURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let naturalSize = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(Int(naturalSize.width), 320)
        XCTAssertEqual(Int(naturalSize.height), 242)
    }

    func testAnimatedGIFEncodingProducesValidMultiFrameGIF() throws {
        let outURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idoshot-test-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let frames = (0..<6).map { i in
            makeSolidOrQuadrantImage(width: 120, height: 90, rgb: (UInt8(i * 40), 140, 220))
        }
        try GIFEncoder.encode(frames: frames, fps: 12, to: outURL)

        let src = CGImageSourceCreateWithURL(outURL as CFURL, nil)
        XCTAssertNotNil(src)
        XCTAssertEqual(CGImageSourceGetCount(src!), 6)
    }

    // MARK: - 8. Local Library & Privacy-Safe Clipboard Regression Tests

    func testLibraryOCRSearchFavoritesAndRetentionPruning() throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idoshot-lib-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = LibraryStore(baseDirectoryURL: tempRoot, maxClipboardItems: 15)
        let img = makeSolidOrQuadrantImage(width: 200, height: 120)

        let oldDate = Date().addingTimeInterval(-20 * 86_400)
        let oldFav = try store.saveImage(img, title: "Ancienne Favorite", recognizedText: "Facture Électricité Décembre", createdAt: oldDate)
        let oldRegular = try store.saveImage(img, title: "Ancienne Temporaire", recognizedText: "Brouillon", createdAt: oldDate)
        let recent = try store.saveImage(img, title: "Récente", recognizedText: "Contrat Client", createdAt: Date())

        store.toggleFavorite(itemID: oldFav.id)

        // Accent-insensitive OCR search
        let matches = store.searchItems(query: "electricite decembre")
        XCTAssertEqual(matches.map(\.id), [oldFav.id])

        // Retention pruning removes old non-favorite while keeping old favorite and recent
        store.pruneExpiredLibraryItems(retentionDays: 7)
        let remainingIDs = Set(store.allItems().map(\.id))
        XCTAssertTrue(remainingIDs.contains(oldFav.id))
        XCTAssertTrue(remainingIDs.contains(recent.id))
        XCTAssertFalse(remainingIDs.contains(oldRegular.id))
    }

    func testClipboardPrivacyFilterAndDeduplication() {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idoshot-clip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = LibraryStore(baseDirectoryURL: tempRoot, maxClipboardItems: 12)
        let excluded = ["com.1password.1password", "com.apple.Passwords"]

        XCTAssertTrue(LibraryStore.shouldIgnorePasteboard(
            types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"],
            frontmostBundleID: "com.apple.Safari",
            excludedBundleIDs: excluded
        ))
        XCTAssertTrue(LibraryStore.shouldIgnorePasteboard(
            types: ["public.utf8-plain-text"],
            frontmostBundleID: "com.1password.1password",
            excludedBundleIDs: excluded
        ))
        XCTAssertFalse(LibraryStore.shouldIgnorePasteboard(
            types: ["public.utf8-plain-text"],
            frontmostBundleID: "com.apple.Safari",
            excludedBundleIDs: excluded
        ))

        let first = store.recordClipboardText("https://github.com/idoshot", sourceAppName: "Safari")
        XCTAssertEqual(first?.kind, .link)
        // Consecutive duplicate ignored
        XCTAssertNil(store.recordClipboardText("https://github.com/idoshot", sourceAppName: "Safari"))
    }

    // MARK: - 9. Inline Overlay Cropped Sub-Document & HotKey ID Regression Tests

    func testInlineOverlayAnnotationsCropAndTranslateCleanly() {
        let fullScreen = makeSolidOrQuadrantImage(width: 1000, height: 800, quadrants: true)
        let fullDoc = AnnotationDocument(baseImage: fullScreen)

        // User draws an arrow and a counter inside region (200, 150, 400, 300) on the live overlay
        fullDoc.addItem(AnnotationItem(
            tool: .arrow,
            startPoint: CGPoint(x: 240, y: 190),
            endPoint: CGPoint(x: 500, y: 380),
            color: .crimson
        ))
        fullDoc.addItem(AnnotationItem(
            tool: .counter,
            startPoint: CGPoint(x: 260, y: 210),
            endPoint: CGPoint(x: 260, y: 210),
            counterValue: 1,
            color: .royalBlue
        ))
        // Annotation far outside selection should be excluded
        fullDoc.addItem(AnnotationItem(
            tool: .counter,
            startPoint: CGPoint(x: 920, y: 740),
            endPoint: CGPoint(x: 920, y: 740),
            counterValue: 2,
            color: .emerald
        ))

        let subDoc = fullDoc.makeCroppedSubDocument(pixelCropRect: CGRect(x: 200, y: 150, width: 400, height: 300))
        XCTAssertNotNil(subDoc)
        XCTAssertEqual(subDoc?.baseImage.width, 400)
        XCTAssertEqual(subDoc?.baseImage.height, 300)
        XCTAssertEqual(subDoc?.items.count, 2)
        XCTAssertEqual(subDoc?.items[0].startPoint, CGPoint(x: 40, y: 40))
        XCTAssertEqual(subDoc?.items[0].endPoint, CGPoint(x: 300, y: 230))
        XCTAssertEqual(subDoc?.items[1].startPoint, CGPoint(x: 60, y: 60))

        let rendered = subDoc?.renderCompositedImage(includeBackdrop: false)
        XCTAssertEqual(rendered?.width, 400)
        XCTAssertEqual(rendered?.height, 300)
    }

    func testAllShortcutSlotsHaveUniqueCarbonHotKeyIDs() {
        let ids = ShortcutSlot.allCases.map(\.hotKeyID)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertEqual(ShortcutSlot.allCases.count, 13)
    }

    // MARK: - 10. v1.3 Intelligence Engine, On-Image Translation, Smart Entities & Privacy Mode Regression Tests

    func testSmartDetectorRecognizesURLsEmailsPhonesAmountsHexColorsAndDates() {
        let sample = """
        Facture disponible sur https://idoshot.app/facture
        Support : contact@idoshot.app ou +33 6 98 76 54 32
        Total TTC : 1.249,90 € (option $49.50) • Thème #0A84FF
        Échéance : 2026-12-30
        """
        let entities = IntelligenceEngine.detectSmartEntities(in: sample)
        let kinds = Set(entities.map(\.kind))
        XCTAssertTrue(kinds.contains(.url))
        XCTAssertTrue(kinds.contains(.email))
        XCTAssertTrue(kinds.contains(.phone))
        XCTAssertTrue(kinds.contains(.amount))
        XCTAssertTrue(kinds.contains(.hexColor))

        let amounts = entities.filter { $0.kind == .amount }.map(\.actionablePayload)
        XCTAssertTrue(amounts.contains("1249.90"))
        XCTAssertTrue(amounts.contains("49.50"))
    }

    func testExtractiveNaturalLanguageSummarizerProducesSynthesisKeyPointsAndActions() {
        let frenchNotes = """
        La réunion produit iDOShot est prévue lundi à 10 heures du matin avec toute l'équipe.
        L'objectif principal consiste à valider la traduction superposée directement sur l'image et le mode confidentialité.
        Le rapport technique complet doit être soumis d'ici vendredi avant 18h.
        Merci de confirmer votre présence par e-mail dès aujourd'hui.
        """
        let extractive = IntelligenceEngine.summarizeWithNaturalLanguage(text: frenchNotes)
        XCTAssertFalse(extractive.synthesis.isEmpty)
        XCTAssertGreaterThanOrEqual(extractive.keyPoints.count, 2)
        XCTAssertGreaterThanOrEqual(extractive.actionItems.count, 1)
        XCTAssertTrue(extractive.actionItems.contains(where: {
            $0.localizedCaseInsensitiveContains("vendredi") || $0.localizedCaseInsensitiveContains("merci de")
        }))
    }

    func testSmartSummaryEndToEndWithOnDeviceAppleIntelligenceOrFallback() async {
        let text = """
        The architecture meeting is scheduled for Monday at 10:00 AM.
        The security audit report must be submitted by Friday.
        Total budget approved: $450.00 — contact team@idoshot.app.
        """
        let result = await IntelligenceEngine.generateSmartSummary(for: text, preferOnDeviceLLM: true)
        XCTAssertFalse(result.synthesis.isEmpty)
        XCTAssertFalse(result.keyPoints.isEmpty)
        XCTAssertTrue(result.formattedMarkdown.contains("### Synthèse"))
        XCTAssertFalse(result.detectedEntities.isEmpty)
    }

    func testOnImageTranslationOverlayRendererAndLocalAppleTranslation() async throws {
        let width = 760
        let height = 240
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Dark slate UI background to also verify dark-background adaptive erasing & white contrast foreground!
        ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 30, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        ("The meeting is scheduled on Monday." as NSString).draw(at: CGPoint(x: 36, y: 140), withAttributes: attrs)
        ("The report must be submitted by Friday." as NSString).draw(at: CGPoint(x: 36, y: 65), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()

        let englishImage = ctx.makeImage()!
        let outcome = try await IntelligenceEngine.translateCapturedImage(englishImage, targetLanguageCode: "fr")
        XCTAssertEqual(outcome.overlaidImage.width, width)
        XCTAssertEqual(outcome.overlaidImage.height, height)
        XCTAssertFalse(outcome.blocks.isEmpty)

        if !outcome.requiresSystemLanguageDownload {
            XCTAssertFalse(outcome.fullTranslatedText.isEmpty)
            // Translated French text differs from original English text
            XCTAssertNotEqual(
                outcome.fullTranslatedText.lowercased(),
                outcome.fullOriginalText.lowercased()
            )
        }
    }

    func testPrivacyModeBlocksLibraryPersistenceAndDynamicClipboardLimit() {
        let suiteName = "com.idoshot.privacytest.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let prefs = PreferencesStore(defaults: ud)
        prefs.autoSaveToLibrary = true
        prefs.privacyModeEnabled = false
        XCTAssertTrue(prefs.shouldPersistToLibrary)

        prefs.privacyModeEnabled = true
        XCTAssertFalse(prefs.shouldPersistToLibrary)

        prefs.clipboardMaxItems = 1000
        XCTAssertEqual(prefs.clipboardMaxItems, 1000)

        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idoshot-cap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let lib = LibraryStore(baseDirectoryURL: tempRoot, maxClipboardItems: 10)
        for i in 1...16 {
            _ = lib.recordClipboardText("Entrée numéro \(i)")
        }
        XCTAssertEqual(lib.allClipboardEntries().count, 10)
    }

    // MARK: - 11. Web Tight Crop, Blue Highlighted Selection & Language Pair Safety Regression Tests

    func testTightSmallAndBlueHighlightedEnglishWebTextRecognition() {
        func makeWebLineCrop(text: String, fontSize: CGFloat, bg: NSColor, fg: NSColor) -> CGImage {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: fg
            ]
            let sz = (text as NSString).size(withAttributes: attrs)
            let w = max(16, Int(ceil(sz.width))) // 0px horizontal margin!
            let h = max(12, Int(ceil(sz.height))) // 0px vertical margin!
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            ctx.setFillColor(bg.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            (text as NSString).draw(at: .zero, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            return ctx.makeImage()!
        }

        // 1. Small 12pt tight crop touching all 4 borders
        let smallCrop = makeWebLineCrop(
            text: "Select any paragraph on this English web page to translate it.",
            fontSize: 12,
            bg: .white,
            fg: .black
        )
        let ocrSmall = VisionEngine.analyzeTextAndBarcodes(in: smallCrop, includeBarcodes: false)
        XCTAssertFalse(ocrSmall.blocks.isEmpty)
        XCTAssertTrue(ocrSmall.plainText.localizedCaseInsensitiveContains("translate"))

        // 2. Blue-highlighted browser text selection (white glyphs on macOS selection blue)
        let start = DispatchTime.now()
        let highlightedCrop = makeWebLineCrop(
            text: "This English sentence is highlighted in the browser.",
            fontSize: 14,
            bg: NSColor(srgbRed: 0.14, green: 0.44, blue: 0.86, alpha: 1.0),
            fg: .white
        )
        let ocrHighlighted = VisionEngine.analyzeTextAndBarcodes(in: highlightedCrop, includeBarcodes: false)
        let elapsedSeconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000.0
        XCTAssertFalse(ocrHighlighted.blocks.isEmpty)
        XCTAssertTrue(ocrHighlighted.plainText.localizedCaseInsensitiveContains("English") || ocrHighlighted.plainText.localizedCaseInsensitiveContains("browser"))
        XCTAssertLessThan(elapsedSeconds, 3.0, "OCR should never trigger a 50s multi-language ANE compilation stall")

        // 3. Dark-mode Safari/Chrome selection highlight (muted navy background with light text)
        let darkSelectedCrop = makeWebLineCrop(
            text: "Instant offline translation directly over your screenshot.",
            fontSize: 13,
            bg: NSColor(srgbRed: 0.16, green: 0.25, blue: 0.38, alpha: 1.0),
            fg: NSColor(srgbRed: 0.90, green: 0.93, blue: 0.98, alpha: 1.0)
        )
        let ocrDarkSelected = VisionEngine.analyzeTextAndBarcodes(in: darkSelectedCrop, includeBarcodes: false)
        XCTAssertFalse(ocrDarkSelected.blocks.isEmpty)
        XCTAssertTrue(ocrDarkSelected.plainText.localizedCaseInsensitiveContains("translation") || ocrDarkSelected.plainText.localizedCaseInsensitiveContains("screenshot"))
        // Verify 64-px padding coordinate unmapping keeps bounding boxes inside original crop bounds
        for b in ocrDarkSelected.blocks {
            XCTAssertGreaterThanOrEqual(b.pixelRect.minY, 0)
            XCTAssertLessThanOrEqual(b.pixelRect.maxY, CGFloat(darkSelectedCrop.height) + 1)
        }
    }

    func testShortCognateLanguageDetectionNeverCollidesSourceAndTarget() async throws {
        let supportedCodes = Set(["en", "fr", "es", "de", "it", "pt", "nl", "tr", "ar", "ja", "zh-Hans"])
        for snippet in ["Status OK", "Important information", "Welcome back", "Bonjour à tous"] {
            let detected = IntelligenceEngine.detectDominantLanguageCode(for: snippet)
            XCTAssertTrue(supportedCodes.contains(detected), "Unexpected code \(detected) for \(snippet)")
        }

        let img = makeSolidOrQuadrantImage(width: 120, height: 40)
        let fakeBlock = OCRTextBlock(text: "Important information", confidence: 0.99, pixelRect: CGRect(x: 4, y: 4, width: 110, height: 30))
        let fakeOCR = OCRAnalysisResult(blocks: [fakeBlock], barcodes: [], plainText: "Important information", markdownOutput: "Important information", tsvTableOutput: nil)
        let outcome = try await IntelligenceEngine.translateCapturedImage(
            img,
            ocrResult: fakeOCR,
            sourceLanguageOverride: "fr",
            targetLanguageCode: "fr" // intentional collision -> must auto-resolve to en -> fr!
        )
        XCTAssertNotEqual(outcome.sourceLanguageCode, outcome.targetLanguageCode)
        XCTAssertEqual(outcome.targetLanguageCode, "fr")
    }

    func testParagraphCoalescingMergesMultiLineHeadingsAndBodyWhilePreservingColumnsAndHyphens() {
        let blocks: [OCRTextBlock] = [
            // 3-line 34px headline with compound hyphen "Mar-a-" + "Lago"
            OCRTextBlock(text: "Inside the Cosseted World of Mar-a-", confidence: 0.99, pixelRect: CGRect(x: 20, y: 20, width: 520, height: 34)),
            OCRTextBlock(text: "Lago, Trump Holds Washington", confidence: 0.99, pixelRect: CGRect(x: 20, y: 60, width: 450, height: 34)),
            OCRTextBlock(text: "Realities at Bay", confidence: 0.99, pixelRect: CGRect(x: 20, y: 100, width: 240, height: 34)),

            // 4-line 21px body paragraph
            OCRTextBlock(text: "President Trump turned his Christmas", confidence: 0.99, pixelRect: CGRect(x: 20, y: 154, width: 480, height: 21)),
            OCRTextBlock(text: "vacation into a Florida-based Festivus,", confidence: 0.99, pixelRect: CGRect(x: 20, y: 181, width: 490, height: 21)),
            OCRTextBlock(text: "airing grievances about praise he feels", confidence: 0.99, pixelRect: CGRect(x: 20, y: 208, width: 485, height: 21)),
            OCRTextBlock(text: "owed and signaling two years of fighting.", confidence: 0.99, pixelRect: CGRect(x: 20, y: 235, width: 510, height: 21)),

            // 1-line 13px caption
            OCRTextBlock(text: "5 MIN READ", confidence: 0.99, pixelRect: CGRect(x: 20, y: 274, width: 110, height: 13)),

            // 2-column table row that must NOT merge into 1 cell
            OCRTextBlock(text: "Produit", confidence: 0.99, pixelRect: CGRect(x: 20, y: 320, width: 100, height: 22)),
            OCRTextBlock(text: "Tarif", confidence: 0.99, pixelRect: CGRect(x: 380, y: 320, width: 80, height: 22))
        ]

        let coalesced = IntelligenceEngine.coalesceBlocksIntoLayoutParagraphs(blocks)
        XCTAssertEqual(coalesced.count, 5)

        XCTAssertEqual(coalesced[0].lineCount, 3)
        XCTAssertTrue(coalesced[0].text.contains("Mar-a-Lago, Trump Holds Washington Realities at Bay"))

        XCTAssertEqual(coalesced[1].lineCount, 4)
        XCTAssertTrue(coalesced[1].text.hasPrefix("President Trump turned his Christmas vacation"))
        XCTAssertTrue(coalesced[1].text.hasSuffix("two years of fighting."))

        XCTAssertEqual(coalesced[2].lineCount, 1)
        XCTAssertEqual(coalesced[2].text, "5 MIN READ")

        XCTAssertEqual(coalesced[3].text, "Produit")
        XCTAssertEqual(coalesced[4].text, "Tarif")
    }

    // MARK: - 12. Native GitHub Auto-Updater Regression Tests (SemVer, Release API, SHA-256, Extraction & Atomic Swap)

    func testSemanticVersionParsingAndPrecedence() {
        let v130 = SemanticVersion(parsing: "1.3.0")!
        let v131 = SemanticVersion(parsing: "v1.3.1")!
        let v140Beta = SemanticVersion(parsing: "v1.4.0-beta.1")!
        let v140 = SemanticVersion(parsing: "V1.4.0+build9")!
        let v1100 = SemanticVersion(parsing: "1.10.0")!

        XCTAssertLessThan(v130, v131)
        XCTAssertLessThan(v131, v140Beta)
        XCTAssertLessThan(v140Beta, v140)
        XCTAssertLessThan(v140, v1100)
        XCTAssertEqual(v140.description, "1.4.0")
        XCTAssertNil(SemanticVersion(parsing: "invalid"))
    }

    func testGitHubReleaseParsingAssetSelectionAndDigestExtraction() throws {
        let sampleJSON = """
        {
          "tag_name": "v1.4.0",
          "name": "iDOShot v1.4.0 — Mise à jour automatique GitHub",
          "body": "- Téléchargement et installation directe en 1 clic\\n- Vérification SHA-256",
          "html_url": "https://github.com/dexxa057/iDOShot/releases/tag/v1.4.0",
          "published_at": "2026-12-28T09:30:00Z",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "iDOShot-1.4.0-dSYM.zip",
              "browser_download_url": "https://github.com/dexxa057/iDOShot/releases/download/v1.4.0/iDOShot-1.4.0-dSYM.zip",
              "size": 512000,
              "content_type": "application/zip"
            },
            {
              "name": "iDOShot-1.4.0-universal.zip",
              "browser_download_url": "https://github.com/dexxa057/iDOShot/releases/download/v1.4.0/iDOShot-1.4.0-universal.zip",
              "size": 1820000,
              "content_type": "application/zip"
            },
            {
              "name": "iDOShot-1.4.0.dmg",
              "browser_download_url": "https://github.com/dexxa057/iDOShot/releases/download/v1.4.0/iDOShot-1.4.0.dmg",
              "size": 1950000,
              "content_type": "application/x-apple-diskimage",
              "digest": "sha256:8935831739b892c69b47f3f668ad433f4e40d805368186ca1d062b48c55848f8"
            }
          ]
        }
        """.data(using: .utf8)!

        let release = try UpdateEngine.parseGitHubReleaseJSON(sampleJSON)
        XCTAssertEqual(release.version, SemanticVersion(major: 1, minor: 4, patch: 0))
        XCTAssertEqual(release.assets.count, 3)

        let best = UpdateEngine.selectBestAsset(from: release.assets)
        XCTAssertEqual(best?.name, "iDOShot-1.4.0.dmg")
        XCTAssertEqual(best?.sha256Hex, "8935831739b892c69b47f3f668ad433f4e40d805368186ca1d062b48c55848f8")

        // Evaluation against older vs equal/newer version
        let evalOlder = UpdateEngine.evaluateRelease(release, currentVersion: SemanticVersion(major: 1, minor: 3, patch: 1))
        if case let .updateAvailable(rel, asset, _) = evalOlder {
            XCTAssertEqual(rel.version.description, "1.4.0")
            XCTAssertEqual(asset.name, "iDOShot-1.4.0.dmg")
        } else {
            XCTFail("Expected updateAvailable, got \(evalOlder)")
        }

        let evalSame = UpdateEngine.evaluateRelease(release, currentVersion: SemanticVersion(major: 1, minor: 4, patch: 0))
        XCTAssertEqual(evalSame, .upToDate(currentVersion: SemanticVersion(major: 1, minor: 4, patch: 0), latestVersion: SemanticVersion(major: 1, minor: 4, patch: 0)))
    }

    func testEndToEndZipUpdateExtractionSHA256BundleGuardAndAtomicInPlaceSwap() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("idoshot-updater-e2e-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        func makeSignedDummyApp(at appURL: URL, bundleID: String, version: String) throws {
            let macosDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
            try fm.createDirectory(at: macosDir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "CFBundleIdentifier": bundleID,
                "CFBundleName": "iDOShot",
                "CFBundleExecutable": "iDOShot",
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": version,
                "CFBundleVersion": "99"
            ]
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: appURL.appendingPathComponent("Contents/Info.plist"))

            let binURL = macosDir.appendingPathComponent("iDOShot")
            try "#!/bin/sh\necho \(version)\n".write(to: binURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binURL.path)

            let sign = Process()
            sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            sign.arguments = ["--force", "--deep", "--sign", "-", appURL.path]
            try sign.run()
            sign.waitUntilExit()
            XCTAssertEqual(sign.terminationStatus, 0)
        }

        // 1. Create an existing installed v1.3.1 app and a packaged v1.4.0 update .zip
        let installedApp = tempRoot.appendingPathComponent("Installed/iDOShot.app", isDirectory: true)
        try makeSignedDummyApp(at: installedApp, bundleID: "com.idoshot.macos", version: "1.3.1")

        let buildDir = tempRoot.appendingPathComponent("ReleaseBuild", isDirectory: true)
        let releaseApp = buildDir.appendingPathComponent("iDOShot.app", isDirectory: true)
        try makeSignedDummyApp(at: releaseApp, bundleID: "com.idoshot.macos", version: "1.4.0")

        let zipURL = tempRoot.appendingPathComponent("iDOShot-1.4.0-universal.zip")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zipProc.arguments = ["-c", "-k", "--keepParent", releaseApp.path, zipURL.path]
        try zipProc.run()
        zipProc.waitUntilExit()
        XCTAssertEqual(zipProc.terminationStatus, 0)

        let actualSHA = try UpdateEngine.computeSHA256Hex(of: zipURL)
        XCTAssertEqual(actualSHA.count, 64)

        // 2. Wrong SHA-256 must immediately abort
        XCTAssertThrowsError(try UpdateEngine.extractAndVerifyAppBundle(
            fromArchive: zipURL,
            expectedAssetName: zipURL.lastPathComponent,
            expectedSHA256Hex: String(repeating: "0", count: 64)
        ))

        // 3. Wrong expected bundle identifier must abort
        XCTAssertThrowsError(try UpdateEngine.extractAndVerifyAppBundle(
            fromArchive: zipURL,
            expectedAssetName: zipURL.lastPathComponent,
            expectedSHA256Hex: actualSHA,
            expectedBundleID: "com.other.app"
        ))

        // 4. Valid SHA-256 + valid bundle ID extracts & verifies signature cleanly
        let extracted = try UpdateEngine.extractAndVerifyAppBundle(
            fromArchive: zipURL,
            expectedAssetName: zipURL.lastPathComponent,
            expectedSHA256Hex: actualSHA,
            expectedBundleID: "com.idoshot.macos"
        )
        XCTAssertTrue(fm.fileExists(atPath: extracted.stagedAppURL.path))

        // 5. Execute real atomic swap script (with non-running PID 999999 and relaunch: false)
        let swapScript = UpdateEngine.buildAtomicSwapShellScript(
            stagedAppPath: extracted.stagedAppURL.path,
            targetAppPath: installedApp.path,
            stagingRootPath: extracted.stagingDirectory.path,
            oldPID: 999_999,
            relaunch: false
        )
        let scriptURL = tempRoot.appendingPathComponent("swap.sh")
        try swapScript.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let runSwap = Process()
        runSwap.executableURL = URL(fileURLWithPath: "/bin/sh")
        runSwap.arguments = [scriptURL.path]
        try runSwap.run()
        runSwap.waitUntilExit()
        XCTAssertEqual(runSwap.terminationStatus, 0)

        // Installed app is now v1.4.0 and staging directory was cleaned up!
        let updatedPlistData = try Data(contentsOf: installedApp.appendingPathComponent("Contents/Info.plist"))
        let updatedPlist = try PropertyListSerialization.propertyList(from: updatedPlistData, format: nil) as? [String: Any]
        XCTAssertEqual(updatedPlist?["CFBundleShortVersionString"] as? String, "1.4.0")
        XCTAssertFalse(fm.fileExists(atPath: extracted.stagingDirectory.path))
    }

    func testResolveTargetInstallAppURLHandlesTranslocationVolumesAndCustomPaths() {
        let userApps = URL(fileURLWithPath: "/Users/irfan/Applications/iDOShot.app")
        XCTAssertEqual(UpdateEngine.resolveTargetInstallAppURL(runningBundleURL: userApps).path, "/Users/irfan/Applications/iDOShot.app")

        let mountedDMG = URL(fileURLWithPath: "/Volumes/iDOShot 1.3.1/iDOShot.app")
        XCTAssertEqual(UpdateEngine.resolveTargetInstallAppURL(runningBundleURL: mountedDMG).path, "/Applications/iDOShot.app")

        let cliBinary = URL(fileURLWithPath: "/Users/irfan/Downloads/iDOShot/.build/debug/iDOShot")
        XCTAssertEqual(UpdateEngine.resolveTargetInstallAppURL(runningBundleURL: cliBinary).path, "/Applications/iDOShot.app")
    }
}
