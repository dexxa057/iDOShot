import Foundation
import CoreGraphics
import CoreVideo
import CoreMedia
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

public enum RecordingFormat: String, CaseIterable, Codable, Sendable {
    case mp4
    case gif

    public var localizedName: String {
        switch self {
        case .mp4: return "Vidéo MP4 (H.264)"
        case .gif: return "GIF Animé"
        }
    }

    public var fileExtension: String {
        rawValue
    }
}

public enum RecordingGeometry {
    /// Ensures non-zero even pixel dimensions required by H.264 / HEVC hardware encoders.
    public static func evenDimensions(width: Int, height: Int) -> (width: Int, height: Int) {
        let evenW = max(2, width & ~1)
        let evenH = max(2, height & ~1)
        return (evenW, evenH)
    }
}

public enum GIFEncoder {
    public static func encode(
        frames: [CGImage],
        fps: Int = 12,
        loopCount: Int = 0,
        to outputURL: URL
    ) throws {
        guard !frames.isEmpty else {
            throw NSError(domain: "iDOShot.GIFEncoder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Aucune image à encoder en GIF."])
        }
        let clampedFPS = max(1, min(30, fps))
        let delay = 1.0 / Double(clampedFPS)

        try? FileManager.default.removeItem(at: outputURL)
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ) else {
            throw NSError(domain: "iDOShot.GIFEncoder", code: 2, userInfo: [NSLocalizedDescriptionKey: "Impossible d'initialiser le fichier GIF."])
        }

        let fileProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: loopCount
            ]
        ]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)

        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]
        ]

        for frame in frames {
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "iDOShot.GIFEncoder", code: 3, userInfo: [NSLocalizedDescriptionKey: "Échec de la finalisation du GIF animé."])
        }
    }
}

public final class MP4VideoRecorder: @unchecked Sendable {
    public let outputURL: URL
    public let width: Int
    public let height: Int
    public let fps: Int

    private let writerQueue = DispatchQueue(label: "com.idoshot.mp4recorder")
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?

    private var isRecording = false
    private var isPaused = false
    private var startTimestamp: TimeInterval?
    private var pauseStartTimestamp: TimeInterval?
    private var accumulatedPauseSeconds: TimeInterval = 0
    private var lastPTSValue: Int64 = -1
    private let timescale: Int32 = 600
    public private(set) var writtenFrameCount: Int = 0

    public init(outputURL: URL, width: Int, height: Int, fps: Int = 60) throws {
        let even = RecordingGeometry.evenDimensions(width: width, height: height)
        self.outputURL = outputURL
        self.width = even.width
        self.height = even.height
        self.fps = max(10, min(60, fps))

        try? FileManager.default.removeItem(at: outputURL)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        let bitrate = max(2_500_000, even.width * even.height * 6)
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: self.fps,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: even.width,
            AVVideoHeightKey: even.height,
            AVVideoCompressionPropertiesKey: compression
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true

        let bufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
            kCVPixelBufferWidthKey as String: even.width,
            kCVPixelBufferHeightKey as String: even.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttrs
        )

        guard writer.canAdd(input) else {
            throw NSError(domain: "iDOShot.MP4Recorder", code: 10, userInfo: [NSLocalizedDescriptionKey: "Configuration H.264 incompatible."])
        }
        writer.add(input)

        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "iDOShot.MP4Recorder", code: 11, userInfo: [NSLocalizedDescriptionKey: "Impossible de démarrer l'écriture MP4."])
        }
        writer.startSession(atSourceTime: .zero)

        self.assetWriter = writer
        self.videoInput = input
        self.adaptor = pixelAdaptor
        self.isRecording = true
    }

    public func pause(at timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        writerQueue.sync {
            guard isRecording, !isPaused else { return }
            isPaused = true
            pauseStartTimestamp = timestamp
        }
    }

    public func resume(at timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        writerQueue.sync {
            guard isRecording, isPaused else { return }
            if let pStart = pauseStartTimestamp {
                accumulatedPauseSeconds += max(0, timestamp - pStart)
            }
            pauseStartTimestamp = nil
            isPaused = false
        }
    }

    public func appendFrame(
        _ cgImage: CGImage,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        waitForReady: Bool = false
    ) {
        writerQueue.sync {
            guard isRecording, !isPaused,
                  let input = videoInput,
                  let adaptor = adaptor else {
                return
            }

            if waitForReady {
                var spins = 0
                while !input.isReadyForMoreMediaData && spins < 100 {
                    Thread.sleep(forTimeInterval: 0.002)
                    spins += 1
                }
            }

            guard input.isReadyForMoreMediaData else { return }

            if startTimestamp == nil {
                startTimestamp = timestamp
            }
            let elapsed = max(0, timestamp - (startTimestamp ?? timestamp) - accumulatedPauseSeconds)
            var ptsTicks = Int64(round(elapsed * Double(timescale)))
            if ptsTicks <= lastPTSValue {
                ptsTicks = lastPTSValue + max(1, Int64(timescale / Int32(fps)))
            }

            guard let pixelBuffer = Self.makePixelBuffer(
                from: cgImage,
                pool: adaptor.pixelBufferPool,
                targetWidth: width,
                targetHeight: height
            ) else {
                return
            }

            let pts = CMTime(value: ptsTicks, timescale: timescale)
            if adaptor.append(pixelBuffer, withPresentationTime: pts) {
                lastPTSValue = ptsTicks
                writtenFrameCount += 1
            }
        }
    }

    public func finish() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            writerQueue.async {
                guard self.isRecording, let writer = self.assetWriter, let input = self.videoInput else {
                    continuation.resume(returning: self.outputURL)
                    return
                }
                self.isRecording = false
                input.markAsFinished()
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume(returning: self.outputURL)
                    } else {
                        let err = writer.error ?? NSError(
                            domain: "iDOShot.MP4Recorder",
                            code: 12,
                            userInfo: [NSLocalizedDescriptionKey: "Échec de la clôture du fichier MP4."]
                        )
                        continuation.resume(throwing: err)
                    }
                }
            }
        }
    }

    private static func makePixelBuffer(
        from image: CGImage,
        pool: CVPixelBufferPool?,
        targetWidth: Int,
        targetHeight: Int
    ) -> CVPixelBuffer? {
        var pixelBufferOut: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
        } else {
            let attrs: [CFString: Any] = [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ]
            CVPixelBufferCreate(
                kCFAllocatorDefault,
                targetWidth,
                targetHeight,
                kCVPixelFormatType_32ARGB,
                attrs as CFDictionary,
                &pixelBufferOut
            )
        }
        guard let pb = pixelBufferOut else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

        guard let ctx = CGContext(
            data: baseAddress,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        return pb
    }
}
