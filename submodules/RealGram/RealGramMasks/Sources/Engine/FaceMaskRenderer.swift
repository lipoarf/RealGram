import CoreMedia
import CoreVideo
import Foundation
import Metal
import RealGramFX
import simd

/// What of a mask the shaders need to know beyond its shape.
struct MaskShape {
    /// The file with the shape, in the module's resources.
    let name: String
    /// Leaves a part of the face uncovered, so the head hides what is behind it.
    let isOpen: Bool
}

private struct MaskUniforms {
    var row0: SIMD4<Float>
    var row1: SIMD4<Float>
    var row2: SIMD4<Float>
    var size: SIMD4<Float>
    var state: SIMD4<Float>
    var light: SIMD4<Float>
    var head: SIMD4<Float>
}

private struct WearUniforms {
    var square: SIMD4<Float>
    var conversion: SIMD4<Float>
    var options: SIMD4<Float>
    var upright: SIMD4<Float>
}

/// Draws masks and puts them on a camera's frames: a frame comes out the way it came in, with the mask on the face.
final class FaceMaskRenderer {
    private struct Mesh {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let indexCount: Int
    }

    private struct Targets {
        let side: Int
        let color: MTLTexture
        let glow: MTLTexture
        let colorSamples: MTLTexture
        let glowSamples: MTLTexture
        let depth: MTLTexture
    }

    private static let sampleCount = 4
    private static let maximumSide = 960

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let resources: (String) -> URL?
    private let maskPipeline: MTLRenderPipelineState
    private let headPipeline: MTLRenderPipelineState
    private let wearPipeline: MTLComputePipelineState
    private let depthState: MTLDepthStencilState
    private let textureCache: CVMetalTextureCache
    private var meshes: [String: Mesh] = [:]
    private var targets: Targets?
    private var pool: CVPixelBufferPool?
    private var poolFormat: (width: Int, height: Int, format: OSType)?
    /// The room's light on the faces, followed slowly.
    private var light = SIMD3<Float>(1.0, 1.0, 1.0)
    private var hasLight = false

    init?(device: MTLDevice, library: MTLLibrary, resources: @escaping (String) -> URL?) {
        guard let commandQueue = device.makeCommandQueue(),
              let vertexFunction = library.makeFunction(name: "maskVertex"),
              let fragmentFunction = library.makeFunction(name: "maskFragment"),
              let wearFunction = library.makeFunction(name: "wearMask") else {
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "RealGramMask"
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.rasterSampleCount = Self.sampleCount
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        descriptor.colorAttachments[1].pixelFormat = .rgba16Float
        descriptor.depthAttachmentPixelFormat = .depth32Float
        guard let maskPipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            return nil
        }
        descriptor.label = "RealGramHead"
        descriptor.colorAttachments[0].writeMask = []
        descriptor.colorAttachments[1].writeMask = []
        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let headPipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
              let wearPipeline = try? device.makeComputePipelineState(function: wearFunction),
              let depthState = device.makeDepthStencilState(descriptor: depthDescriptor) else {
            return nil
        }
        var textureCache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache) == kCVReturnSuccess, let textureCache else {
            return nil
        }
        self.device = device
        self.commandQueue = commandQueue
        self.resources = resources
        self.maskPipeline = maskPipeline
        self.headPipeline = headPipeline
        self.wearPipeline = wearPipeline
        self.depthState = depthState
        self.textureCache = textureCache
    }

    /// Reads a mask's shape ahead of its first frame.
    func prepare(_ shape: MaskShape) {
        let _ = self.mesh(shape.name)
        if shape.isOpen {
            let _ = self.mesh("head")
        }
    }

    /// `completion` gets the frame with the masks on, or nil when there is nothing to put on it; it is called in the
    /// order of the frames, on Metal's thread or at once.
    func render(
        frame: CVPixelBuffer,
        turn: FrameTurn,
        shape: MaskShape?,
        faces: [WornFace],
        level: Float,
        time: Double,
        completion: @escaping (CVPixelBuffer?) -> Void
    ) {
        guard let commandBuffer = self.commandQueue.makeCommandBuffer() else {
            completion(nil)
            return
        }
        commandBuffer.label = "RealGramMasks"
        var output: CVPixelBuffer?
        var held: [CVMetalTexture] = []
        if let shape, !faces.isEmpty {
            output = self.encode(commandBuffer: commandBuffer, frame: frame, turn: turn, shape: shape, faces: faces, level: level, time: time, held: &held)
        }
        let result = output
        let textures = held
        commandBuffer.addCompletedHandler { buffer in
            // The textures' memory belongs to the frames: both are kept until the masks are drawn.
            let _ = textures.count
            completion(buffer.status == .completed ? result : nil)
        }
        commandBuffer.commit()
    }

    private func encode(
        commandBuffer: MTLCommandBuffer,
        frame: CVPixelBuffer,
        turn: FrameTurn,
        shape: MaskShape,
        faces: [WornFace],
        level: Float,
        time: Double,
        held: inout [CVMetalTexture]
    ) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(frame)
        let height = CVPixelBufferGetHeight(frame)
        let format = CVPixelBufferGetPixelFormatType(frame)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              let mesh = self.mesh(shape.name),
              let targets = self.makeTargets(side: min(Self.maximumSide, min(width, height))),
              let output = self.makeOutput(width: width, height: height, format: format) else {
            return nil
        }
        guard let sourceY = self.texture(frame, plane: 0, writes: false),
              let sourceCbCr = self.texture(frame, plane: 1, writes: false),
              let outputY = self.texture(output, plane: 0, writes: true),
              let outputCbCr = self.texture(output, plane: 1, writes: true),
              let sourceYTexture = CVMetalTextureGetTexture(sourceY),
              let sourceCbCrTexture = CVMetalTextureGetTexture(sourceCbCr),
              let outputYTexture = CVMetalTextureGetTexture(outputY),
              let outputCbCrTexture = CVMetalTextureGetTexture(outputCbCr) else {
            CVMetalTextureCacheFlush(self.textureCache, 0)
            return nil
        }
        held = [sourceY, sourceCbCr, outputY, outputCbCr]

        self.followLight(frame: frame, turn: turn, faces: faces)

        // Round video keeps the middle square of a frame, and so does the layer the masks are drawn on.
        let upright = turn.uprightSize(width: width, height: height)
        let side = Float(min(upright.width, upright.height))
        let originX = (Float(upright.width) - side) * 0.5
        let originY = (Float(upright.height) - side) * 0.5

        let pass = MTLRenderPassDescriptor()
        for (index, samples, resolved) in [(0, targets.colorSamples, targets.color), (1, targets.glowSamples, targets.glow)] {
            pass.colorAttachments[index].texture = samples
            pass.colorAttachments[index].resolveTexture = resolved
            pass.colorAttachments[index].loadAction = .clear
            pass.colorAttachments[index].storeAction = .multisampleResolve
            pass.colorAttachments[index].clearColor = MTLClearColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
        }
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1.0
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return nil
        }
        encoder.setDepthStencilState(self.depthState)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)
        let head = shape.isOpen ? self.mesh("head") : nil
        // Faces are wider and narrower than the head the masks are made for: one that covers the whole face is worn a
        // little larger, or a strip of cheek shows beside it.
        let room: Float = shape.isOpen ? 1.0 : 1.06
        for face in faces {
            let pose = face.pose
            let r = pose.rotation
            let x = (pose.centerX - originX) / side * 2.0 - 1.0
            let y = 1.0 - (pose.centerY - originY) / side * 2.0
            let scale = pose.scale * room * 2.0 / side
            var uniforms = MaskUniforms(
                row0: SIMD4(r.0, r.1, r.2, x),
                row1: SIMD4(r.3, r.4, r.5, y),
                row2: SIMD4(r.6, r.7, r.8, 0.0),
                size: SIMD4(scale, scale, pose.perspective * room, pose.jaw),
                state: SIMD4(max(level, pose.mouth * 0.8), pose.leftEye, pose.rightEye, Float(time.truncatingRemainder(dividingBy: 1000.0))),
                light: SIMD4(self.light, min(1.0, face.visibility)),
                head: SIMD4(0.0, 0.0, 0.0, 1.0)
            )
            if let head {
                var headUniforms = uniforms
                headUniforms.head = SIMD4(0.0, 0.0, -0.05, 0.985)
                self.draw(head, pipeline: self.headPipeline, uniforms: &headUniforms, encoder: encoder)
            }
            self.draw(mesh, pipeline: self.maskPipeline, uniforms: &uniforms, encoder: encoder)
        }
        encoder.endEncoding()

        guard let blitEncoder = commandBuffer.makeBlitCommandEncoder() else {
            return nil
        }
        blitEncoder.generateMipmaps(for: targets.color)
        blitEncoder.generateMipmaps(for: targets.glow)
        blitEncoder.endEncoding()

        guard let computeEncoder = commandBuffer.makeComputeCommandEncoder() else {
            return nil
        }
        let isFullRange = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        let weights = Self.lumaWeights(frame)
        var wear = WearUniforms(
            square: SIMD4(originX, originY, side, 0.0),
            conversion: SIMD4(weights.red, weights.blue, isFullRange ? 0.0 : 16.0 / 255.0, isFullRange ? 1.0 : 219.0 / 255.0),
            options: SIMD4(isFullRange ? 1.0 : 224.0 / 255.0, Float(turn.quarters), shape.isOpen ? 0.40 : 0.28, 0.0),
            upright: SIMD4(Float(upright.width), Float(upright.height), 0.0, 0.0)
        )
        computeEncoder.setComputePipelineState(self.wearPipeline)
        computeEncoder.setTexture(sourceYTexture, index: 0)
        computeEncoder.setTexture(sourceCbCrTexture, index: 1)
        computeEncoder.setTexture(targets.color, index: 2)
        computeEncoder.setTexture(targets.glow, index: 3)
        computeEncoder.setTexture(outputYTexture, index: 4)
        computeEncoder.setTexture(outputCbCrTexture, index: 5)
        computeEncoder.setBytes(&wear, length: MemoryLayout<WearUniforms>.stride, index: 0)
        let groupWidth = self.wearPipeline.threadExecutionWidth
        let groupHeight = max(1, self.wearPipeline.maxTotalThreadsPerThreadgroup / groupWidth)
        let columns = outputCbCrTexture.width
        let rows = outputCbCrTexture.height
        computeEncoder.dispatchThreadgroups(
            MTLSize(width: (columns + groupWidth - 1) / groupWidth, height: (rows + groupHeight - 1) / groupHeight, depth: 1),
            threadsPerThreadgroup: MTLSize(width: groupWidth, height: groupHeight, depth: 1)
        )
        computeEncoder.endEncoding()
        CVBufferPropagateAttachments(frame, output)
        return output
    }

    private func draw(_ mesh: Mesh, pipeline: MTLRenderPipelineState, uniforms: inout MaskUniforms, encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<MaskUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MaskUniforms>.stride, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }

    private func mesh(_ name: String) -> Mesh? {
        if let mesh = self.meshes[name] {
            return mesh
        }
        guard let url = self.resources(name + ".rgmask"), let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 16 else {
            return nil
        }
        let mesh = data.withUnsafeBytes { bytes -> Mesh? in
            guard let base = bytes.baseAddress, bytes.loadUnaligned(fromByteOffset: 0, as: UInt32.self) == 0x4b4d4752 else {
                return nil
            }
            let vertexCount = Int(bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self))
            let indexCount = Int(bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
            let vertexLength = vertexCount * 20
            let indexLength = indexCount * 4
            guard vertexCount > 0, indexCount > 0, bytes.count >= 16 + vertexLength + indexLength,
                  let vertices = self.device.makeBuffer(bytes: base + 16, length: vertexLength, options: .storageModeShared),
                  let indices = self.device.makeBuffer(bytes: base + 16 + vertexLength, length: indexLength, options: .storageModeShared) else {
                return nil
            }
            return Mesh(vertices: vertices, indices: indices, indexCount: indexCount)
        }
        if let mesh {
            // Going through all the masks must not keep all of them.
            if self.meshes.count > 4 {
                self.meshes = self.meshes.filter { $0.key == "head" }
            }
            self.meshes[name] = mesh
        }
        return mesh
    }

    private func makeTargets(side: Int) -> Targets? {
        if let targets = self.targets, targets.side == side {
            return targets
        }
        let resolved: (MTLPixelFormat) -> MTLTexture? = { format in
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: true)
            descriptor.storageMode = .private
            descriptor.usage = [.renderTarget, .shaderRead]
            return self.device.makeTexture(descriptor: descriptor)
        }
        let samples: (MTLPixelFormat) -> MTLTexture? = { format in
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = Self.sampleCount
            descriptor.usage = .renderTarget
            #if os(iOS) && !targetEnvironment(simulator)
            descriptor.storageMode = .memoryless
            #else
            descriptor.storageMode = .private
            #endif
            return self.device.makeTexture(descriptor: descriptor)
        }
        guard let color = resolved(.rgba8Unorm),
              let glow = resolved(.rgba16Float),
              let colorSamples = samples(.rgba8Unorm),
              let glowSamples = samples(.rgba16Float),
              let depth = samples(.depth32Float) else {
            return nil
        }
        let targets = Targets(side: side, color: color, glow: glow, colorSamples: colorSamples, glowSamples: glowSamples, depth: depth)
        self.targets = targets
        return targets
    }

    private func makeOutput(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        if self.pool == nil || self.poolFormat.map({ $0 != (width, height, format) }) ?? true {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: format,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as NSDictionary
            ]
            var pool: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(kCFAllocatorDefault, [kCVPixelBufferPoolMinimumBufferCountKey as String: 4] as CFDictionary, attributes as CFDictionary, &pool) == kCVReturnSuccess else {
                return nil
            }
            self.pool = pool
            self.poolFormat = (width, height, format)
        }
        guard let pool = self.pool else {
            return nil
        }
        var output: CVPixelBuffer?
        // Frames nobody gives back in time are not replaced by ever more memory.
        let limit = [kCVPixelBufferPoolAllocationThresholdKey as String: 12] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, pool, limit, &output) == kCVReturnSuccess else {
            return nil
        }
        return output
    }

    private func texture(_ buffer: CVPixelBuffer, plane: Int, writes: Bool) -> CVMetalTexture? {
        let usage: MTLTextureUsage = writes ? [.shaderRead, .shaderWrite] : .shaderRead
        var texture: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            self.textureCache,
            buffer,
            [kCVMetalTextureUsage as String: usage.rawValue] as CFDictionary,
            plane == 0 ? .r8Unorm : .rg8Unorm,
            CVPixelBufferGetWidthOfPlane(buffer, plane),
            CVPixelBufferGetHeightOfPlane(buffer, plane),
            plane,
            &texture
        ) == kCVReturnSuccess else {
            return nil
        }
        return texture
    }

    private static func lumaWeights(_ frame: CVPixelBuffer) -> (red: Float, blue: Float) {
        let matrix = CVBufferCopyAttachment(frame, kCVImageBufferYCbCrMatrixKey, nil) as? String
        if matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String {
            return (0.299, 0.114)
        } else if matrix == kCVImageBufferYCbCrMatrix_ITU_R_2020 as String {
            return (0.2627, 0.0593)
        } else {
            return (0.2126, 0.0722)
        }
    }

    /// Lights the masks like the room lights the faces: as bright, and a little of its tint.
    private func followLight(frame: CVPixelBuffer, turn: FrameTurn, faces: [WornFace]) {
        guard CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else {
            return
        }
        defer {
            CVPixelBufferUnlockBaseAddress(frame, .readOnly)
        }
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(frame, 0)?.assumingMemoryBound(to: UInt8.self),
              let chroma = CVPixelBufferGetBaseAddressOfPlane(frame, 1)?.assumingMemoryBound(to: UInt8.self) else {
            return
        }
        let width = CVPixelBufferGetWidth(frame)
        let height = CVPixelBufferGetHeight(frame)
        let lumaRow = CVPixelBufferGetBytesPerRowOfPlane(frame, 0)
        let chromaRow = CVPixelBufferGetBytesPerRowOfPlane(frame, 1)
        let upright = turn.uprightSize(width: width, height: height)

        var sum = 0.0
        var count = 0.0
        for face in faces {
            let reach = Double(face.pose.scale) * 1.1
            for row in 0 ..< 8 {
                for column in 0 ..< 8 {
                    let x = (Double(face.pose.centerX) + (Double(column) / 3.5 - 1.0) * reach) / Double(upright.width)
                    let y = (Double(face.pose.centerY) + (Double(row) / 3.5 - 0.7) * reach) / Double(upright.height)
                    guard x > 0.0, x < 1.0, y > 0.0, y < 1.0 else {
                        continue
                    }
                    let place = turn.framePlace(x: x, y: y)
                    let px = min(width - 1, max(0, Int(place.x * Double(width))))
                    let py = min(height - 1, max(0, Int(place.y * Double(height))))
                    sum += Double(luma[py * lumaRow + px])
                    count += 1.0
                }
            }
        }
        guard count > 0.0 else {
            return
        }
        var blue = 0.0
        var red = 0.0
        for row in 0 ..< 9 {
            for column in 0 ..< 9 {
                let px = min(width / 2 - 1, (column * 2 + 1) * width / 36)
                let py = min(height / 2 - 1, (row * 2 + 1) * height / 36)
                blue += Double(chroma[py * chromaRow + px * 2]) - 128.0
                red += Double(chroma[py * chromaRow + px * 2 + 1]) - 128.0
            }
        }
        blue /= 81.0 * 255.0
        red /= 81.0 * 255.0
        // A face in a well lit room is about 0.5; the eye takes a mask that is as dark as a dark room for a hole.
        let brightness = Float(pow(max(0.02, sum / count / 255.0) / 0.50, 1.25))
        let level = min(1.30, max(0.34, brightness))
        let tint = SIMD3<Float>(Float(1.0 + red * 1.5 * 0.6), Float(1.0 - (red * 0.47 + blue * 0.19) * 0.6), Float(1.0 + blue * 1.85 * 0.6))
        let target = simd_clamp(tint, SIMD3(repeating: 0.7), SIMD3(repeating: 1.35)) * level
        if self.hasLight {
            self.light += (target - self.light) * 0.08
        } else {
            self.light = target
            self.hasLight = true
        }
    }
}
