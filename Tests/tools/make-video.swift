// MARK: - make-video.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Writes small test videos with Apple's own encoders. Used by make-samples.
//   make-video OUTPUT CODEC WIDTH HEIGHT FRAMES TIMESCALE FRAME_DURATION [hdr]

import AVFoundation
import VideoToolbox

let a = CommandLine.arguments
guard a.count >= 8 else { fatalError("see make-video.swift for usage") }
let url = URL(fileURLWithPath: a[1])
let codec: AVVideoCodecType = ["h264": .h264, "hevc": .hevc, "prores422": .proRes422, "jpeg": .jpeg][a[2]]!
let width = Int(a[3])!, height = Int(a[4])!, frames = Int(a[5])!
let scale = CMTimeScale(a[6])!, step = Int64(a[7])!
let hdr = a.contains("hdr")

try? FileManager.default.removeItem(at: url)
let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)
var settings: [String: Any] = [AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height]
settings[AVVideoColorPropertiesKey] = hdr
    ? [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
       AVVideoTransferFunctionKey: AVVideoTransferFunction_SMPTE_ST_2084_PQ,
       AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
    : [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
       AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
       AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
if codec == .h264 || codec == .hevc {
    var p: [String: Any] = [AVVideoAverageBitRateKey: 300_000, AVVideoMaxKeyFrameIntervalKey: 24]
    p[AVVideoProfileLevelKey] = codec == .h264 ? AVVideoProfileLevelH264HighAutoLevel
        : (hdr ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel) as String
    settings[AVVideoCompressionPropertiesKey] = p
}
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.mediaTimeScale = scale
let format = hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: format,
    kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
writer.add(input)
guard writer.startWriting() else { fatalError("\(writer.error!)") }
writer.startSession(atSourceTime: .zero)
for n in 0..<frames {
    while !input.isReadyForMoreMediaData { usleep(1000) }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    let b = buffer!
    CVPixelBufferLockBaseAddress(b, [])
    if CVPixelBufferIsPlanar(b) {
        for plane in 0..<CVPixelBufferGetPlaneCount(b) {
            let rows = CVPixelBufferGetHeightOfPlane(b, plane), stride = CVPixelBufferGetBytesPerRowOfPlane(b, plane)
            let p = CVPixelBufferGetBaseAddressOfPlane(b, plane)!
            for y in 0..<rows { memset(p + y * stride, Int32(plane == 0 ? 40 + (y + n * 4) % 160 : 128), stride) }
        }
    } else {
        let stride = CVPixelBufferGetBytesPerRow(b), p = CVPixelBufferGetBaseAddress(b)!
        for y in 0..<height { memset(p + y * stride, Int32((y + n * 4) % 256), stride) }
    }
    CVPixelBufferUnlockBaseAddress(b, [])
    guard adaptor.append(b, withPresentationTime: CMTime(value: Int64(n) * step, timescale: scale)) else { fatalError("\(writer.error!)") }
}
writer.endSession(atSourceTime: CMTime(value: Int64(frames) * step, timescale: scale))
input.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
guard writer.status == .completed else { fatalError("\(writer.error!)") }
