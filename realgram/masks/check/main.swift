// Puts every mask on the faces of old paintings, through the same code the app runs, and saves what comes out.
// realgram/masks/check/run.sh builds and runs it on a Mac.
import AppKit
import CoreImage
import CoreVideo
import Foundation
import Metal
import RealGramFX
import Vision

setvbuf(stdout, nil, _IONBF, 0)
let arguments = CommandLine.arguments
guard arguments.count >= 5 else {
    fatalError("check <shader.metal> <meshes folder> <out folder> <picture> ...")
}
let shaderPath = arguments[1]
let meshes = URL(fileURLWithPath: arguments[2])
let out = URL(fileURLWithPath: arguments[3])
let pictures = arguments[4...].map { URL(fileURLWithPath: $0) }
let allShapes = [
    MaskShape(name: "robot", isOpen: false), MaskShape(name: "demon", isOpen: false), MaskShape(name: "skull", isOpen: false), MaskShape(name: "neon", isOpen: false),
    MaskShape(name: "fox", isOpen: true), MaskShape(name: "alien", isOpen: false), MaskShape(name: "gas", isOpen: false), MaskShape(name: "boss", isOpen: true)
]

guard let device = MTLCreateSystemDefaultDevice() else {
    fatalError("no Metal here")
}
print("device: \(device.name)")
let library = try device.makeLibrary(source: String(contentsOfFile: shaderPath, encoding: .utf8), options: nil)
let context = CIContext(mtlDevice: device)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

/// The picture as a camera held upright gives it: 1280 by 960, lying on its side.
func cameraFrame(_ image: CIImage, fullRange: Bool) -> CVPixelBuffer {
    let width = 960.0, height = 1280.0
    let scale = max(width / image.extent.width, height / image.extent.height)
    var upright = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    upright = upright.transformed(by: CGAffineTransform(translationX: -upright.extent.minX - (upright.extent.width - width) / 2.0, y: -upright.extent.minY - (upright.extent.height - height) / 2.0))
    upright = upright.cropped(to: CGRect(x: 0.0, y: 0.0, width: width, height: height))
    var lying = upright.oriented(.left)
    lying = lying.transformed(by: CGAffineTransform(translationX: -lying.extent.minX, y: -lying.extent.minY))
    var buffer: CVPixelBuffer?
    let format = fullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    CVPixelBufferCreate(nil, 1280, 960, format, [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary, &buffer)
    CVBufferSetAttachment(buffer!, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    context.render(lying, to: buffer!, bounds: CGRect(x: 0.0, y: 0.0, width: 1280.0, height: 960.0), colorSpace: colorSpace)
    return buffer!
}

func upright(_ frame: CVPixelBuffer) -> CGImage {
    var image = CIImage(cvPixelBuffer: frame).oriented(.right)
    image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    return context.createCGImage(image, from: CGRect(x: 0.0, y: 160.0, width: 960.0, height: 960.0), format: .RGBA8, colorSpace: colorSpace)!
}

func save(_ image: CGImage, _ url: URL) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

// Does Vision work here at all, and does it need the processor?
if let first = pictures.first, let image = CIImage(contentsOf: first) {
    let frame = cameraFrame(image, fullRange: true)
    let finder = FaceFinder()
    if finder.faces(in: frame, turn: FrameTurn(quarters: 1), focal: 950.0, time: 1.0).isEmpty {
        print("no face with the default device (\(FaceFinder.lastError ?? "no error")), trying the processor")
        FaceFinder.usesCPUOnly = true
    }
}

let cell = 480
var failed = false
for (row, picture) in pictures.enumerated() {
    guard let image = CIImage(contentsOf: picture) else {
        print("FAILED: \(picture.lastPathComponent) can't be read")
        failed = true
        continue
    }
    let frame = cameraFrame(image, fullRange: row % 2 == 0)
    let sheet = CGContext(data: nil, width: cell * 3, height: cell * 3, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    sheet.interpolationQuality = .high
    sheet.draw(upright(frame), in: CGRect(x: 0, y: cell * 2, width: cell, height: cell))
    for (index, shape) in allShapes.enumerated() {
        guard let engine = FaceMaskEngine(device: device, library: library, resources: { meshes.appendingPathComponent($0) }) else {
            fatalError("no engine")
        }
        engine.shape = shape
        engine.level = 0.7
        var result: CVPixelBuffer?
        let startedAt = Date()
        let frames = 8
        for i in 0 ..< frames {
            let done = DispatchSemaphore(value: 0)
            engine.process(frame, stream: FaceMaskEngine.Stream(id: 0), turn: FrameTurn(quarters: 1), focal: 950.0, time: 10.0 + Double(i) / 30.0, completion: { output in
                result = output
                done.signal()
            })
            done.wait()
        }
        let milliseconds = Date().timeIntervalSince(startedAt) * 1000.0 / Double(frames)
        if let result, result !== frame {
            sheet.draw(upright(result), in: CGRect(x: cell * ((index + 1) % 3), y: cell * (2 - (index + 1) / 3), width: cell, height: cell))
        } else {
            print("FAILED: \(shape.name) is not on \(picture.lastPathComponent) (\(FaceFinder.lastError ?? "no error"))")
            failed = true
        }
        if index == 0 {
            let finder = FaceFinder()
            for face in finder.faces(in: frame, turn: FrameTurn(quarters: 1), focal: 950.0, time: 1.0) {
                let p = face.pose, r = p.rotation
                let degrees = 180.0 / Float.pi
                print(String(format: "%@: centre %.0f %.0f scale %.0f yaw %.0f pitch %.0f roll %.0f mouth %.2f eyes %.2f %.2f, %.0f ms a frame", picture.lastPathComponent, p.centerX, p.centerY, p.scale, atan2(r.2, r.8) * degrees, asin(max(-1.0, min(1.0, -r.5))) * degrees, atan2(r.3, r.4) * degrees, p.mouth, p.leftEye, p.rightEye, milliseconds))
            }
            let request = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: frame, orientation: .right).perform([request])
            for face in request.results ?? [] {
                let degrees = 180.0 / Double.pi
                if let pose = finder.faces(in: frame, turn: FrameTurn(quarters: 1), focal: 950.0, time: 2.5).first?.pose, let yaw = face.yaw, abs(atan2(pose.rotation.2, pose.rotation.8) - yaw.floatValue) > 0.21 {
                    print("FAILED: the mask on \(picture.lastPathComponent) looks another way than the face")
                    failed = true
                }
                print(String(format: "  Vision itself: yaw %.0f pitch %.0f roll %.0f", (face.yaw?.doubleValue ?? 0.0) * degrees, (face.pitch?.doubleValue ?? 0.0) * degrees, (face.roll?.doubleValue ?? 0.0) * degrees))
            }
        }
    }
    save(sheet.makeImage()!, out.appendingPathComponent(picture.deletingPathExtension().lastPathComponent + "-masks.png"))
}
exit(failed ? 1 : 0)
