//
//  Renderer.swift
//  Melon Jelly Metal renderer (port of renderer.js).
//
//  ShaderTypes layout sync: `MelonUniforms` below MUST match `struct Uniforms` in Shaders.metal
//  (5 x float4x4, then 14 x float4; 544 bytes; field order identical). The MSL side has a
//  static_assert on sizeof == 544, the Swift side checks MemoryLayout in MelonRenderer.init.
//  Vertex streams: buffer(1) dynamic pos+normal (stride 24), buffer(2) static rest+mat (stride 16),
//  buffer(0) uniforms. Fragment textures: scene pass 0 shadow / 1 height; jelly pass 0 sceneTex / 1 backTex;
//  post pass 0 hdr.
//

import Metal
import QuartzCore
import simd
import Dispatch

struct MelonUniforms {
    var viewProj = matrix_identity_float4x4
    var view = matrix_identity_float4x4
    var invViewProj = matrix_identity_float4x4
    var lightVP = matrix_identity_float4x4
    var topVP = matrix_identity_float4x4
    var camPos = SIMD4<Float>(repeating: 0)      // xyz, w = time
    var camFwd = SIMD4<Float>(repeating: 0)
    var keyDir = SIMD4<Float>(repeating: 0)      // xyz toward light, w = intensity
    var screen = SIMD4<Float>(repeating: 0)      // w, h, 1/w, 1/h
    var flesh = SIMD4<Float>(repeating: 0)
    var fleshDeep = SIMD4<Float>(repeating: 0)
    var pale = SIMD4<Float>(repeating: 0)
    var skin = SIMD4<Float>(repeating: 0)
    var stripe = SIMD4<Float>(repeating: 0)
    var seed = SIMD4<Float>(repeating: 0)
    var shape = SIMD4<Float>(repeating: 0)       // T, Ro, skinDepth, paleDepth
    var misc = SIMD4<Float>(repeating: 0)        // exposure, meshAlpha, floorY, 0
    var bg = SIMD4<Float>(repeating: 0)
    var shadowTint = SIMD4<Float>(repeating: 0)
}

/// Mirrors `BathParams` in BathShaders.metal (fragment buffer 3 of the bath body shader): 146 float4 = 2336 bytes.
/// `MelonUniforms` stays 544 bytes: `struct Uniforms` is part of the locked base body (BaseBodyLock), so the bath controls ride here.
struct MelonBathParams {
    var a = SIMD4<Float>(repeating: 0)          // wet, sparkle, foamOn, dirt
    var centre = SIMD4<Float>(repeating: 0)     // body centre in the rest frame
    var foam: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    var soot: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
               SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    static let sootOffset = 1184
    static let foamOffset = 32
}

/// One Jelly's GPU state: its skinned vertex stream, its static stream (the wave-arm mat channel is written per body), its own copy of the
/// uniforms (palette and mouth differ per body; the rest is identical) and its bath body-shader parameters (dirt / soot / shine / suds).
final class BodySlot {
    /// Frames in flight: every CPU-written buffer exists `ring` times so the CPU fills frame n+1 while the GPU reads frame n
    /// (Apple, "Synchronizing CPU and GPU work": triple buffering). `MelonRenderer.inflight` has the same count.
    static let ring = 3
    private let dynBufs: [MTLBuffer]
    private let staticBufs: [MTLBuffer]
    private let uboBufs: [MTLBuffer]
    private let bathParamsBufs: [MTLBuffer]
    /// Which copy this frame writes and draws (set by the renderer when it acquires a frame).
    var ring = 0
    var dynBuf: MTLBuffer { dynBufs[ring] }
    var dynPointer: UnsafeMutablePointer<Float> { dynBufs[ring].contents().bindMemory(to: Float.self, capacity: dynFloats) }
    var staticBuf: MTLBuffer { staticBufs[ring] }
    var uboBuf: MTLBuffer { uboBufs[ring] }
    var bathParamsBuf: MTLBuffer { bathParamsBufs[ring] }
    private let dynFloats: Int
    /// CPU master of the static stream (rest xyz + mat); `writeMat` edits it and the copies catch up when their frame comes round.
    var staticMaster: [Float]
    private var staticGen = 1
    private var staticBufGen: [Int]
    /// Called when a frame is acquired on copy `ring`: brings its static stream up to date with the master if `writeMat` changed it.
    func syncStatic() {
        guard staticBufGen[ring] != staticGen else { return }
        staticMaster.withUnsafeBytes { memcpy(staticBufs[ring].contents(), $0.baseAddress!, $0.count) }
        staticBufGen[ring] = staticGen
    }
    /// Marks the master changed (after editing `staticMaster`); the current copy is written through at once.
    func staticChanged() { staticGen += 1; syncStatic() }
    /// 0...1 mouth opening (uniform byte 460).
    var mouthOpen: Float = 0
    /// 0...1 blush (uniform byte 476, `seed.w`, which no shader reads for the body): a soft pink cheek tint, 0 = none (pixel-identical).
    var blush: Float = 0
    /// A signature move's body effect (FxSweep.h: mode * 10 + progress, 0 = none; uniform `misc.w`, which no shader reads: `seed.xyz` is the eyes' colour): Opal's rainbow band, Goldie's gleam.
    var bodyFX: Float = 0
    /// Not drawn this frame (for example the bath close-up shows Bob alone).
    var hidden = false
    /// This body's colours; nil = the palette the renderer-wide `setUniforms` was given.
    var palette: Palette?
    var bathLook: BathLook = .dry {
        didSet { foamAny = bathLook.foam.contains { $0 > 0.01 }; sootAny = bathLook.dirt > 0.001 || bathLook.soot.contains { $0 > 0.004 } }
    }
    var foamAny = false
    var sootAny = false
    /// The leg / belly join's smooth-union shading data for this body (zeros = off; Skinner.computeLegBlend).
    var legBlend = [SIMD4<Float>](repeating: .zero, count: Skinner.legBlendCount)
    var waveBlend = [SIMD4<Float>](repeating: .zero, count: Skinner.waveBlendCount)
    /// The Circuit jersey this body wears (Wear/GfxJersey.metal); nil = the locked body shader.
    var jersey: WearTeam?

    init?(device: MTLDevice, vertexCount nV: Int, staticData st: [Float], label: String) {
        var dyns: [MTLBuffer] = [], sbs: [MTLBuffer] = [], ubs: [MTLBuffer] = [], bpbs: [MTLBuffer] = []
        for k in 0..<Self.ring {
            guard let dyn = device.makeBuffer(length: max(nV * 6 * 4, 16), options: .storageModeShared),
                  let sb = device.makeBuffer(bytes: st, length: max(st.count * 4, 16), options: .storageModeShared),
                  let ub = device.makeBuffer(length: MemoryLayout<MelonUniforms>.stride, options: .storageModeShared),
                  let bpb = device.makeBuffer(length: MemoryLayout<MelonBathParams>.stride, options: .storageModeShared) else { return nil }
            dyn.label = "dynamic vertices" + label + " #\(k)"
            memset(dyn.contents(), 0, dyn.length)
            memset(bpb.contents(), 0, bpb.length)
            memset(ub.contents(), 0, ub.length)
            dyns.append(dyn); sbs.append(sb); ubs.append(ub); bpbs.append(bpb)
        }
        dynBufs = dyns; staticBufs = sbs; uboBufs = ubs; bathParamsBufs = bpbs
        dynFloats = max(nV * 6, 4)
        staticMaster = st
        staticBufGen = [Int](repeating: 1, count: Self.ring)
    }
    nonisolated deinit {}
}

final class MelonRenderer {
    nonisolated static let msaa = 4
    nonisolated static let hdrFormat = MTLPixelFormat.rgba16Float
    nonisolated static let depthFormat = MTLPixelFormat.depth32Float

    let device: MTLDevice
    let queue: MTLCommandQueue
    let colorPixelFormat: MTLPixelFormat

    /// pos+normal per vertex (6 floats), shared memory, written by the CPU every frame. Body 0 (Bob); `dynPointer(body:)` for the others.
    /// Writing acquires this frame's buffer copy (`beginFrame`); read-only users between frames take `skinPointer(body:)`.
    var dynPointer: UnsafeMutablePointer<Float> { waitIfNeeded(); return slots[0].dynPointer }
    /// One entry per Jelly drawn (1 unless the game asked for more): own vertex stream, uniforms (palette, mouth), bath parameters.
    private(set) var slots: [BodySlot] = []
    var bodyCount: Int { slots.count }
    /// The static stream every body starts from (the park adds bodies after launch: Park/MelonController+Park.swift).
    private var baseStatic: [Float] = []
    /// Grows the GPU slots to `n` bodies (never shrinks; extra ones start hidden). False when a buffer could not be made.
    @discardableResult
    func ensureBodies(_ n: Int) -> Bool {
        while slots.count < n {
            guard let slot = BodySlot(device: device, vertexCount: vertexCount, staticData: baseStatic, label: " \(slots.count)") else { return false }
            slot.ring = slots[0].ring
            slot.hidden = true
            slots.append(slot)
        }
        return true
    }
    /// The park is on: its far camera wants the haze pushed out.
    var parkVisible = false
    func dynPointer(body i: Int) -> UnsafeMutablePointer<Float> { waitIfNeeded(); return slots[i].dynPointer }

    private let mesh: RenderMesh
    private let vertexCount: Int
    private let lineCount: Int
    private var dynBuf: MTLBuffer { slots[0].dynBuf }
    private var staticBuf: MTLBuffer { slots[0].staticBuf }
    private let indexBuf: MTLBuffer
    private let lineIdxBuf: MTLBuffer
    private var particleBuf: MTLBuffer { particleBufs[ring] }
    private let particleBufs: [MTLBuffer]
    private let particleBytes: Int
    private var uboBuf: MTLBuffer { slots[0].uboBuf }
    private var lightBuf: MTLBuffer { lightBufs[ring] }
    private var topBuf: MTLBuffer { topBufs[ring] }
    private let lightBufs: [MTLBuffer]
    private let topBufs: [MTLBuffer]
    /// The buffer copy this frame writes / draws (0..<BodySlot.ring); advanced each time a frame is acquired.
    private(set) var ring = 0
    private var uniforms = MelonUniforms()

    private let shadowSize: Int
    private let topSize = 512
    private let shadowTex: MTLTexture
    private let topTex: MTLTexture
    /// 16-bit shadow / height maps and their depth pipeline (gfxOpt.shadowDepth16), made on first use.
    private var shadowTex16: MTLTexture?, topTex16: MTLTexture?, pDepth16: MTLRenderPipelineState?
    /// Shadow / height format used by the last frame (tests / env log).
    private(set) var lastShadowFormat = MTLPixelFormat.depth32Float

    private let pDepth: MTLRenderPipelineState
    private let pBackground: MTLRenderPipelineState
    private let pProps: MTLRenderPipelineState
    private let pBack: MTLRenderPipelineState
    private let pCopy: MTLRenderPipelineState
    private let pJelly: MTLRenderPipelineState
    private let pMatte: MTLRenderPipelineState
    private let pEyes: MTLRenderPipelineState
    /// Bob's matte skin with suds / wet / sparkle (BathShaders.metal). Only used while the BathLook asks for one of them; dry = `pMatte`.
    private let pMatteBath: MTLRenderPipelineState
    /// fsSoftMatteBath specialised by function constants, keyed by the soot/foam/wet/sparkle mask (gfxOpt.bathVariants); 15 = pMatteBath.
    private var pMatteBathVariants: [Int: MTLRenderPipelineState] = [:]
    /// Soft matte look (Bob / blush palette) instead of the glossy translucent jelly.
    private(set) var useMatte = false
    /// The living room (game screen). When set, it replaces the studio backdrop and Bob is drawn into the same pass.
    private(set) var room: RoomRenderer?
    /// 0...1: Bob's mouth (matte body shader). 0 = no mouth at all. The brain sets this each frame. Body 0; `slots[i].mouthOpen` for the others.
    var mouthOpen: Float { get { slots[0].mouthOpen } set { slots[0].mouthOpen = newValue } }
    /// DEBUG/screenshot override: launch argument -MelonMouth <0...1>.
    private let forcedMouth: Float? = UserDefaults.standard.object(forKey: "MelonMouth") != nil ? Float(UserDefaults.standard.double(forKey: "MelonMouth")) : nil
    /// DEBUG/screenshot override: launch argument -MelonBlush <0...1>.
    private let forcedBlush: Float? = UserDefaults.standard.object(forKey: "MelonBlush") != nil ? Float(UserDefaults.standard.double(forKey: "MelonBlush")) : nil
    /// What the bath does to Bob's look this frame (suds, soot, wet, sparkle, held tool, spray, bubbles, bathroom on/off).
    /// `.dry` (the default) draws exactly the pre-bath frame. The stage sets this once per frame.
    var bathLook: BathLook { get { slots[bathBody].bathLook } set { slots[bathBody].bathLook = newValue } }
    /// The body the bath close-up is about (props, sparkles, the bathroom switch follow it): Bob (0) unless another Jelly is being washed.
    var bathBody = 0 { didSet { if bathBody < 0 || bathBody >= slots.count { bathBody = 0 } } }
    private var bathFoamAny: Bool { slots[bathBody].foamAny }
    private var bathSootAny: Bool { slots[bathBody].sootAny }
    /// Test hook: draw Bob with the bath shader even when every control is zero (to compare it with the original).
    var forceBathShader = false
    /// Which body pipeline the last frame used ("matte" or "matteBath").
    private(set) var lastBodyPipeline = "matte"
    private var bodyVerts: [Int32] = []
    private var surfaceVertex = -1
    private var surfaceDirKey = SIMD3<Float>.zero
    private var sparkleVerts: [Int] = []
    private let pLines: MTLRenderPipelineState
    private let pPost: MTLRenderPipelineState
    private let pCacheBlit: MTLRenderPipelineState
    private let pPresent: MTLRenderPipelineState
    /// GPU-side options (GfxSavings.swift: GfxOpt). Memoryless targets / draw order are pixel-identical; `fastMatteTier` > 0 is a visible opt-in.
    var gfxOpt = GfxOpt()
    /// Diagnostics only (GpuBodyCostTests): leave parts of the game pass out to time the rest by difference. Empty in the app.
    struct BodyProbe: OptionSet { let rawValue: Int
        static let skipBody = BodyProbe(rawValue: 1), skipEyes = BodyProbe(rawValue: 2), skipBlended = BodyProbe(rawValue: 4), skipRoom = BodyProbe(rawValue: 8) }
    var bodyProbe: BodyProbe = []
    /// Species-specialised matte body pipelines (GfxBodyFast.metal tier 0: the locked maths with the belly / Teddy blocks compiled out per body).
    var matteSpec = true
    /// Measurement probe for the specialised shader (see `probeMode` in GfxBodyFast.metal); 0 in the app.
    var matteProbe = 0
    /// Measurement only: keep the belly / Teddy blocks compiled in for every body (what the unspecialised shader pays).
    var matteForceAllBlocks = false
    private let library: MTLLibrary
    private let meshVD: MTLVertexDescriptor
    /// fsSoftMatteFast pipelines by tier (GfxBodyFast.metal), built on first use.
    private var pMatteFast: [Int: MTLRenderPipelineState] = [:]
    private var pJellyLook: [Int: MTLRenderPipelineState] = [:]          // JellyLook.swift: the lab look's pipelines (key = fastMattePipeline's key + 5000 blended)
    private var pJellyDepth: MTLRenderPipelineState?
    private var dsJellyLessEqual: MTLDepthStencilState?
    /// The jersey body pipeline (Wear/GfxJersey.metal) and its per-vertex egg flags; built on first use.
    private var pJersey: MTLRenderPipelineState?
    private var pJerseyJelly: MTLRenderPipelineState?          // JellyLook: the jersey body shader with the jelly finish
    private var eggFlagBuf: MTLBuffer?
    private(set) var jerseyDraws = 0
    /// Whether the current MSAA / depth targets are memoryless (game pass, no PerfPasses, device supports it).
    private(set) var targetsMemoryless = false
    /// The body draw order of the last frame (slot indices), for tests.
    private(set) var lastBodyOrder: [Int] = []

    private let dsLessWrite: MTLDepthStencilState
    private let dsAlwaysNoWrite: MTLDepthStencilState
    private let dsGreaterWrite: MTLDepthStencilState

    private var width = 0
    private var height = 0
    private var msScene: MTLTexture?
    private var msDepth: MTLTexture?
    private var sceneTex: MTLTexture?
    private var backTex: MTLTexture?
    private var backDepth: MTLTexture?
    private var msHdr: MTLTexture?
    private var hdrTex: MTLTexture?

    /// Frames in flight (triple buffering): the CPU only waits when the GPU is `BodySlot.ring` frames behind.
    private let inflight = DispatchSemaphore(value: BodySlot.ring)
    /// GPU time per frame (from MTLCommandBuffer gpuStart/EndTime), accumulated off-thread; read via `takeGPUStats()`.
    private let gpuTimes = GPUTimeAccumulator()

    /// Returns (average GPU ms per frame, frames) since the last call, then resets. (0, 0) if none completed.
    func takeGPUStats() -> (avgMs: Double, frames: Int) { gpuTimes.take() }
    /// Last completed frame's GPU ms (feeds the adaptive render scaler).
    var lastGPUMs: Double { gpuTimes.lastMs }
    private var frameOwned = false

    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat, mesh: RenderMesh, simEdges: [UInt32], particleCount: Int, game: Bool = false, bodyCount: Int = 1, shadowSizeOverride: Int? = nil) {
        guard MemoryLayout<MelonUniforms>.size == 544, MemoryLayout<MelonUniforms>.stride == 544 else {
            print("MelonRenderer: MelonUniforms layout is \(MemoryLayout<MelonUniforms>.size) bytes, expected 544")
            return nil
        }
        guard MemoryLayout<MelonBathParams>.size == 2336, MemoryLayout<MelonBathParams>.stride == 2336 else {
            print("MelonRenderer: MelonBathParams layout is \(MemoryLayout<MelonBathParams>.size) bytes, expected 2336")
            return nil
        }
        guard let queue = device.makeCommandQueue(), let library = MelonPipelines.library(device) else {
            print("MelonRenderer: no command queue / default library")
            return nil
        }
        self.device = device
        self.queue = queue
        self.library = library
        self.colorPixelFormat = colorPixelFormat
        self.mesh = mesh
        let nV = mesh.vertexCount
        self.vertexCount = nV

        // ── buffers ──
        shadowSize = shadowSizeOverride ?? (bodyCount > 1 ? 2048 : 1024)         // the shadow box covers the whole arena with several Jellies: keep the texel size near the single-body one

        var st = [Float](repeating: 0, count: nV * 4)
        for i in 0..<nV {
            st[4 * i] = mesh.rest[3 * i]; st[4 * i + 1] = mesh.rest[3 * i + 1]; st[4 * i + 2] = mesh.rest[3 * i + 2]
            st[4 * i + 3] = mesh.mat[i]
        }
        // wave-arm capsules: the crinkle texture coordinate is the matching point on the REST arm cone (the position stream
        // holds their hidden shape), so the texture rides with the arm.
        if let cap = mesh.armCapsule {
            for (si, sigma) in [-1.0, 1.0].enumerated() {
                let pts = ArmCapsule.restStream(sigma: sigma)
                for (i, p) in pts.enumerated() {
                    let v = cap.firstVertex[si] + i
                    st[4 * v] = Float(p.x); st[4 * v + 1] = Float(p.y); st[4 * v + 2] = Float(p.z)
                }
                // the foot bean of the same side follows the arm capsule inside the block
                for (i, p) in FootBean.restStream(sigma: sigma).enumerated() {
                    let v = cap.beanFirst(side: si == 0 ? -1 : 1) + i
                    st[4 * v] = Float(p.x); st[4 * v + 1] = Float(p.y); st[4 * v + 2] = Float(p.z)
                }
            }
        }
        // Teddy's inner-ear hollow rides in the mat channel as a negative mask (TeddyBean); the `fur` variant draws the same shape without it
        if let cap = mesh.armCapsule, cap.teddyFirst >= 0 {
            let pomFirst = cap.teddyFirst + TeddyBean.parts[2].first
            for i in cap.teddyFirst..<min(cap.teddyFirst + TeddyBean.vertexCount, nV) where st[4 * i + 3] < 0 {
                if i >= pomFirst, !TeddyEarsVariant.pomCream { st[4 * i + 3] = 0 }
            }
        }
        guard let ib = device.makeBuffer(bytes: mesh.index, length: max(mesh.index.count * 4, 16), options: .storageModeShared)
        else { return nil }
        indexBuf = ib
        lineCount = simEdges.count
        guard let lb = simEdges.isEmpty
                ? device.makeBuffer(length: 16, options: .storageModeShared)
                : device.makeBuffer(bytes: simEdges, length: simEdges.count * 4, options: .storageModeShared)
        else { return nil }
        lineIdxBuf = lb
        particleBytes = particleCount * 12
        var pbs: [MTLBuffer] = [], lbs: [MTLBuffer] = [], tbs: [MTLBuffer] = []
        for _ in 0..<BodySlot.ring {
            guard let pb = device.makeBuffer(length: max(particleBytes, 16), options: .storageModeShared),
                  let lightB = device.makeBuffer(length: 64, options: .storageModeShared),
                  let topB = device.makeBuffer(length: 64, options: .storageModeShared)
            else { return nil }
            pbs.append(pb); lbs.append(lightB); tbs.append(topB)
        }
        particleBufs = pbs; lightBufs = lbs; topBufs = tbs
        // one GPU slot per Jelly: own vertex stream, wave-arm mat stream, uniforms (palette / mouth) and bath parameters (dirt, soot, shine)
        var made: [BodySlot] = []
        for i in 0..<max(1, bodyCount) {
            guard let slot = BodySlot(device: device, vertexCount: nV, staticData: st, label: i == 0 ? "" : " \(i)") else { return nil }
            made.append(slot)
        }
        slots = made
        baseStatic = st

        // ── fixed textures ──
        func depthMap(_ size: Int, _ label: String) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.depthFormat, width: size, height: size, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            let t = device.makeTexture(descriptor: d)
            t?.label = label
            return t
        }
        guard let sh = depthMap(shadowSize, "shadow map"), let tp = depthMap(topSize, "height map") else { return nil }
        shadowTex = sh; topTex = tp

        // ── pipelines (built once per process; MelonPipelines.warm() can do it during the launch intro) ──
        guard let pl = MelonPipelines.set(device: device, library: library, colorPixelFormat: colorPixelFormat) else { return nil }
        self.meshVD = pl.meshVD
        pCacheBlit = pl.cacheBlit; pPresent = pl.present
        pMatteBath = pl.matteBath
        pMatteFast = pl.matteSpec
        _ = MelonPipelines.fibreNoise(device)
        pDepth = pl.depth; pBackground = pl.background; pProps = pl.props; pBack = pl.back; pCopy = pl.copy; pJelly = pl.jelly; pMatte = pl.matte; pEyes = pl.eyes; pLines = pl.lines; pPost = pl.post

        func ds(_ fn: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState? {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = fn; d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)
        }
        guard let s1 = ds(.less, true), let s2 = ds(.always, false), let s3 = ds(.greater, true) else { return nil }
        dsLessWrite = s1; dsAlwaysNoWrite = s2; dsGreaterWrite = s3
        if game {
            room = RoomRenderer(device: device, library: library, colorFormat: Self.hdrFormat, depthFormat: Self.depthFormat, sampleCount: Self.msaa)
            if room == nil { print("MelonRenderer: room renderer failed; falling back to the studio backdrop") }
        }
        MemoryPressure.register("renderer.\(ObjectIdentifier(self).hashValue)") { [weak self] in
            guard let self else { return false }
            self.releaseRoomCache()
            return true
        }
    }

    // Not isolated: with default MainActor isolation Swift 6.2 makes deinit an isolated deinit (swift_task_deinitOnExecutor), which
    // aborts on the iOS 26.2 runtime ("pointer being freed was not allocated") when the last release is outside a task.
    // It also hands back a frame permit still held (`beginFrame()` with no draw / commit, e.g. the widget portrait pass when makeCommandBuffer() fails): libdispatch
    // aborts ("semaphore object deallocated while in use") when `inflight` is freed below its starting value. `frameOwned` and `inflight` are plain Sendable values, so this stays nonisolated.
    nonisolated deinit { if frameOwned { inflight.signal() } }

    // MARK: resize

    /// Memoryless MSAA / depth targets are possible: game pass (the studio path stores and reloads msDepth), no PerfPasses (stores / reloads
    /// the MSAA colour and depth), and an Apple-family GPU.
    private var wantMemoryless: Bool { gfxOpt.memorylessMSAA && room != nil && !splitPasses && device.supportsFamily(.apple2) }

    /// (Re)creates the screen-sized targets. No-op when the size (and the memoryless choice) is unchanged.
    func resize(width w: Int, height h: Int) {
        let w = max(1, w), h = max(1, h)
        let memoryless = wantMemoryless
        if w == width && h == height && memoryless == targetsMemoryless && msScene != nil { return }
        width = w; height = h
        targetRebuilds += 1
        func tex(_ fmt: MTLPixelFormat, samples: Int, usage: MTLTextureUsage, _ label: String, memoryless: Bool = false) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.pixelFormat = fmt; d.width = w; d.height = h
            d.textureType = samples > 1 ? .type2DMultisample : .type2D
            d.sampleCount = samples
            d.usage = usage
            d.storageMode = memoryless ? .memoryless : .private
            let t = device.makeTexture(descriptor: d)
            t?.label = label
            return t
        }
        let rt: MTLTextureUsage = [.renderTarget]
        let rtr: MTLTextureUsage = [.renderTarget, .shaderRead]
        let ms = Self.msaa
        // the game pass only ever clears + resolves msScene and clears + discards msDepth: tile memory only (no RAM, no bandwidth)
        msScene = tex(Self.hdrFormat, samples: ms, usage: rt, "msScene", memoryless: memoryless)
        msDepth = tex(Self.depthFormat, samples: ms, usage: rt, "msDepth", memoryless: memoryless)
        if memoryless && (msScene == nil || msDepth == nil) {        // not supported after all: plain private targets
            msScene = tex(Self.hdrFormat, samples: ms, usage: rt, "msScene")
            msDepth = tex(Self.depthFormat, samples: ms, usage: rt, "msDepth")
            targetsMemoryless = false
        } else {
            targetsMemoryless = memoryless
        }
        // The studio (no room) path is the only user of the scene copy / back-face targets and its own 4x MSAA HDR target: not allocated in the game
        // (msHdr alone is ~101 MB at native 3x). `-StudioTargetsAlways 1` restores the old allocation for A/B memory measurements.
        if room == nil || UserDefaults.standard.bool(forKey: "StudioTargetsAlways") {
            sceneTex = tex(Self.hdrFormat, samples: 1, usage: rtr, "sceneTex")
            backTex = tex(.r32Float, samples: 1, usage: rtr, "backTex")
            backDepth = tex(Self.depthFormat, samples: 1, usage: rt, "backDepth")
            msHdr = tex(Self.hdrFormat, samples: ms, usage: rt, "msHdr")
        } else {
            sceneTex = nil; backTex = nil; backDepth = nil; msHdr = nil
        }
        hdrTex = tex(Self.hdrFormat, samples: 1, usage: rtr, "hdrTex")
    }

    // MARK: per-frame inputs

    func setUniforms(camera: CameraState, light: LightState, palette: Palette, params: FrameParams, viewSize: SIMD2<Float>) {
        var u = MelonUniforms()
        u.viewProj = camera.viewProj; u.view = camera.view; u.invViewProj = camera.invViewProj
        u.lightVP = light.lightVP; u.topVP = light.topVP
        u.camPos = SIMD4(camera.pos, params.time)
        u.camFwd = SIMD4(camera.fwd, 0)
        u.keyDir = SIMD4(light.dir, light.intensity)
        u.screen = SIMD4(viewSize.x, viewSize.y, 1 / viewSize.x, 1 / viewSize.y)
        useMatte = palette.matte
        u.shape = params.shape
        Self.applyPalette(&u, palette)
        u.misc = SIMD4(params.exposure, params.meshAlpha, cutout ? 1 : 0, palette.marking)
        u.bg = SIMD4(params.bg, 1)
        uniforms = u
        // Writes target shared buffers the GPU may still be reading from the previous frame; call beginFrame() first.
        waitIfNeeded()
        uboBuf.contents().copyMemory(from: &uniforms, byteCount: MemoryLayout<MelonUniforms>.stride)
        // Jelly Circuit: body 0 wears a rival's colours on the track (nil = the palette above, i.e. Bob's)
        if let pal = slots[0].palette { var ub = u; Self.applyPalette(&ub, pal); ub.misc.w = pal.marking; uboBuf.contents().copyMemory(from: &ub, byteCount: MemoryLayout<MelonUniforms>.stride) }
        // the other Jellies: the same frame uniforms with their own colours (the mouth byte is written per body in encodeFrame)
        for slot in slots.dropFirst() {
            var ub = u
            if let pal = slot.palette { Self.applyPalette(&ub, pal); ub.misc.w = pal.marking }
            slot.uboBuf.contents().copyMemory(from: &ub, byteCount: MemoryLayout<MelonUniforms>.stride)
        }
        lightBuf.contents().copyMemory(from: &uniforms.lightVP, byteCount: 64)
        topBuf.contents().copyMemory(from: &uniforms.topVP, byteCount: 64)
    }

    /// The palette-dependent uniform fields (everything a body's colour reads).
    private static func applyPalette(_ u: inout MelonUniforms, _ palette: Palette) {
        u.flesh = SIMD4(palette.flesh, 1)
        u.fleshDeep = SIMD4(palette.fleshDeep, 1)
        u.pale = SIMD4(palette.pale, 1)
        u.skin = SIMD4(palette.skin, 1)
        u.stripe = SIMD4(palette.stripe, 1)
        u.seed = SIMD4(palette.seed, 1)
        u.shape = SIMD4(palette.extra, BlueBelly.mode(for: palette))   // white-tone fleshDeep; .w = the blue-belly mode (BlueBelly.swift; shape is otherwise unused by the matte body shaders)
        u.shadowTint = SIMD4(palette.shadowTint, palette.matte ? 2 : 1)
    }

    /// Sets the colours of Jelly `i` (body 0 defaults to the palette given to `setUniforms`; set it when a character other than Bob is in slot 0).
    func setPalette(_ palette: Palette, body i: Int) { if i >= 0, i < slots.count { slots[i].palette = palette } }
    /// Jelly Circuit: a body wears a rival's colours on the track (any body, Bob's too) and its own again with nil (`own` = the roster colours, nil for Bob).
    func setRacePalette(_ palette: Palette?, own: Palette?, body i: Int) { if i < slots.count { slots[i].palette = palette ?? own } }
    /// The race track is drawn instead of the living room (the stage sets it each frame from the race flow).
    var raceVisible = false
    /// The course the track is built for (Race/RaceCourse.swift); the stage sets it with `raceVisible`.
    var raceCourse: CourseTier = .puddle
    /// What the room's wall trophy shelf shows (Trophies/); empty = no shelf.
    var trophyShelf = TrophyShelfSpec()
    /// The Jelly Show's stage set is drawn instead of the room (Show/ShowStage.swift).
    var showVisible = false
    /// The jersey band colour of a body (nil = none: the locked body shader draws him).
    func setJersey(_ team: WearTeam?, body i: Int) { if i < slots.count { slots[i].jersey = team } }
    func setHidden(_ hidden: Bool, body i: Int) { if i < slots.count { slots[i].hidden = hidden } }
    func setLegBlend(_ lb: [SIMD4<Float>], body i: Int) { if i < slots.count, lb.count == Skinner.legBlendCount { slots[i].legBlend = lb } }
    func setWaveBlend(_ ab: [SIMD4<Float>], body i: Int) { if i < slots.count, ab.count == Skinner.waveBlendCount { slots[i].waveBlend = ab } }
    func setBathLook(_ look: BathLook, body i: Int) { if i < slots.count { slots[i].bathLook = look } }
    /// A clean, neutral body for one picture (lobby portraits): no dirt / soot / lint / shine, mouth shut, no blush. Returns what puts the live state back.
    func neutralBody(_ i: Int) -> () -> Void {
        guard i >= 0, i < slots.count else { return {} }
        let live = (slots[i].bathLook, slots[i].mouthOpen, slots[i].blush, slots[i].waveBlend, slots[i].legBlend)
        slots[i].bathLook = .dry; slots[i].mouthOpen = 0; slots[i].blush = 0
        for k in slots[i].waveBlend.indices { slots[i].waveBlend[k] = .zero }          // (the live wave fillet is not in a picture of the arms at rest; the leg blend is re-set from the picture's own skin)
        return { [weak self] in
            guard let self, i < self.slots.count else { return }
            self.slots[i].bathLook = live.0; self.slots[i].mouthOpen = live.1; self.slots[i].blush = live.2
            self.slots[i].waveBlend = live.3; self.slots[i].legBlend = live.4
        }
    }
    func setMouth(_ m: Float, body i: Int) { if i < slots.count { slots[i].mouthOpen = m } }
    func setBlush(_ b: Float, body i: Int) { if i < slots.count { slots[i].blush = b } }
    func setBodyFX(_ v: Float, body i: Int) { if i < slots.count { slots[i].bodyFX = v } }
    /// Test / capture access: the blush a body is drawn with this frame.
    func blush(body i: Int) -> Float { i < slots.count ? slots[i].blush : 0 }

    /// `p` points at particleCount * 3 floats.
    func uploadParticles(_ p: UnsafePointer<Float>) {
        waitIfNeeded()
        memcpy(particleBuf.contents(), p, particleBytes)
    }

    /// Writes (or, with `values == nil`, restores the baked) mat channel of the given render vertices in the static stream.
    /// Call after `beginFrame()` (the buffer is shared with the GPU).
    func writeMat(_ vertices: [Int32], values: [Float]?, body: Int = 0) {
        waitIfNeeded()
        let slot = slots[body]
        slot.staticMaster.withUnsafeMutableBufferPointer { p in
            if let values {
                for (k, v) in vertices.enumerated() { p[4 * Int(v) + 3] = values[k] }
            } else {
                for v in vertices { p[4 * Int(v) + 3] = mesh.mat[Int(v)] }
            }
        }
        slot.staticChanged()
    }

    /// Blocks until the previous frame's GPU work finished, so `dynPointer`, uniforms and particles are safe to
    /// write. Call once per frame before writing `dynPointer`. setUniforms / uploadParticles / draw call it
    /// implicitly if you did not (the dynPointer writes then race with the GPU).
    func beginFrame() { waitIfNeeded() }

    private func waitIfNeeded() {
        if frameOwned { return }
        _ = inflight.wait(timeout: .now() + 1.0)
        frameOwned = true
        // next copy of every per-frame buffer; the GPU may still be reading the previous two
        ring = (ring + 1) % BodySlot.ring
        for slot in slots { slot.ring = ring; slot.syncStatic() }
    }

    /// The most recently skinned vertex stream of body `i` (pos + normal, 6 floats per vertex), for CPU readers (picking, outlines) between frames.
    /// Unlike `dynPointer(body:)` it does not acquire a frame.
    func skinPointer(body i: Int) -> UnsafePointer<Float> { UnsafePointer(slots[i].dynPointer) }

    // MARK: bath

    /// Writes the bath body-shader parameters (only when something changed; the frame is owned, so the GPU is not reading the buffer).
    private func uploadBathParams(_ slot: BodySlot) {
        let look = slot.bathLook
        let a = SIMD4<Float>(look.wet, look.sparkle, slot.foamAny ? 1 + Float(look.soap) : 0, look.dirt)          // .z: 0 no foam, else 1 + the soap (0 Jelly, 1 Lavender, 2 Mint, 3 Berry: the foam's colour)
        let p = slot.bathParamsBuf.contents()                 // this frame's copy (ring): written whole, ~2.3 KB
        p.storeBytes(of: a, toByteOffset: 0, as: SIMD4<Float>.self)
        p.storeBytes(of: SIMD4<Float>(BathSet.bodyCentre, look.sootStyle), toByteOffset: 16, as: SIMD4<Float>.self)      // .w = this Jelly's soot placement (Jelbie id + 1)
        let nf = min(look.foam.count, BathLook.rows * BathLook.cols)
        look.foam.withUnsafeBytes { src in memcpy(p + MelonBathParams.foamOffset, src.baseAddress!, nf * MemoryLayout<Float>.size) }
        let ns = min(look.soot.count, BathLook.rows * BathLook.cols)
        look.soot.withUnsafeBytes { src in memcpy(p + MelonBathParams.sootOffset, src.baseAddress!, ns * MemoryLayout<Float>.size) }
    }
    /// The body-shader (suds / soot / wet / sparkle) is used for this Jelly this frame.
    private func usesBathShader(_ slot: BodySlot) -> Bool {
        forceBathShader || slot.bathLook.wet > 0.001 || slot.bathLook.sparkle > 0.001 || slot.foamAny || slot.sootAny
    }

    /// Deformed surface point and normal for a body direction: the base-body render vertex whose REST direction (from the body centre) is
    /// closest, read from this frame's skinned positions, so it rides with walks, squishes and jiggles.
    private func surfaceAttach(_ dir: SIMD3<Float>) -> (p: SIMD3<Float>, n: SIMD3<Float>)? {
        ensureBodyVerts()
        if surfaceVertex < 0 || surfaceDirKey != dir {
            let d = simd_length(dir) > 1e-6 ? simd_normalize(dir) : SIMD3<Float>(0, 0, 1)
            let c = BathSet.bodyCentre
            var best = -2 as Float, bv = -1
            for v32 in bodyVerts {
                let v = Int(v32)
                let r = SIMD3<Float>(mesh.rest[3 * v], mesh.rest[3 * v + 1], mesh.rest[3 * v + 2]) - c
                let l = simd_length(r)
                if l < 1e-5 { continue }
                let s = simd_dot(r / l, d)
                if s > best { best = s; bv = v }
            }
            guard bv >= 0 else { return nil }
            surfaceVertex = bv; surfaceDirKey = dir
        }
        let q = slots[bathBody].dynPointer + 6 * surfaceVertex
        return (SIMD3(q[0], q[1], q[2]), SIMD3(q[3], q[4], q[5]))
    }

    private func ensureBodyVerts() {
        guard bodyVerts.isEmpty else { return }
        let end = mesh.armCapsule.map { $0.indexFirst } ?? (mesh.body.first + mesh.body.count)
        var seen = Set<Int32>()
        var i = mesh.body.first
        while i < end { seen.insert(Int32(mesh.index[i])); i += 1 }
        bodyVerts = seen.sorted()
    }

    /// Skinned surface point / normal at one of `BathOverlay.sparkleSpots` evenly spread directions (floating sparkles spawn there).
    private func sparkleSpot(_ i: Int) -> (p: SIMD3<Float>, n: SIMD3<Float>)? {
        ensureBodyVerts()
        if sparkleVerts.isEmpty {
            let n = BathOverlay.sparkleSpots, c = BathSet.bodyCentre
            for k in 0..<n {
                let y = 1 - 2 * (Float(k) + 0.5) / Float(n), rr = (1 - y * y).squareRoot(), a = Float(k) * 2.39996323
                let d = SIMD3<Float>(rr * sinf(a), y, rr * cosf(a))
                var best: Float = -2; var bv = bodyVerts.first.map { Int($0) } ?? 0
                for v32 in bodyVerts {
                    let v = Int(v32)
                    let r = SIMD3<Float>(mesh.rest[3 * v], mesh.rest[3 * v + 1], mesh.rest[3 * v + 2]) - c
                    let l = simd_length(r)
                    if l < 1e-5 { continue }
                    let s = simd_dot(r / l, d)
                    if s > best { best = s; bv = v }
                }
                sparkleVerts.append(bv)
            }
        }
        guard i < sparkleVerts.count else { return nil }
        let q = slots[bathBody].dynPointer + 6 * sparkleVerts[i]
        return (SIMD3(q[0], q[1], q[2]), SIMD3(q[3], q[4], q[5]))
    }

    /// World point on Bob's current (skinned) surface in rest direction `dir` from his body centre (tools use it to find where to press).
    func surfacePoint(dir: SIMD3<Float>) -> SIMD3<Float>? { surfaceAttach(dir)?.p }

    // MARK: draw

    func draw(drawable: CAMetalDrawable, showMesh: Bool) {
        guard var cmd = queue.makeCommandBuffer() else { releaseFrame(); return }
        cmd.label = "melon frame"
        guard encodeFrame(&cmd, target: drawable.texture, showMesh: showMesh) else { releaseFrame(); return }
        cmd.present(drawable)
        commit(cmd)
    }

    /// Offscreen variant (tests): renders to `target` (must be colorPixelFormat) and commits `cmd`.
    func draw(to target: MTLTexture, commandBuffer: MTLCommandBuffer, showMesh: Bool) {
        var cmd = commandBuffer
        guard encodeFrame(&cmd, target: target, showMesh: showMesh) else { releaseFrame(); return }
        commit(cmd)
    }

    private func releaseFrame() {
        if frameOwned { frameOwned = false; inflight.signal() }
    }

    private func commit(_ cmd: MTLCommandBuffer) {
        let sem = inflight
        let gt = gpuTimes
        let box = frameBox, pt = passTimes
        frameBox = nil
        let encL = encLabels, encRing = ring; encLabels = []
        // per-frame context for the PerfMeter window line (cache action, camera moving, room pixels shaded, footprint, focus flag)
        let moving = !(prevViewProj.map { $0 == uniforms.viewProj } ?? true)
        prevViewProj = uniforms.viewProj
        let dShaded = roomPixelsShaded - ctxShaded, dBase = roomPixelsBaseline - ctxBase
        ctxShaded = roomPixelsShaded; ctxBase = roomPixelsBaseline
        let frameCtx = FrameContextStats.Frame(action: Self.actionLabel(lastCacheAction), moving: moving, shadedShare: dBase > 0 ? dShaded / dBase : 1,
                                               footprint: Double(lastFootprintShare), focus: perfFocus, note: [perfNote, PerfOverlay.current].filter { !$0.isEmpty }.joined(separator: "+"))
        let ctxS = ctxStats, qw = queueWait, tCommit = CACurrentMediaTime()
        let slowCtx: String? = perfPasses ? "\(lastCacheAction) fp\(Int(lastFootprintShare * 100))% \(width)x\(height) bodies\(slots.filter { !$0.hidden }.count) bath\(bathLook.visible ? 1 : 0)" : nil
        cmd.addCompletedHandler { [weak self] c in
            self?.resolveEncoderSamples(encL, ring: encRing)
            let t = c.gpuEndTime - c.gpuStartTime
            PerfMeter.gpuDone(ms: t * 1000)
            if let box { pt.add("post", t); gt.add(box.add(t)) } else { gt.add(t) }
            ctxS.add(frameCtx, gpu: t)
            qw.add(gpuWait: c.gpuStartTime - tCommit, kernelWait: c.kernelStartTime - tCommit)
            if let slowCtx, t > 0.024 { pt.addSlow(String(format: "%.0fms ", t * 1000) + slowCtx) }
            sem.signal()
        }
        frameOwned = false
        cmd.commit()
        calibrator?.submit(on: queue)
    }

    // MARK: per-pass GPU timing (launch argument -PerfPasses 1; separate command buffers per pass, same pixels)

    /// Diagnostics only: shadow / height / room / Bob / post are committed as separate command buffers so each gets its own gpuStart/EndTime.
    let splitPasses = UserDefaults.standard.bool(forKey: "PerfPasses")
    /// Gate for the stage's `passes ms:` log line: -PerfPasses (split command buffers) or -PerfEncoders (timestamps, one command buffer).
    var perfPasses: Bool { splitPasses || perfEncoders }
    private let passTimes = PassTimeAccumulator()
    private var frameBox: FrameTimeBox?
    /// "label=ms ..." for the passes since the last call (empty unless -PerfPasses 1).
    func takePassStats() -> String { passTimes.takeDescription() }
    // MARK: PerfMeter context (room-cache hit %, room px shaded %, camera moving, focus)

    private let ctxStats = FrameContextStats()
    private var prevViewProj: simd_float4x4?
    private var ctxShaded = 0.0, ctxBase = 0.0
    /// The stage sets these (cheap, any time): the focus close-up is up / a free-text note (e.g. which overlay is open) echoed in the window line.
    var perfFocus = false
    var perfNote = ""
    /// One line since the last call: frames by cache action with their mean GPU ms, camera moving vs still (mean GPU ms), mean room pixels shaded
    /// and footprint, focus frames. Empty when no frame completed. PerfMeter appends it to each window line.
    func takePerfContext() -> String {
        let base = ctxStats.take()
        guard !base.isEmpty else { return base }
        var parts = [base, queueWait.take(), thermalLog.take(), String(format: "gpuMem %.0fMB", Double(device.currentAllocatedSize) / 1_048_576)]
        if let c = calibrator { parts.insert(c.take(), at: 1) }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// -GpuCal 1: a fixed-cost compute workload timed every frame (GpuCal.swift), to tell "the GPU got slower" from "our frame got slower".
    private lazy var calibrator: GpuCalibrator? = GfxFlags.flag("GpuCal", defaultOn: false) ? GpuCalibrator(device: device, library: library) : nil
    private let queueWait = QueueWaitStats()
    private let thermalLog = ThermalLog()
    private static func actionLabel(_ a: RoomCacheAction) -> String {
        switch a { case .use: return "use"; case .build: return "build"; case .bypass(let m): return "bypass-" + m.rawValue }
    }
    /// Test aid (ablation timing): passes named here are not encoded ("shadow", "height", "post", "blended"). Never set in the app.
    var debugSkip: Set<String> = []

    // MARK: per-encoder GPU timestamps (launch argument -PerfEncoders 1; one frame in flight at a time, i.e. a draining test / capture loop)

    /// Diagnostics only: every render encoder of the frame gets stage-boundary timestamps (vertex start .. fragment end), so each encoder's own
    /// execution span is reported ("E:label") without the dependency waits that per-command-buffer gpuStart/EndTime (-PerfPasses) include.
    let perfEncoders = UserDefaults.standard.bool(forKey: "PerfEncoders")
    private var counterBufs: [MTLCounterSampleBuffer?] = Array(repeating: nil, count: BodySlot.ring)
    private var encLabels: [String] = []
    private let tickClock = GPUTickClock()
    private func instrument(_ rp: MTLRenderPassDescriptor, _ label: String) {
        guard perfEncoders else { return }
        if counterBufs[ring] == nil, device.supportsCounterSampling(.atStageBoundary), let set = device.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue }) {
            let d = MTLCounterSampleBufferDescriptor()
            d.counterSet = set; d.storageMode = .shared; d.sampleCount = 64; d.label = "encoder timestamps"
            counterBufs[ring] = try? device.makeCounterSampleBuffer(descriptor: d)
            tickClock.start(device)
        }
        guard let sb = counterBufs[ring], encLabels.count * 2 + 2 <= sb.sampleCount, let a = rp.sampleBufferAttachments[0] else { return }
        a.sampleBuffer = sb
        a.startOfVertexSampleIndex = encLabels.count * 2
        a.endOfVertexSampleIndex = MTLCounterDontSample
        a.startOfFragmentSampleIndex = MTLCounterDontSample
        a.endOfFragmentSampleIndex = encLabels.count * 2 + 1
        encLabels.append(label)
    }
    /// Runs when the frame's last command buffer completes: turns the timestamp pairs into per-label ms.
    private func resolveEncoderSamples(_ labels: [String], ring r: Int) {
        guard perfEncoders, let sb = counterBufs[r], !labels.isEmpty else { return }
        guard let data = try? sb.resolveCounterRange(0..<(labels.count * 2)) else { return }
        let scale = tickClock.secondsPerTick(device)
        data.withUnsafeBytes { raw in
            let ts = raw.bindMemory(to: MTLCounterResultTimestamp.self)
            for (i, l) in labels.enumerated() where ts.count > 2 * i + 1 {
                let a = ts[2 * i].timestamp, b = ts[2 * i + 1].timestamp
                if a != MTLCounterErrorValue, b != MTLCounterErrorValue, b >= a { passTimes.add("E:" + l, Double(b - a) * scale) }
            }
        }
    }
    // MARK: static-room cache (GfxSavings.swift)

    /// Cache the static room's resolved colour and re-shade only the footprint of Bob / his shadow / the tray. The stage sets this from
    /// `-RoomCache`; the offscreen `draw(to:)` path used by the golden tests only uses it when a test turns it on.
    var roomCacheEnabled = false
    /// Capture / test aid: draw the room at this hour instead of the DayClock's.
    var dayHourOverride: Double?
    /// 0...1: the sleepers are tucked in (the stage sets it): the lamp dims and the quilt over the cuddle pile fades in.
    /// The quilt RoomProp is parked (tuck-in stays as lamp dim + room darken). Flip to bring it back.
    static let showQuilt = false
    var tuckAmount: Float = 0
    /// The storm at the windows (Melon/Weather.swift), set by the stage each frame; clear everywhere but the living room.
    var weatherLook = WeatherLook()
    /// Where the quilt lies (centre x, z; half size x, z): the sleepers' pile. Set by the stage.
    var quiltSpot: (centre: SIMD2<Float>, half: SIMD2<Float>)?
    private func quiltProps(_ t: Float) -> [RoomProp] {
        guard let q = quiltSpot else { return [] }
        return [RoomProp(kind: .quilt, pos: q.centre, scale: t, half: q.half)]
    }
    private var roomCacheState = RoomCacheState()
    private var roomCacheTex: MTLTexture?
    private(set) var lastCacheAction = RoomCacheAction.bypass(.disabled)
    /// Share of the viewport re-shaded on the last frame (1 = the whole room).
    private(set) var lastFootprintShare: Float = 1
    private(set) var lastFootprintRect: MTLScissorRect?
    /// Room pixels shaded vs what the old path would shade (summed over frames since the last `resetRoomCacheCounters`).
    private(set) var roomPixelsShaded: Double = 0, roomPixelsBaseline: Double = 0
    var roomCacheSummary: String { roomCacheState.summary }
    var roomCacheHitRate: Double { roomCacheState.hitRate }
    func resetRoomCacheCounters() { roomCacheState.resetCounters(); roomPixelsShaded = 0; roomPixelsBaseline = 0 }
    /// Test hook: forget the cache.
    func invalidateRoomCache() { roomCacheState.invalidate() }
    /// Memory warning: forget the cache AND free its screen-sized texture. The next frames re-shade the whole room (a normal cache miss) and
    /// rebuild the texture only once the room has been still for a few frames, so nothing visible changes.
    func releaseRoomCache() { roomCacheState.invalidate(); roomCacheTex = nil }

    /// World AABB of the vertices Bob is drawn with this frame (CPU copy in the shared dynamic buffer; call after waitIfNeeded).
    private func bobBounds(_ body: Int = 0) -> (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var x0 = Float.infinity, y0 = Float.infinity, z0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity, z1 = -Float.infinity
        slots[body].dynPointer.withMemoryRebound(to: Float.self, capacity: vertexCount * 6) { p in
            var i = 0
            let n = vertexCount * 6
            while i < n {
                let x = p[i], y = p[i + 1], z = p[i + 2]
                if x < x0 { x0 = x }; if x > x1 { x1 = x }
                if y < y0 { y0 = y }; if y > y1 { y1 = y }
                if z < z0 { z0 = z }; if z > z1 { z1 = z }
                i += 6
            }
        }
        return (SIMD3(x0, y0, z0), SIMD3(x1, y1, z1))
    }

    // MARK: GPU options (GfxOpt)

    /// Visible slots, nearest body first when `gfxOpt.frontToBack` (distance from the camera to the centre of the skinned AABB), else in slot order.
    private func bodyOrder(camPos: SIMD3<Float>) -> [Int] {
        let visible = slots.indices.filter { !slots[$0].hidden }
        guard gfxOpt.frontToBack, visible.count > 1 else { return visible }
        let dist = visible.map { i -> Float in let b = bobBounds(i); return simd_length((b.lo + b.hi) * 0.5 - camPos) }
        return zip(visible, dist).sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// mask 15: the plain fsSoftMatteBath (the bit-exact reference BathSootSeedZeroTests hashes). Otherwise fsSoftMatteBathSpec with the
    /// soot (1) / foam (2) / wet (4) / sparkle (8) blocks compiled in per `mask` (a specialised build folds a few ulps differently).
    nonisolated static func makeBathVariant(device: MTLDevice, library: MTLLibrary, vd: MTLVertexDescriptor, mask: Int, jelly: Bool = false) -> MTLRenderPipelineState? {
        let fsOpt: MTLFunction?
        if jelly {          // JellyLook: the same shader with function constant 5 (JellyFinish.h) compiled in
            let cv = MTLFunctionConstantValues()
            var on = true; cv.setConstantValue(&on, type: .bool, index: 5)
            if mask == 15 { fsOpt = try? library.makeFunction(name: "fsSoftMatteBath", constantValues: cv) }
            else {
                for bit in 0..<4 { var b = (mask >> bit) & 1 == 1; cv.setConstantValue(&b, type: .bool, index: bit) }
                fsOpt = try? library.makeFunction(name: "fsSoftMatteBathSpec", constantValues: cv)
            }
        } else if mask == 15 {
            fsOpt = try? library.makeFunction(name: "fsSoftMatteBath", constantValues: MTLFunctionConstantValues())          // (function constant 5 = JellyFinish.h stays undefined: compiled out)
        } else {
            let cv = MTLFunctionConstantValues()
            for bit in 0..<4 { var on = (mask >> bit) & 1 == 1; cv.setConstantValue(&on, type: .bool, index: bit) }
            fsOpt = try? library.makeFunction(name: "fsSoftMatteBathSpec", constantValues: cv)
        }
        guard let fs = fsOpt, let vs = library.makeFunction(name: "vsJelly") else {
            print("MelonRenderer: fsSoftMatteBath variant \(mask) unavailable"); return nil
        }
        let d = MTLRenderPipelineDescriptor()
        d.label = "matte bath \(mask)"
        d.vertexFunction = vs; d.fragmentFunction = fs
        d.vertexDescriptor = vd
        d.colorAttachments[0].pixelFormat = hdrFormat
        d.depthAttachmentPixelFormat = depthFormat
        d.rasterSampleCount = msaa
        do { return try device.makeRenderPipelineState(descriptor: d) } catch { print("MelonRenderer: matte bath \(mask) failed: \(error)"); return nil }
    }

    /// The bath body pipeline for this slot's look: specialised when `gfxOpt.bathVariants`, else the all-in-one shader.
    private func bathPipeline(_ slot: BodySlot, jelly: Bool = false) -> MTLRenderPipelineState {
        let l = slot.bathLook
        if jelly {          // JellyLook (round 5): the bath body shader with the jelly finish, keyed apart (100 + mask)
            let m = gfxOpt.bathVariants ? ((slot.sootAny ? 1 : 0) | (slot.foamAny ? 2 : 0) | (l.wet > 0.001 ? 4 : 0) | (l.sparkle > 0.001 ? 8 : 0)) : 15
            if let p = pMatteBathVariants[100 + m] { return p }
            let p = MelonPipelines.shared(device: device, key: "bath/\(100 + m)") { Self.makeBathVariant(device: device, library: library, vd: meshVD, mask: m, jelly: true) } ?? pMatteBath
            pMatteBathVariants[100 + m] = p
            return p
        }
        guard gfxOpt.bathVariants else { return pMatteBath }
        let mask = (slot.sootAny ? 1 : 0) | (slot.foamAny ? 2 : 0) | (l.wet > 0.001 ? 4 : 0) | (l.sparkle > 0.001 ? 8 : 0)
        if mask == 15 { return pMatteBath }
        if let p = pMatteBathVariants[mask] { return p }
        let p = MelonPipelines.shared(device: device, key: "bath/\(mask)") { Self.makeBathVariant(device: device, library: library, vd: meshVD, mask: mask) } ?? pMatteBath
        pMatteBathVariants[mask] = p
        return p
    }

    /// Shadow / height depth maps and the depth-only pipeline for this frame (16-bit when `gfxOpt.shadowDepth16`, made on first use).
    private func shadowMaps() -> (shadow: MTLTexture, top: MTLTexture, pipeline: MTLRenderPipelineState, format: MTLPixelFormat) {
        guard gfxOpt.shadowDepth16 else { return (shadowTex, topTex, pDepth, Self.depthFormat) }
        if shadowTex16 == nil || topTex16 == nil || pDepth16 == nil {
            func depthMap(_ size: Int, _ label: String) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth16Unorm, width: size, height: size, mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                let t = device.makeTexture(descriptor: d); t?.label = label; return t
            }
            let pd = MTLRenderPipelineDescriptor()
            pd.label = "depth16"
            pd.vertexFunction = library.makeFunction(name: "depthVS")
            let posVD = MTLVertexDescriptor()
            posVD.attributes[0].format = .float3; posVD.attributes[0].offset = 0; posVD.attributes[0].bufferIndex = 1
            posVD.layouts[1].stride = 24
            pd.vertexDescriptor = posVD
            pd.depthAttachmentPixelFormat = .depth16Unorm
            pd.rasterSampleCount = 1
            shadowTex16 = depthMap(shadowSize, "shadow map 16"); topTex16 = depthMap(topSize, "height map 16")
            pDepth16 = try? device.makeRenderPipelineState(descriptor: pd)
        }
        guard let s = shadowTex16, let t = topTex16, let p = pDepth16 else { return (shadowTex, topTex, pDepth, Self.depthFormat) }
        return (s, t, p, .depth16Unorm)
    }

    /// The opt-in cheaper matte body pipeline for `tier` (1...3), built once (function constant `fastTier`). nil -> the locked shader is used.
    private func fastMattePipeline(tier: Int, belly: Bool = true, teddy: Bool = true) -> MTLRenderPipelineState? {
        let key = tier + (belly ? 10 : 0) + (teddy ? 20 : 0) + 100 * matteProbe + 1000 * gfxOpt.fibreMode
        if let p = pMatteFast[key] { return p }
        guard let p = MelonPipelines.makeMatteSpec(device: device, library: library, vd: meshVD, tier: tier, belly: belly, teddy: teddy, probe: matteProbe, fibre: gfxOpt.fibreMode) else { return nil }
        pMatteFast[key] = p
        return p
    }

    private func jellyLookPipeline(tier: Int, belly: Bool, teddy: Bool, blended: Bool) -> MTLRenderPipelineState? {
        let key = tier + (belly ? 10 : 0) + (teddy ? 20 : 0) + 100 * matteProbe + 1000 * gfxOpt.fibreMode + (blended ? 5000 : 0)
        if let p = pJellyLook[key] { return p }
        // the see-through variant uses dual-source blending (tint what is behind); if that pipeline cannot be made, the plain alpha blend is the fallback
        guard let p = MelonPipelines.shared(device: device, key: "look/\(key)", { JellyLook.makeWithFallback(device: device, library: library, vd: meshVD, tier: tier, belly: belly, teddy: teddy, probe: matteProbe, fibre: gfxOpt.fibreMode, blended: blended) }) else { return nil }
        pJellyLook[key] = p
        return p
    }

    /// The 64^3 lattice texture behind -FibreLUT (MelonPipelines.fibreNoise: built during the launch warm-up; also bound, unused, by the exact pipelines).
    private func fibreNoiseTexture() -> MTLTexture? { MelonPipelines.fibreNoise(device) }

    // MARK: jersey (Wear/GfxJersey.metal)

    nonisolated static func makeJerseyPipeline(device: MTLDevice, library: MTLLibrary, vd: MTLVertexDescriptor, jelly: Bool) -> MTLRenderPipelineState? {
        var fsJ: MTLFunction?
        if jelly { let cv = MTLFunctionConstantValues(); var on = true; cv.setConstantValue(&on, type: .bool, index: 5); fsJ = try? library.makeFunction(name: "fsSoftMatteJersey", constantValues: cv) }
        else { fsJ = try? library.makeFunction(name: "fsSoftMatteJersey", constantValues: MTLFunctionConstantValues()) }
        guard let vs = library.makeFunction(name: "vsJellyJersey"), let fs = fsJ else { print("MelonRenderer: jersey shader unavailable"); return nil }
        let d = MTLRenderPipelineDescriptor()
        d.label = "matte jersey"
        d.vertexFunction = vs; d.fragmentFunction = fs
        d.vertexDescriptor = vd
        d.colorAttachments[0].pixelFormat = hdrFormat
        d.depthAttachmentPixelFormat = depthFormat
        d.rasterSampleCount = msaa
        guard let p = try? device.makeRenderPipelineState(descriptor: d) else { print("MelonRenderer: jersey pipeline failed"); return nil }
        return p
    }

    private func jerseyPipeline(jelly: Bool = false) -> MTLRenderPipelineState? {
        if jelly, let p = pJerseyJelly { return p }
        if !jelly, let p = pJersey { return p }
        guard let p = MelonPipelines.shared(device: device, key: jelly ? "jerseyJelly" : "jersey", { Self.makeJerseyPipeline(device: device, library: library, vd: meshVD, jelly: jelly) }) else { return nil }
        if jelly { pJerseyJelly = p } else { pJersey = p }
        return p
    }
    /// One byte per render vertex: 1 for the egg, 0 for the arm capsules and foot beans (they share the mesh; their rest y overlaps the band).
    private func eggFlags() -> MTLBuffer? {
        if let b = eggFlagBuf { return b }
        var f = [UInt8](repeating: 1, count: mesh.vertexCount)
        if let info = mesh.armCapsule {
            for side in [-1, 1] {
                let a = info.first(side: side), e = info.beanFirst(side: side) + FootBean.vertexCount
                for i in a..<min(e, f.count) { f[i] = 0 }
            }
            if info.tailFirst >= 0 { for i in info.tailFirst..<min(info.tailFirst + TailBean.vertexCount, f.count) { f[i] = 0 } }
            if info.teddyFirst >= 0 { for i in info.teddyFirst..<min(info.teddyFirst + TeddyBean.vertexCount, f.count) { f[i] = 0 } }
            if info.antennaFirst >= 0 { for i in info.antennaFirst..<min(info.antennaFirst + AntennaBean.vertexCount, f.count) { f[i] = 0 } }
        }
        eggFlagBuf = device.makeBuffer(bytes: f, length: max(f.count, 1), options: .storageModeShared)
        eggFlagBuf?.label = "jersey egg flags"
        return eggFlagBuf
    }
    /// Shader parameters of a team's band: cloth and trim, with the shadow side of each.
    static func jerseyParams(_ t: WearTeam) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let c = t.linear, cr = WearTeam.creamLinear
        return (SIMD4(c, 1), SIMD4(c * 0.56, 1), SIMD4(cr, 1), SIMD4(cr * 0.62, 1), SIMD4(0.22, 0.51, 0.008, 0.03))
    }

    // MARK: MetalFX spatial upscaling (GfxUpscaler.swift)

    /// When on and the target (drawable) is larger than the render size set by `resize`, post renders at render size and MetalFX upscales
    /// to the target. Off: the old path (the OS scales a smaller drawable). `-MetalFX 1`; never on in the simulator (no MetalFX there).
    var metalFXEnabled = false
    /// Transparent cut-out (the species picker): the room is not drawn, the colour target clears to a sentinel alpha that `postFS` turns into coverage.
    var cutout = false
    private var upscaler: GfxUpscaler?
    /// One MTLFXSpatialScaler (+ its in/out textures) per ladder rung, kept: creation is expensive, so a RenderScaler step between rungs it has
    /// already visited only swaps which one is encoded. Small cap: a rung is ~(in + out) bgra8 textures.
    private var upscalerCache: [String: GfxUpscaler] = [:]
    private(set) var upscaledFrames = 0
    /// "off" / "on 804x1748->1206x2622" / "unavailable (simulator)" for the env log.
    var metalFXState: String {
        if !metalFXEnabled { return "off" }
        if !GfxUpscaler.compiledIn { return "unavailable (no MetalFX in this SDK / simulator)" }
        if !GfxUpscaler.supported(device) { return "unavailable (device unsupported)" }
        if let u = upscaler { return "on \(u.inW)x\(u.inH)->\(u.outW)x\(u.outH), \(upscaledFrames) frames" }
        return "on (native size, not scaling)"
    }

    /// Render-target (re)creations since launch: a steady value while idle / entering focus means no per-frame target churn.
    private(set) var targetRebuilds = 0

    /// Ends the current command buffer (recording `label`'s GPU time) and continues in a fresh one. No-op unless splitPasses.
    private func split(_ cmd: inout MTLCommandBuffer, _ label: String) {
        guard splitPasses, let next = queue.makeCommandBuffer() else { return }
        let box = frameBox ?? FrameTimeBox()
        frameBox = box
        let pt = passTimes
        cmd.addCompletedHandler { c in
            let t = c.gpuEndTime - c.gpuStartTime
            pt.add(label, t); _ = box.add(t)
        }
        cmd.commit()
        cmd = next
    }

    private func encodeFrame(_ cmd: inout MTLCommandBuffer, target: MTLTexture, showMesh: Bool) -> Bool {
        if width > 0 && wantMemoryless != targetsMemoryless { resize(width: width, height: height) }     // gfxOpt changed since the targets were made
        guard let msScene, let msDepth, let hdrTex else { return false }
        waitIfNeeded()
        encLabels = []
        // mouthOpen rides in `stripe.w` (byte 460 of MelonUniforms); written here so it is always current for this frame.
        for (i, slot) in slots.enumerated() {
            slot.uboBuf.contents().storeBytes(of: min(max(forcedMouth ?? slot.mouthOpen, 0), 1), toByteOffset: 460, as: Float.self)
            // The baby-blue Jelbie has no cheek blush at all (rest or emotional): the lighter front stands instead. Every other colour keeps its blush.
            let fleshAt = MemoryLayout<MelonUniforms>.offset(of: \.flesh) ?? 0
            let isBlue = BlueBelly.noBlushOnBlue && BlueBelly.isBlueFlesh(slot.uboBuf.contents().load(fromByteOffset: fleshAt, as: SIMD4<Float>.self))
            slot.uboBuf.contents().storeBytes(of: isBlue ? 0 : min(max(forcedBlush ?? slot.blush, 0), 1), toByteOffset: 476, as: Float.self)          // seed.w
            slot.uboBuf.contents().storeBytes(of: slot.bodyFX, toByteOffset: (MemoryLayout<MelonUniforms>.offset(of: \.misc) ?? 0) + 12, as: Float.self)          // misc.w (the palette's `marking` rode there once; no shader reads it)
            _ = i
        }
        let m = mesh
        let bodyAndSeeds = m.body.count + m.seeds.count
        let tri = MTLPrimitiveType.triangle

        // shadow map + top-down height map (32-bit, or 16-bit with gfxOpt.shadowDepth16; the locals shadow the stored 32-bit maps below)
        let (shadowTex, topTex, pDepthNow, shadowFormat) = shadowMaps()
        lastShadowFormat = shadowFormat
        for (tex, mbuf, label) in [(shadowTex, lightBuf, "shadow"), (topTex, topBuf, "height")] where !debugSkip.contains(label) {
            let rp = MTLRenderPassDescriptor()
            rp.depthAttachment.texture = tex
            rp.depthAttachment.loadAction = .clear; rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .store
            instrument(rp, label)
            guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
            e.label = label
            e.setRenderPipelineState(pDepthNow)
            e.setDepthStencilState(dsLessWrite)
            e.setCullMode(.none)
            e.setFrontFacing(.counterClockwise)
            e.setDepthBias(2, slopeScale: 2, clamp: 0)
            e.setVertexBuffer(mbuf, offset: 0, index: 0)
            for slot in slots where !slot.hidden {
                e.setVertexBuffer(slot.dynBuf, offset: 0, index: 1)
                e.drawIndexedPrimitives(type: tri, indexCount: bodyAndSeeds, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: 0)
            }
            e.endEncoding()
            split(&cmd, label)
        }

        // Game: the room and Bob share one MSAA pass that resolves straight to hdrTex (matte Bob needs no scene copy / back faces).
        if let room {
            room.raceCourse = raceCourse
            room.raceVisible = raceVisible
            room.showVisible = showVisible
            room.fog = raceVisible ? SIMD3(45, 150, 0.5) : parkVisible ? SIMD3(34, 90, 0.3) : SIMD3(14, 32, 0.3)
            let tuckQ = (tuckAmount * 10).rounded() / 10          // quantised: the room cache is rebuilt per step of the dim, not per frame
            room.daylight = (dayHourOverride.map { DayLight.at(hour: $0) } ?? DayLight.at(hour: DayClock.shared.displayHour)).tucked(tuckQ)
            room.weatherGPU = WeatherGPU(look: weatherLook, time: uniforms.camPos.w, width: width, height: height)
            room.props = ((Self.showQuilt && tuckQ > 0.05) ? quiltProps(tuckQ) : []) + (trophyShelf.isEmpty ? [] : [RoomProp(kind: .shelf, pos: .zero, level: Float(RoomLayout.revision & 0xFFFF), shelf: trophyShelf)])          // (level = the room's layout revision: the shelf hangs between THIS room's windows)
            // ---- bath: bathroom on/off, props over Bob, body shader parameters ----
            room.bathVisible = bathLook.visible
            room.bathTime = uniforms.camPos.w
            let vw = uniforms.view
            room.bathOverlay.compose(look: bathLook, time: uniforms.camPos.w,
                                     camRight: SIMD3(vw.columns.0.x, vw.columns.1.x, vw.columns.2.x), camUp: SIMD3(vw.columns.0.y, vw.columns.1.y, vw.columns.2.y),
                                     sparkleAt: { [self] i in sparkleSpot(i) })
            room.commitBathOverlay()
            let bodyBath = usesBathShader(slots[bathBody])
            for slot in slots where !slot.hidden && usesBathShader(slot) { uploadBathParams(slot) }
            lastBodyPipeline = bodyBath ? "matteBath" : (gfxOpt.fastMatteTier > 0 ? "matteFast\(gfxOpt.fastMatteTier)" : "matte")

            room.keyDir = SIMD3(uniforms.keyDir.x, uniforms.keyDir.y, uniforms.keyDir.z)
            let camPos3 = SIMD3<Float>(uniforms.camPos.x, uniforms.camPos.y, uniforms.camPos.z)
            let fullPx = Double(width * height)

            // Room cache: decide before the main pass (a build is its own pass, first).
            room.cutout = cutout
            var action = RoomCacheAction.bypass(.disabled)
            var scissor: MTLScissorRect?                  // the box around every footprint
            var scissors: [MTLScissorRect] = []           // the footprints themselves (disjoint)
            if roomCacheEnabled && !cutout {
                // One Jelly: one footprint with the tray / bath pieces folded in (the original single rect). Several: one footprint per visible
                // Jelly (Bob's with the bath pieces) plus the tray's, merged where they touch, so spread-out Jellies keep the saving.
                var rects: [RoomFootprint.Rect] = []
                func footprint(_ lo0: SIMD3<Float>, _ hi0: SIMD3<Float>) -> RoomFootprint.Rect {
                    RoomFootprint.rect(min: lo0, max: hi0, shadowDir: GameCamera.shadowDir, viewProj: uniforms.viewProj, width: width, height: height)
                }
                var (lo, hi) = bobBounds(bathBody)
                let single = slots.count == 1
                if single, let d = room.diningBounds { lo = simd_min(lo, d.lo); hi = simd_max(hi, d.hi) }
                if single { for w in room.wearBounds { lo = simd_min(lo, w.lo); hi = simd_max(hi, w.hi) } }
                if let b = room.bathOverlay.bounds { lo = simd_min(lo, b.lo); hi = simd_max(hi, b.hi) }
                if room.bathVisible {       // the water disc is drawn inside the footprint too
                    let c = BathModels.basinCentre, r = BathModels.waterR
                    lo = simd_min(lo, SIMD3(c.x - r, 0, c.y - r)); hi = simd_max(hi, SIMD3(c.x + r, BathModels.waterY, c.y + r))
                }
                rects.append(footprint(lo, hi))
                if !single {
                    for i in 0..<slots.count where i != bathBody && !slots[i].hidden { let b = bobBounds(i); rects.append(footprint(b.lo, b.hi)) }
                    for d in room.diningBoxes { rects.append(footprint(d.lo, d.hi)) }
                    for w in room.wearBounds { rects.append(footprint(w.lo, w.hi)) }
                    rects = RoomFootprint.mergeOverlapping(rects)
                }
                let rect = rects[0]
                let share = single ? RoomFootprint.share(rect, width: width, height: height)
                                   : Float(rects.reduce(0) { $0 + $1.area }) / Float(Swift.max(width * height, 1))
                room.ensureBuilt()      // a swapped room (RoomLayout.apply) bumps staticVersion before the key is read
                var key = RoomCacheKey()
                key.viewProj = uniforms.viewProj; key.camPos = camPos3; key.width = width; key.height = height
                key.themeTint = room.theme.tint; key.propsVersion = room.staticVersion
                key.keyDir = room.keyDir; key.keyIntensity = room.keyIntensity; key.fog = room.fog; key.daylight = room.daylight
                key.bath = room.bathVisible
                action = roomCacheState.frame(key: key, footprint: share, enabled: true)
                if action == .build {
                    if roomCacheTex == nil || roomCacheTex!.width != width || roomCacheTex!.height != height {
                        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.hdrFormat, width: width, height: height, mipmapped: false)
                        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                        roomCacheTex = device.makeTexture(descriptor: d)
                        roomCacheTex?.label = "room cache"
                    }
                    if let cacheTex = roomCacheTex {
                        // the same room render the old path does, minus Bob-dependent shading (no shadow map / contact AO: camPos.w = 0)
                        let crp = MTLRenderPassDescriptor()
                        let cca = crp.colorAttachments[0]!
                        cca.texture = msScene; cca.resolveTexture = cacheTex
                        cca.loadAction = .clear; cca.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                        cca.storeAction = .multisampleResolve
                        crp.depthAttachment.texture = msDepth
                        crp.depthAttachment.loadAction = .clear; crp.depthAttachment.clearDepth = 1
                        crp.depthAttachment.storeAction = .dontCare
                        instrument(crp, "roomcache")
                        guard let ce = cmd.makeRenderCommandEncoder(descriptor: crp) else { return false }
                        ce.label = "room cache build"
                        room.weatherMarkPane = true
                        room.encode(ce, viewProj: uniforms.viewProj, camPos: camPos3, lightViewProj: nil, shadowTex: nil, parts: .staticOnly)
                        room.weatherMarkPane = false
                        ce.endEncoding()
                        split(&cmd, "roomcache")
                        roomPixelsShaded += fullPx      // the one-off build cost
                    } else { action = .bypass(.disabled) }
                }
                if action == .use || action == .build {
                    scissors = rects.map { MTLScissorRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) }
                    let x0 = rects.map(\.x).min()!, y0 = rects.map(\.y).min()!
                    let x1 = rects.map { $0.x + $0.w }.max()!, y1 = rects.map { $0.y + $0.h }.max()!
                    scissor = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                }
                lastFootprintShare = (action == .use || action == .build) ? share : 1
                lastFootprintRect = scissor
            }
            lastCacheAction = action
            roomPixelsBaseline += fullPx

            let rp = MTLRenderPassDescriptor()
            let ca = rp.colorAttachments[0]!
            ca.texture = msScene; ca.resolveTexture = hdrTex
            ca.loadAction = .clear; ca.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: cutout ? 8 : 0)
            ca.storeAction = splitPasses ? .storeAndMultisampleResolve : .multisampleResolve
            rp.depthAttachment.texture = msDepth
            rp.depthAttachment.loadAction = .clear; rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = splitPasses ? .store : .dontCare
            instrument(rp, splitPasses ? "room" : "room+bob")
            guard var e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
            e.label = splitPasses ? "room" : "room + bob"
            if let sc = scissor, let cacheTex = roomCacheTex {
                roomPixelsShaded += Double(scissors.reduce(0) { $0 + $1.width * $1.height })
                // Cached colour only OUTSIDE the footprint (four scissored strips), so the pixels inside see exactly the old draw sequence
                // (a full-screen underlay changed the resolve of a few of Bob's edge pixels by 1-3 levels).
                e.pushDebugGroup("room cache")
                e.setRenderPipelineState(pCacheBlit)
                e.setDepthStencilState(dsAlwaysNoWrite)
                e.setCullMode(.none)
                e.setFragmentTexture(cacheTex, index: 0)
                var weatherBytes = room.weatherGPU
                e.setFragmentBytes(&weatherBytes, length: MemoryLayout<WeatherGPU>.stride, index: 0)          // (the storm on the glass the cache build marked; clear = a plain copy)
                let strips: [MTLScissorRect]
                if scissors.count == 1 {
                    strips = [MTLScissorRect(x: 0, y: 0, width: width, height: sc.y),
                              MTLScissorRect(x: 0, y: sc.y + sc.height, width: width, height: height - sc.y - sc.height),
                              MTLScissorRect(x: 0, y: sc.y, width: sc.x, height: sc.height),
                              MTLScissorRect(x: sc.x + sc.width, y: sc.y, width: width - sc.x - sc.width, height: sc.height)]
                } else {
                    strips = RoomFootprint.complement(of: scissors.map { RoomFootprint.Rect(x: $0.x, y: $0.y, w: $0.width, h: $0.height) }, width: width, height: height)
                        .map { MTLScissorRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) }
                }
                for r in strips where r.width > 0 && r.height > 0 {
                    e.setScissorRect(r)
                    e.drawPrimitives(type: tri, vertexStart: 0, vertexCount: 3)
                }
                e.popDebugGroup()
                for fp in scissors {
                    e.setScissorRect(fp)
                    room.encode(e, viewProj: uniforms.viewProj, camPos: camPos3, lightViewProj: uniforms.lightVP, shadowTex: shadowTex,
                                topViewProj: uniforms.topVP, heightTex: topTex, parts: .staticOnly)
                    room.encode(e, viewProj: uniforms.viewProj, camPos: camPos3, lightViewProj: uniforms.lightVP, shadowTex: shadowTex,
                                topViewProj: uniforms.topVP, heightTex: topTex, parts: .diningOnly)
                }
                e.setScissorRect(sc)
            } else if !bodyProbe.contains(.skipRoom) {
                roomPixelsShaded += fullPx
                room.encode(e, viewProj: uniforms.viewProj, camPos: camPos3, lightViewProj: uniforms.lightVP, shadowTex: shadowTex,
                            topViewProj: uniforms.topVP, heightTex: topTex)
            }
            if splitPasses {      // diagnostics: Bob in his own pass / command buffer (load the room's MSAA colour + depth back)
                e.endEncoding()
                split(&cmd, "room")
                ca.loadAction = .load; ca.storeAction = .multisampleResolve
                rp.depthAttachment.loadAction = .load; rp.depthAttachment.storeAction = .dontCare
                instrument(rp, "bob")
                guard let e2 = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
                e2.label = "bob"
                if let sc = scissor { e2.setScissorRect(sc) }
                e = e2
            }
            e.setFrontFacing(.counterClockwise)
            e.setDepthStencilState(dsLessWrite)
            e.setCullMode(.back)
            let order = bodyOrder(camPos: camPos3)
            let shapeAt = MemoryLayout<MelonUniforms>.offset(of: \.shape) ?? 0
            lastBodyOrder = order
            let tierNow = gfxOpt.fastMatteTier
            var jellyLater: [Int] = []          // JellyLook: see-through bodies are drawn after all the others (JellyLook.swift)
            let fleshOff = MemoryLayout<MelonUniforms>.offset(of: \.flesh) ?? 0
            func jellyKind(_ slot: BodySlot) -> Int {
                guard JellyLook.level > 0 else { return 0 }
                let flesh = slot.uboBuf.contents().load(fromByteOffset: fleshOff, as: SIMD4<Float>.self)
                let bm = slot.uboBuf.contents().load(fromByteOffset: shapeAt, as: SIMD4<Float>.self).w
                let k = JellyLook.kind(flesh: flesh, bellyMode: bm, speciesID: slot.palette?.jellySpecies ?? -1)
                // bath (dirt / soot / suds / wet / sparkle) and jersey bodies get the opaque jelly finish inside their own shaders (see-through is not available there)
                return k == 2 && (usesBathShader(slot) || slot.jersey != nil) ? 1 : k
            }
            for bi in order {                            // each Jelly: its own vertex stream, colours / mouth and bath look
                let slot = slots[bi]
                let jk = jellyKind(slot)
                if jk == 2 && !bodyProbe.contains(.skipBody) { jellyLater.append(bi); continue }
                e.setVertexBuffer(slot.uboBuf, offset: 0, index: 0)
                e.setFragmentBuffer(slot.uboBuf, offset: 0, index: 0)
                e.setVertexBuffer(slot.dynBuf, offset: 0, index: 1)
                e.setVertexBuffer(slot.staticBuf, offset: 0, index: 2)
                if usesBathShader(slot) {
                    e.setRenderPipelineState(bathPipeline(slot, jelly: jk > 0))
                    e.setFragmentBuffer(slot.bathParamsBuf, offset: 0, index: 3)
                } else if let team = slot.jersey, let jp = jerseyPipeline(jelly: jk > 0), let flags = eggFlags() {
                    e.setRenderPipelineState(jp)
                    e.setVertexBuffer(flags, offset: 0, index: 3)
                    var par = Self.jerseyParams(team)
                    e.setFragmentBytes(&par, length: MemoryLayout.size(ofValue: par), index: 1)
                    jerseyDraws += 1
                } else {
                    // shape.w (BlueBelly.mode) says whether the belly / Teddy blocks can run at all for this body
                    let bellyMode = slot.uboBuf.contents().load(fromByteOffset: shapeAt, as: SIMD4<Float>.self).w
                    var sp = (tierNow > 0 || matteSpec || gfxOpt.fibreMode > 0) ? fastMattePipeline(tier: tierNow, belly: bellyMode > 0.5 || matteForceAllBlocks, teddy: bellyMode >= 39.5 || matteForceAllBlocks) : nil
                    if jk == 1, sp != nil, let jp = jellyLookPipeline(tier: tierNow, belly: bellyMode > 0.5 || matteForceAllBlocks, teddy: bellyMode >= 39.5 || matteForceAllBlocks, blended: false) { sp = jp }
                    if sp != nil { e.setFragmentTexture(fibreNoiseTexture(), index: 0) }
                    e.setRenderPipelineState(sp ?? pMatte)
                }
                slot.legBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 6) }          // (the body shaders' fragment buffer 6: zeros = the join shaded as before)
                slot.waveBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 8) }          // (the fast body shader's arm blend: zeros = off)
                JellyLook.params(forFlesh: jk > 0 ? slot.uboBuf.contents().load(fromByteOffset: fleshOff, as: SIMD4<Float>.self) : nil, speciesID: slot.palette?.jellySpecies ?? -1).withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 7) }          // (fragment buffer 7: the lab jelly look, zeros = off)
                if !bodyProbe.contains(.skipBody) {
                    // Panda (BlueBelly mode 51): the egg is drawn as is (the shader paints the eye patches, band, arms, feet); everything after it in the body index range
                    // (the walking arm capsules, the foot beans, the ears + pom) is drawn again as the same shader's all-charcoal mode 52. Teddy's / every other body: one draw, as before.
                    let pandaBody = slot.uboBuf.contents().load(fromByteOffset: shapeAt, as: SIMD4<Float>.self).w
                    // Tiger (BlueBelly mode 61) and Berry (mode 71) are split the same way: the egg carries the painted marks (TigerMarks.h / BerryMarks.h) and the pieces after it
                    // are drawn again as mode 62 / 72 = the plain body colour, so no stripe or seed lands on a walking arm or a foot. Panda's two draws are the numbers they were (51, 52).
                    var eggMode: Float? = nil
                    if pandaBody > 50.5 && pandaBody < 51.5 { eggMode = 51 } else if pandaBody > 60.5 && pandaBody < 61.5 { eggMode = 61 } else if pandaBody > 70.5 && pandaBody < 71.5 { eggMode = 71 }
                    if let egg = eggMode, let cap = m.armCapsule, cap.indexFirst > m.body.first {
                        var ub = slot.uboBuf.contents().load(as: MelonUniforms.self)
                        ub.shape.w = egg
                        e.setFragmentBytes(&ub, length: MemoryLayout<MelonUniforms>.size, index: 0)
                        e.drawIndexedPrimitives(type: tri, indexCount: cap.indexFirst - m.body.first, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
                        ub.shape.w = egg + 1
                        e.setFragmentBytes(&ub, length: MemoryLayout<MelonUniforms>.size, index: 0)
                        e.drawIndexedPrimitives(type: tri, indexCount: m.body.first + m.body.count - cap.indexFirst, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: cap.indexFirst * 4)
                        e.setFragmentBuffer(slot.uboBuf, offset: 0, index: 0)
                    } else {
                        e.drawIndexedPrimitives(type: tri, indexCount: m.body.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
                    }
                }
                if m.seeds.count > 0 && !bodyProbe.contains(.skipEyes) {
                    e.setRenderPipelineState(pEyes)
                    e.drawIndexedPrimitives(type: tri, indexCount: m.seeds.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.seeds.first * 4)
                }
            }
            if !jellyLater.isEmpty {          // JellyLook: see-through bodies, far to near: depth pre-pass, then the blended colour over what is behind, then the eyes
                if pJellyDepth == nil { pJellyDepth = MelonPipelines.shared(device: device, key: "jellyDepth") { JellyLook.makeDepthOnly(device: device, library: library, vd: meshVD) } }
                if dsJellyLessEqual == nil { dsJellyLessEqual = JellyLook.makeLessEqualNoWrite(device: device) }
                let far = jellyLater.sorted { a, b in
                    let ba = bobBounds(a), bb = bobBounds(b)
                    return simd_length((ba.lo + ba.hi) * 0.5 - camPos3) > simd_length((bb.lo + bb.hi) * 0.5 - camPos3)
                }
                for bi in far {
                    let slot = slots[bi]
                    e.setVertexBuffer(slot.uboBuf, offset: 0, index: 0)
                    e.setFragmentBuffer(slot.uboBuf, offset: 0, index: 0)
                    e.setVertexBuffer(slot.dynBuf, offset: 0, index: 1)
                    e.setVertexBuffer(slot.staticBuf, offset: 0, index: 2)
                    let bellyMode = slot.uboBuf.contents().load(fromByteOffset: shapeAt, as: SIMD4<Float>.self).w
                    if let dp = pJellyDepth, let jp = jellyLookPipeline(tier: tierNow, belly: bellyMode > 0.5 || matteForceAllBlocks, teddy: bellyMode >= 39.5 || matteForceAllBlocks, blended: true), let dsLE = dsJellyLessEqual {
                        e.setDepthStencilState(dsLessWrite)
                        e.setRenderPipelineState(dp)
                        e.drawIndexedPrimitives(type: tri, indexCount: m.body.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
                        e.setDepthStencilState(dsLE)
                        e.setRenderPipelineState(jp)
                        e.setFragmentTexture(fibreNoiseTexture(), index: 0)
                        slot.legBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 6) }
                        slot.waveBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 8) }
                        JellyLook.params(forFlesh: slot.uboBuf.contents().load(fromByteOffset: fleshOff, as: SIMD4<Float>.self), speciesID: slot.palette?.jellySpecies ?? -1).withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 7) }
                        e.setDepthBias(-8, slopeScale: -1, clamp: 0)          // pull the colour draw a hair toward the camera: it must pass against its own pre-pass depth (no speckle)
                        e.drawIndexedPrimitives(type: tri, indexCount: m.body.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
                        e.setDepthBias(0, slopeScale: 0, clamp: 0)
                        e.setDepthStencilState(dsLessWrite)
                    }
                    if m.seeds.count > 0 && !bodyProbe.contains(.skipEyes) {
                        e.setRenderPipelineState(pEyes)
                        e.drawIndexedPrimitives(type: tri, indexCount: m.seeds.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.seeds.first * 4)
                    }
                }
            }
            // translucent room pieces (dining puffs, contact shadows) blend over Bob; sets its own state (not part of the body path)
            if !bodyProbe.contains(.skipBlended) && !debugSkip.contains("blended") {
                room.encodeBlended(e, viewProj: uniforms.viewProj, camPos: SIMD3(uniforms.camPos.x, uniforms.camPos.y, uniforms.camPos.z), lightViewProj: uniforms.lightVP,
                                   shadowTex: shadowTex, topViewProj: uniforms.topVP, heightTex: topTex)
            }
            e.endEncoding()
            split(&cmd, "bob")
            encodePostOrUpscale(cmd, target: target, hdrTex: hdrTex)
            return true
        }

        guard let sceneTex, let backTex, let backDepth, let msHdr else { return false }      // studio targets (never made for the game path)
        // scene: floor + seeds + bubbles (MSAA, resolved to sceneTex)
        do {
            let rp = MTLRenderPassDescriptor()
            let ca = rp.colorAttachments[0]!
            ca.texture = msScene; ca.resolveTexture = sceneTex
            ca.loadAction = .clear; ca.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1000)
            ca.storeAction = .multisampleResolve
            rp.depthAttachment.texture = msDepth
            rp.depthAttachment.loadAction = .clear; rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .store
            guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
            e.label = "scene"
            e.setFrontFacing(.counterClockwise)
            e.setVertexBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentTexture(shadowTex, index: 0)
            e.setFragmentTexture(topTex, index: 1)
            e.setRenderPipelineState(pBackground)
            e.setDepthStencilState(dsAlwaysNoWrite)
            e.setCullMode(.none)
            e.drawPrimitives(type: tri, vertexStart: 0, vertexCount: 3)
            e.setRenderPipelineState(pProps)
            e.setDepthStencilState(dsLessWrite)
            e.setCullMode(.back)
            e.setVertexBuffer(dynBuf, offset: 0, index: 1)
            e.setVertexBuffer(staticBuf, offset: 0, index: 2)
            if m.seeds.count > 0 && !useMatte { e.drawIndexedPrimitives(type: tri, indexCount: m.seeds.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.seeds.first * 4) }
            if m.bubbles.count > 0 { e.drawIndexedPrimitives(type: tri, indexCount: m.bubbles.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.bubbles.first * 4) }
            e.endEncoding()
        }

        // farthest back-face depth
        do {
            let rp = MTLRenderPassDescriptor()
            let ca = rp.colorAttachments[0]!
            ca.texture = backTex; ca.loadAction = .clear; ca.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            ca.storeAction = .store
            rp.depthAttachment.texture = backDepth
            rp.depthAttachment.loadAction = .clear; rp.depthAttachment.clearDepth = 0
            rp.depthAttachment.storeAction = .dontCare
            guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
            e.label = "back faces"
            e.setRenderPipelineState(pBack)
            e.setDepthStencilState(dsGreaterWrite)
            e.setFrontFacing(.counterClockwise)
            e.setCullMode(.front)
            e.setVertexBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentBuffer(uboBuf, offset: 0, index: 0)
            e.setVertexBuffer(dynBuf, offset: 0, index: 1)
            e.drawIndexedPrimitives(type: tri, indexCount: m.body.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
            e.endEncoding()
        }

        // jelly (+ optional mesh overlay), depth loaded from the scene pass
        do {
            let rp = MTLRenderPassDescriptor()
            let ca = rp.colorAttachments[0]!
            ca.texture = msHdr; ca.resolveTexture = hdrTex
            ca.loadAction = .clear; ca.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            ca.storeAction = .multisampleResolve
            rp.depthAttachment.texture = msDepth
            rp.depthAttachment.loadAction = .load
            rp.depthAttachment.storeAction = .dontCare
            guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return false }
            e.label = "jelly"
            e.setFrontFacing(.counterClockwise)
            e.setVertexBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentTexture(sceneTex, index: 0)
            e.setFragmentTexture(backTex, index: 1)
            e.setRenderPipelineState(pCopy)
            e.setDepthStencilState(dsAlwaysNoWrite)
            e.setCullMode(.none)
            e.drawPrimitives(type: tri, vertexStart: 0, vertexCount: 3)
            e.setRenderPipelineState(useMatte ? pMatte : pJelly)
            slots[0].legBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 6) }
            slots[0].waveBlend.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 8) }
            JellyLook.params(forFlesh: nil).withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 7) }          // (studio path: the lab jelly look stays off)
            e.setDepthStencilState(dsLessWrite)
            e.setCullMode(.back)
            e.setVertexBuffer(dynBuf, offset: 0, index: 1)
            e.setVertexBuffer(staticBuf, offset: 0, index: 2)
            e.drawIndexedPrimitives(type: tri, indexCount: m.body.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.body.first * 4)
            if useMatte && m.seeds.count > 0 {
                e.setRenderPipelineState(pEyes)
                e.drawIndexedPrimitives(type: tri, indexCount: m.seeds.count, indexType: .uint32, indexBuffer: indexBuf, indexBufferOffset: m.seeds.first * 4)
            }
            if showMesh && lineCount > 0 {
                e.setRenderPipelineState(pLines)
                e.setDepthStencilState(dsAlwaysNoWrite)
                e.setCullMode(.none)
                e.setVertexBuffer(particleBuf, offset: 0, index: 1)
                e.drawIndexedPrimitives(type: .line, indexCount: lineCount, indexType: .uint32, indexBuffer: lineIdxBuf, indexBufferOffset: 0)
            }
            e.endEncoding()
        }

        encodePostOrUpscale(cmd, target: target, hdrTex: hdrTex)
        return true
    }

    /// MetalFX notes (audited against the current Apple docs): classic `MTLFXSpatialScaler` in a classic command buffer on purpose; the Metal 4
    /// variant (`MTL4FXSpatialScaler`, iOS 26+) is optional and not needed yet. The temporal scaler and frame interpolation (iOS 26+) need motion
    /// vectors / depth history that this renderer does not produce (no TAA), so they are not used. The spatial scaler runs AFTER the tone map
    /// (`.perceptual`, display-encoded [0,1] input, single-sample), and the SwiftUI HUD is composited after it. Render + target keep one aspect ratio
    /// (the RenderScaler scales both axes together); no mipmapped textures are sampled at render resolution, so no mip bias applies.
    /// Post (tone map) straight into `target`, or - with MetalFX on and a bigger target - into a render-size texture that is upscaled and presented.
    private func encodePostOrUpscale(_ cmd: MTLCommandBuffer, target: MTLTexture, hdrTex: MTLTexture) {
        guard metalFXEnabled, !cutout, GfxUpscaler.compiledIn, target.width > width || target.height > height else {
            encodePost(cmd, target: target, hdrTex: hdrTex); return
        }
        if upscaler == nil || upscaler!.inW != width || upscaler!.inH != height || upscaler!.outW != target.width || upscaler!.outH != target.height {
            let key = "\(width)x\(height)>\(target.width)x\(target.height)@\(target.pixelFormat.rawValue)"
            if let hit = upscalerCache[key] {
                upscaler = hit
            } else {
                if upscalerCache.count >= 6 { upscalerCache.removeAll() }
                upscaler = GfxUpscaler.make(device: device, format: target.pixelFormat, inW: width, inH: height, outW: target.width, outH: target.height)
                upscaler.map { upscalerCache[key] = $0 }
                targetRebuilds += 1
            }
        }
        guard let up = upscaler else { encodePost(cmd, target: target, hdrTex: hdrTex); return }
        encodePost(cmd, target: up.input, hdrTex: hdrTex)
        up.encode(cmd)
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target; rp.colorAttachments[0].loadAction = .dontCare; rp.colorAttachments[0].storeAction = .store
        instrument(rp, "metalfxpresent")
        guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return }
        e.label = "metalfx present"
        e.setRenderPipelineState(pPresent)
        e.setFragmentTexture(up.output, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        upscaledFrames += 1
    }

    private func encodePost(_ cmd: MTLCommandBuffer, target: MTLTexture, hdrTex: MTLTexture) {
        if debugSkip.contains("post") { return }
        // tone map
        do {
            let rp = MTLRenderPassDescriptor()
            let ca = rp.colorAttachments[0]!
            ca.texture = target; ca.loadAction = .dontCare      // the full-screen triangle writes every pixel (cut-out included: it returns 0 where nothing was drawn)
            ca.storeAction = .store
            instrument(rp, "post")
            guard let e = cmd.makeRenderCommandEncoder(descriptor: rp) else { return }
            e.label = "post"
            e.setRenderPipelineState(pPost)
            e.setFragmentBuffer(uboBuf, offset: 0, index: 0)
            e.setFragmentTexture(hdrTex, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
    }
}

/// Per-window frame context for the PerfMeter line: how GPU time splits by room-cache action, camera moving / still and focus.
nonisolated final class FrameContextStats: @unchecked Sendable {
    struct Frame { var action: String; var moving: Bool; var shadedShare: Double; var footprint: Double; var focus: Bool; var note: String }
    private let lock = NSLock()
    private var byAction: [String: (n: Int, gpu: Double)] = [:]
    private var moving = (n: 0, gpu: 0.0), still = (n: 0, gpu: 0.0), focus = (n: 0, gpu: 0.0)
    private var shaded = 0.0, foot = 0.0, frames = 0
    private var notes: [String: Int] = [:]
    func add(_ f: Frame, gpu t: Double) {
        lock.lock(); defer { lock.unlock() }
        let g = t * 1000
        let a = byAction[f.action] ?? (0, 0); byAction[f.action] = (a.n + 1, a.gpu + g)
        if f.moving { moving = (moving.n + 1, moving.gpu + g) } else { still = (still.n + 1, still.gpu + g) }
        if f.focus { focus = (focus.n + 1, focus.gpu + g) }
        shaded += f.shadedShare; foot += f.footprint; frames += 1
        if !f.note.isEmpty { notes[f.note, default: 0] += 1 }
    }
    func take() -> String {
        lock.lock(); defer { lock.unlock() }
        guard frames > 0 else { return "" }
        let n = Double(frames)
        func m(_ x: (n: Int, gpu: Double)) -> String { x.n > 0 ? String(format: "%d%% %.1fms", Int((Double(x.n) / n * 100).rounded()), x.gpu / Double(x.n)) : "0%" }
        let acts = byAction.keys.sorted().map { "\($0) " + m(byAction[$0]!) }.joined(separator: ", ")
        var s = String(format: "ctx: cache[%@] camMoving %@ still %@ roomPxShaded %.0f%% footprint %.0f%% focus %@", acts, m(moving), m(still), shaded / n * 100, foot / n * 100, m(focus))
        if !notes.isEmpty { s += " notes[" + notes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "]" }
        byAction = [:]; moving = (0, 0); still = (0, 0); focus = (0, 0); shaded = 0; foot = 0; frames = 0; notes = [:]
        return s
    }
}

/// GPU timestamp ticks -> seconds, calibrated against the CPU clock (MTLDevice.sampleTimestamps) since the sample buffer was made.
nonisolated final class GPUTickClock: @unchecked Sendable {
    private let lock = NSLock()
    private var cpu0: MTLTimestamp = 0, gpu0: MTLTimestamp = 0
    private var scale = 1e-9
    func start(_ d: MTLDevice) { lock.lock(); let t = d.sampleTimestamps(); cpu0 = t.cpu; gpu0 = t.gpu; lock.unlock() }
    func secondsPerTick(_ d: MTLDevice) -> Double {
        lock.lock(); defer { lock.unlock() }
        let t = d.sampleTimestamps(); let c = t.cpu, g = t.gpu
        if g > gpu0 + 50_000_000, c > cpu0 { scale = Double(c - cpu0) * 1e-9 / Double(g - gpu0) }
        return scale
    }
}

/// Sums the GPU time of one frame's command buffers when the frame is split into passes (-PerfPasses 1).
nonisolated final class FrameTimeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0.0
    func add(_ t: Double) -> Double { lock.lock(); defer { lock.unlock() }; total += t; return total }
}

/// Per-pass GPU time (ms) since the last read, keyed by pass label.
nonisolated final class PassTimeAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var sums: [String: (Double, Int)] = [:]
    private var slow: [String] = []
    /// Context of a frame whose GPU time passed 24 ms (cache action, footprint, size, visible Jellies, bath).
    func addSlow(_ c: String) { lock.lock(); if slow.count < 6 { slow.append(c) }; slowCount += 1; lock.unlock() }
    private var slowCount = 0
    func add(_ label: String, _ seconds: Double) {
        lock.lock(); let s = sums[label] ?? (0, 0); sums[label] = (s.0 + seconds, s.1 + 1); lock.unlock()
    }
    func takeDescription() -> String {
        lock.lock(); defer { lock.unlock() }
        let order = ["shadow", "height", "roomcache", "room", "bob", "post"]
        let known = order + sums.keys.filter { !order.contains($0) }.sorted()
        let out = known.compactMap { k in sums[k].map { String(format: "%@ %.2f", k, $0.0 / Double(max($0.1, 1)) * 1000) } }
        sums = [:]
        var line = out.joined(separator: ", ")
        if slowCount > 0 { line += " | slow(>24ms) x\(slowCount): " + slow.joined(separator: "; ") }
        slow = []; slowCount = 0
        return line
    }
}

/// Thread-safe sum of GPU frame times (written from the Metal completion handler, read on the main thread).
nonisolated final class GPUTimeAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0.0
    private var count = 0
    func add(_ seconds: Double) {
        guard seconds > 0 else { return }
        lock.lock(); total += seconds; count += 1; lastSeconds = seconds; lock.unlock()
    }
    private var lastSeconds = 0.0
    /// Most recent completed frame's GPU time in ms (0 until one completes).
    var lastMs: Double { lock.lock(); defer { lock.unlock() }; return lastSeconds * 1000 }
    func take() -> (avgMs: Double, frames: Int) {
        lock.lock(); defer { lock.unlock() }
        let r = count > 0 ? (total / Double(count) * 1000, count) : (0, 0)
        total = 0; count = 0
        return r
    }
}
