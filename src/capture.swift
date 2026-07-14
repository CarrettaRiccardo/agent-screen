// Screen capture -> H.264 Annex-B on stdout, via ScreenCaptureKit.
//
// Exists because ffmpeg's avfoundation screen input is dead on modern macOS: it
// is built on the deprecated AVCaptureScreenInput, opens without error, then
// delivers zero frames and hangs forever. ScreenCaptureKit is the supported
// path, and it can target a single window directly - so capturing the Simulator
// needs no crop math and keeps working when the window is moved or resized.
//
// Emits a raw H.264 elementary stream for the HLS worker to consume.
//
//   agent-screen-capture --display 0            [--fps 30] [--bitrate 4000000]
//   agent-screen-capture --window-app Simulator [--fps 30] [--bitrate 4000000]

import AppKit
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import VideoToolbox

// ScreenCaptureKit needs a window-server connection. Without an NSApplication a
// plain CLI tool dies on "Assertion failed: (did_initialize), CGS_REQUIRE_INIT".
// .prohibited keeps it off the Dock and out of the app switcher.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

// ---------------------------------------------------------------- args

var displayIndex: Int?
var windowApp: String?
var fps: Int32 = 30
var bitrate: Int32 = 4_000_000

var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() {
    switch a {
    case "--display":    displayIndex = Int(it.next() ?? "0")
    case "--window-app": windowApp = it.next()
    case "--fps":        fps = Int32(it.next() ?? "30") ?? 30
    case "--bitrate":    bitrate = Int32(it.next() ?? "4000000") ?? 4_000_000
    default: break
    }
}

func fail(_ m: String) -> Never {
    FileHandle.standardError.write((m + "\n").data(using: .utf8)!)
    exit(1)
}

// ---------------------------------------------------------------- annex-b writer

let out = FileHandle.standardOutput
let startCode = Data([0x00, 0x00, 0x00, 0x01])

final class Encoder: @unchecked Sendable {
    private var session: VTCompressionSession?
    private var wroteParams = false

    func start(width: Int, height: Int) {
        var s: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &s)
        guard status == noErr, let sess = s else { fail("VTCompressionSessionCreate failed: \(status)") }

        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_ProfileLevel,
                             value: kVTProfileLevel_H264_High_AutoLevel)
        // A keyframe every second: LL-HLS can only cut a segment on an IDR, so a
        // sparser GOP starves the muxer and playback 500s.
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_MaxKeyFrameInterval,
                             value: NSNumber(value: fps))
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration,
                             value: NSNumber(value: 1))
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AverageBitRate,
                             value: NSNumber(value: bitrate))
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowFrameReordering,
                             value: kCFBooleanFalse)   // no B-frames: lower latency
        VTCompressionSessionPrepareToEncodeFrames(sess)
        session = sess
    }

    func encode(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        guard let sess = session else { return }
        VTCompressionSessionEncodeFrame(
            sess, imageBuffer: pixelBuffer, presentationTimeStamp: pts,
            duration: .invalid, frameProperties: nil,
            infoFlagsOut: nil
        ) { [weak self] status, _, sample in
            guard status == noErr, let sample, CMSampleBufferDataIsReady(sample) else { return }
            self?.emit(sample)
        }
    }

    private func emit(_ sample: CMSampleBuffer) {
        // An IDR must be preceded by SPS/PPS or no decoder can start mid-stream -
        // which is exactly what a late-joining phone does.
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        var isKeyframe = true
        if let arr = attachments as? [[CFString: Any]], let first = arr.first {
            isKeyframe = !((first[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)
        }

        if isKeyframe, let fmt = CMSampleBufferGetFormatDescription(sample) {
            var data = Data()
            var i = 0
            while true {
                var ptr: UnsafePointer<UInt8>?
                var size = 0
                var count = 0
                let st = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    fmt, parameterSetIndex: i, parameterSetPointerOut: &ptr,
                    parameterSetSizeOut: &size, parameterSetCountOut: &count,
                    nalUnitHeaderLengthOut: nil)
                if st != noErr || ptr == nil { break }
                data.append(startCode)
                data.append(ptr!, count: size)
                i += 1
                if i >= count { break }
            }
            if !data.isEmpty { out.write(data) }
            wroteParams = true
        }
        guard wroteParams else { return }   // don't emit slices before SPS/PPS

        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        var lengthAtOffset = 0, totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &lengthAtOffset,
                                          totalLengthOut: &totalLength,
                                          dataPointerOut: &dataPointer) == noErr,
              let base = dataPointer else { return }

        // AVCC (4-byte length prefixes) -> Annex-B (start codes)
        var out_ = Data()
        var offset = 0
        while offset < totalLength - 4 {
            var len: UInt32 = 0
            memcpy(&len, base + offset, 4)
            len = CFSwapInt32BigToHost(len)
            out_.append(startCode)
            out_.append(UnsafeRawPointer(base + offset + 4).assumingMemoryBound(to: UInt8.self),
                        count: Int(len))
            offset += 4 + Int(len)
        }
        if !out_.isEmpty { out.write(out_) }
    }
}

// ---------------------------------------------------------------- capture

// SCK hands out pixel buffers from a recycling pool: they are only valid for the
// duration of the callback. The fixed-rate clock below re-encodes the last frame
// long after that, so it must own a real copy - holding the reference alone
// yields silently empty output.
func copyPixelBuffer(_ src: CVPixelBuffer) -> CVPixelBuffer? {
    let w = CVPixelBufferGetWidth(src), h = CVPixelBufferGetHeight(src)
    var dst: CVPixelBuffer?
    guard CVPixelBufferCreate(nil, w, h, CVPixelBufferGetPixelFormatType(src),
                              [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
                              &dst) == kCVReturnSuccess, let dst else { return nil }
    CVPixelBufferLockBaseAddress(src, .readOnly)
    CVPixelBufferLockBaseAddress(dst, [])
    defer {
        CVPixelBufferUnlockBaseAddress(dst, [])
        CVPixelBufferUnlockBaseAddress(src, .readOnly)
    }
    guard let s = CVPixelBufferGetBaseAddress(src), let d = CVPixelBufferGetBaseAddress(dst) else { return nil }
    let sBytes = CVPixelBufferGetBytesPerRow(src), dBytes = CVPixelBufferGetBytesPerRow(dst)
    if sBytes == dBytes {
        memcpy(d, s, sBytes * h)
    } else {
        for row in 0..<h {
            memcpy(d + row * dBytes, s + row * sBytes, min(sBytes, dBytes))
        }
    }
    return dst
}

// ScreenCaptureKit only delivers a frame when pixels CHANGE. A static screen (an
// idle Simulator, a paused build) therefore emits almost nothing - which starves
// ffmpeg's probe and leaves LL-HLS with no segments to cut, so playback 500s.
// So SCK only ever updates `latest`; a fixed-rate timer does the encoding. That
// makes the output constant-frame-rate no matter what the screen is doing.
final class Capturer: NSObject, SCStreamOutput, SCStreamDelegate {
    let enc = Encoder()
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private var started = false
    private var frame: Int64 = 0
    private var timer: DispatchSourceTimer?

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferGetNumSamples(sb) > 0 else { return }
        // Only .complete frames carry pixels; .idle ones have no image buffer.
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let raw = arr.first?[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete,
              let px = CMSampleBufferGetImageBuffer(sb) else { return }

        guard let copy = copyPixelBuffer(px) else { return }

        lock.lock()
        latest = copy
        let first = !started
        if first {
            enc.start(width: CVPixelBufferGetWidth(copy), height: CVPixelBufferGetHeight(copy))
            started = true
        }
        lock.unlock()
        if first { startClock() }
    }

    private func startClock() {
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "sccap.clock"))
        t.schedule(deadline: .now(), repeating: .milliseconds(Int(1000 / fps)))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let px = self.latest
            let n = self.frame
            self.frame += 1
            self.lock.unlock()
            guard let px else { return }
            self.enc.encode(px, pts: CMTime(value: n, timescale: fps))
        }
        t.resume()
        timer = t
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        fail("capture stopped: \(error.localizedDescription)")
    }
}

let capturer = Capturer()

// Must outlive the Task below. As a Task-local, the SCStream is ARC-released the
// moment the Task body finishes, and capture silently stops delivering frames -
// no error, just an empty stream. The window path happened to survive on timing;
// display capture did not.
var liveStream: SCStream?

Task {
    let content: SCShareableContent
    do {
        content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    } catch {
        // The only realistic cause is a missing Screen Recording grant.
        fail("cannot list shareable content - is Screen Recording granted to this terminal? (\(error.localizedDescription))")
    }

    let filter: SCContentFilter
    let cfg = SCStreamConfiguration()

    var cap = 1600.0   // long-edge cap in px; a 3600px desktop is pointless on a phone

    if let app = windowApp {
        guard let win = content.windows.first(where: {
            $0.owningApplication?.applicationName == app && $0.frame.width > 200 && $0.frame.height > 200
        }) else { fail("no on-screen window found for \(app)") }
        filter = SCContentFilter(desktopIndependentWindow: win)
        cap = 2000.0   // a phone screenshot is tall and thin; let it keep its detail
    } else {
        let idx = displayIndex ?? 0
        guard idx < content.displays.count else { fail("no display at index \(idx)") }
        filter = SCContentFilter(display: content.displays[idx], excludingWindows: [])
    }

    // Ask the filter for the true pixel size. Assuming 2x here letterboxes the
    // capture with black bars whenever the target sits on a 1x external display.
    let scale = CGFloat(filter.pointPixelScale)
    var w = filter.contentRect.width * scale
    var h = filter.contentRect.height * scale
    if max(w, h) > cap {
        let k = cap / max(w, h)
        w *= k; h *= k
    }
    cfg.width = max(2, Int(w) - (Int(w) % 2))     // even dimensions: H.264 requires it
    cfg.height = max(2, Int(h) - (Int(h) % 2))
    cfg.minimumFrameInterval = CMTime(value: 1, timescale: fps)
    cfg.pixelFormat = kCVPixelFormatType_32BGRA
    cfg.queueDepth = 5
    cfg.showsCursor = true

    let stream = SCStream(filter: filter, configuration: cfg, delegate: capturer)
    liveStream = stream
    do {
        try stream.addStreamOutput(capturer, type: .screen,
                                   sampleHandlerQueue: DispatchQueue(label: "sccap"))
        try await stream.startCapture()
    } catch {
        fail("startCapture failed: \(error.localizedDescription)")
    }
}

// Run until killed; `share stop` and the TTL watchdog own the lifetime.
app.run()
