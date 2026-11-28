import CryptoKit
import Foundation
import Testing
import AetherLibavcodec
import AetherLibavformat
import AetherLibavutil

/// DTS dialogue normalisation and dynamic range control in the `dca` decoder (build.sh
/// `patch_ffmpeg_dca_dialnorm_drc`, patches/dca-dialnorm-drc.patch).
///
/// The fixture is a 0.1 s 1 kHz stereo tone at -6 dBFS, ten 512-sample core frames, made by FFmpeg's
/// own DTS encoder (FFmpeg 9.0.2: `ffmpeg -f lavfi -i sine=frequency=1000:sample_rate=48000:duration=0.1
/// -af volume=-6dB -ac 2 -c:a dca -strict -2 -b:a 384k tone.dts`). The encoder writes VERNUM 7,
/// DIALNORM 0, no DRC and no header CRC; each test rewrites the header bits it needs, appends a Rev2AUX
/// chunk with its CRC, or inserts a RANGE code into the subframe header. Expected samples are computed
/// from the decode of the untouched fixture with the decoder's own arithmetic, so every sample is
/// checked, not only the level. The fixed-point core runs with `AV_CODEC_FLAG_BITEXACT`, the float core
/// without it. XLL streams are checked on FATE samples when `FATE_SAMPLES` names a checkout of the FATE
/// suite (`rsync -aL rsync://fate-suite.ffmpeg.org/fate-suite/dts/ "$FATE_SAMPLES/dts/"`); no sample is
/// committed here.
struct DTSDialnormDRCTests {

    // MARK: Fixture

    static let tone: [UInt8] = Array(Data(base64Encoded: """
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
DQEB8BAfAQHwEB8BAfArB8Cv//w=
""", options: .ignoreUnknownCharacters)!)

    /// The SHA-256 of the fixed-point decode of the untouched fixture (interleaved little-endian
    /// Int32), taken from the decoder before this patch.
    static let unpatchedFixedDecode = "b6898f18b4b88417efd5bb61ecdd4f796856806580d48a873f7f8110f287f06d"

    /// Bit offset of each frame's RANGE slot, after the scale factors of its one subframe.
    static let rangeSlot = [1138, 1110, 1106, 1106, 1110, 1106, 1106, 1110, 1106, 1134]

    static func frames(_ data: [UInt8]) -> [[UInt8]] {
        var out: [[UInt8]] = [], pos = 0
        while pos + 8 <= data.count {
            let size = bits(data, pos * 8 + 46, 14) + 1
            out.append(Array(data[pos..<min(pos + size, data.count)]))
            pos += size
        }
        return out
    }

    static func bits(_ b: [UInt8], _ pos: Int, _ n: Int) -> Int {
        (0..<n).reduce(0) { v, i in v << 1 | Int(b[(pos + i) >> 3] >> (7 - UInt8((pos + i) & 7)) & 1) }
    }

    static func setBits(_ b: inout [UInt8], _ pos: Int, _ n: Int, _ v: Int) {
        for i in 0..<n {
            let bit = UInt8(v >> (n - 1 - i) & 1), p = pos + i, shift = 7 - UInt8(p & 7)
            b[p >> 3] = b[p >> 3] & ~(1 << shift) | bit << shift
        }
    }

    static func setFrameSize(_ f: inout [UInt8]) { setBits(&f, 46, 14, f.count - 1) }

    /// VERNUM and DIALNORM of the core header (no header CRC in these frames).
    static func setDialnorm(_ f: inout [UInt8], vernum: Int, code: Int) {
        setBits(&f, 89, 4, vernum)
        setBits(&f, 100, 4, code)
    }

    /// Sets DYNF and inserts the 8-bit RANGE code into the frame's subframe header.
    static func insertRange(_ f: inout [UInt8], frame index: Int, code: Int) {
        var bitArray = (0..<f.count * 8).map { bits(f, $0, 1) }
        bitArray[76] = 1
        bitArray.insert(contentsOf: (0..<8).map { code >> (7 - $0) & 1 }, at: rangeSlot[index])
        var out = [UInt8](repeating: 0, count: (bitArray.count + 7) / 8)
        for (i, bit) in bitArray.enumerated() where bit == 1 { out[i >> 3] |= 1 << (7 - UInt8(i & 7)) }
        f = out
        setFrameSize(&f)
    }

    static func crc16(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 { crc = crc & 0x8000 != 0 ? crc << 1 ^ 0x1021 : crc << 1 }
        }
        return crc
    }

    /// Appends a Rev2AUX chunk, DWORD aligned from the start of the core frame, with its CRC.
    static func appendRev2AUX(_ f: inout [UInt8], esIndex: Int? = nil, drc: [Int]? = nil, drcVersion: Int = 1,
                              dialnorm: Int? = nil, corruptCRC: Bool = false) {
        var w: [Int] = []
        func put(_ n: Int, _ v: Int) { w += (0..<n).map { v >> (n - 1 - $0) & 1 } }
        put(7, 0)
        put(1, esIndex == nil ? 0 : 1)
        if let esIndex { put(8, esIndex) }
        let broadcast = drc != nil || dialnorm != nil
        if broadcast {
            put(1, 1)
            put(1, drc == nil ? 0 : 1)
            put(1, dialnorm == nil ? 0 : 1)
            if drc != nil { put(4, drcVersion) }
            w += [Int](repeating: 0, count: (8 - w.count % 8) % 8)
            for code in drc ?? [] { put(8, code) }
            if let dialnorm { put(5, dialnorm) }
        }
        w += [Int](repeating: 0, count: (8 - w.count % 8) % 8)
        let size = w.count / 8 + 2
        for i in 0..<7 { w[i] = (size - 1) >> (6 - i) & 1 }
        var body = (0..<w.count / 8).map { byte in UInt8((0..<8).reduce(0) { $0 << 1 | w[byte * 8 + $1] }) }
        let crc = crc16(body[...]) ^ (corruptCRC ? 1 : 0)
        body += [UInt8(crc >> 8), UInt8(crc & 0xFF)]
        f += [UInt8](repeating: 0, count: (4 - f.count % 4) % 4)
        f += [0x70, 0x04, 0xC0, 0x70] + body
        setFrameSize(&f)
    }

    static func edited(_ edit: (Int, inout [UInt8]) -> Void) -> [[UInt8]] {
        frames(tone).enumerated().map { i, frame in
            var f = frame
            edit(i, &f)
            return f
        }
    }

    // MARK: Decode

    struct Decoded {
        var fixed: [[[Int32]]] = []    // frame, channel, sample
        var float: [[[Float]]] = []
        var dialnormDB: [Int64] = []
        var drcPresent: [Int64] = []
    }

    static func decode(_ packets: [[UInt8]], bitexact: Bool, options: [String: String] = [:]) throws -> Decoded {
        let codec = try #require(avcodec_find_decoder(AV_CODEC_ID_DTS))
        var context = avcodec_alloc_context3(codec)
        defer { avcodec_free_context(&context) }
        let c = try #require(context)
        if bitexact { c.pointee.flags |= AV_CODEC_FLAG_BITEXACT }
        var dict: OpaquePointer?
        for (key, value) in options { av_dict_set(&dict, key, value, 0) }
        defer { av_dict_free(&dict) }
        try #require(avcodec_open2(c, codec, &dict) == 0)
        try #require(av_dict_count(dict) == 0, "the decoder took every option")
        var packet = av_packet_alloc(), frame = av_frame_alloc()
        defer { av_packet_free(&packet); av_frame_free(&frame) }
        var out = Decoded()
        for bytes in packets {
            try #require(av_new_packet(packet, Int32(bytes.count)) == 0)
            packet!.pointee.data.update(from: bytes, count: bytes.count)
            try #require(avcodec_send_packet(c, packet) == 0)
            av_packet_unref(packet)
            while avcodec_receive_frame(c, frame) == 0 {
                try collect(frame!, context: c, into: &out)
            }
        }
        return out
    }

    static func collect(_ frame: UnsafeMutablePointer<AVFrame>, context: UnsafeMutablePointer<AVCodecContext>,
                        into out: inout Decoded) throws {
        let count = Int(frame.pointee.nb_samples), channels = Int(frame.pointee.ch_layout.nb_channels)
        switch frame.pointee.format {
        case AV_SAMPLE_FMT_S32P.rawValue:
            out.fixed.append((0..<channels).map { ch in
                Array(UnsafeBufferPointer(start: UnsafeRawPointer(frame.pointee.extended_data[ch]!)
                    .assumingMemoryBound(to: Int32.self), count: count))
            })
        case AV_SAMPLE_FMT_FLTP.rawValue:
            out.float.append((0..<channels).map { ch in
                Array(UnsafeBufferPointer(start: UnsafeRawPointer(frame.pointee.extended_data[ch]!)
                    .assumingMemoryBound(to: Float.self), count: count))
            })
        default:
            Issue.record("unexpected sample format \(frame.pointee.format)")
        }
        var dialnorm: Int64 = 1, drc: Int64 = -1
        #expect(av_opt_get_int(context.pointee.priv_data, "dialnorm_db", 0, &dialnorm) >= 0)
        #expect(av_opt_get_int(context.pointee.priv_data, "drc_present", 0, &drc) >= 0)
        out.dialnormDB.append(dialnorm)
        out.drcPresent.append(drc)
    }

    // MARK: Expected arithmetic, as the decoder does it

    static let q15: [Int64] = [
        32768, 29205, 26029, 23198, 20675, 18427, 16423, 14637,
        13045, 11627, 10362, 9235, 8231, 7336, 6538, 5827,
        5193, 4629, 4125, 3677, 3277, 2920, 2603, 2320,
        2068, 1843, 1642, 1464, 1305, 1163, 1036, 924,
    ]

    static func drcGain23(code: Int, scale: Float) -> Int64 {
        let db = (Double(code) * 0.25 - 31.75) * Double(scale) / 20.0
        return Int64((exp2(3.32192809488736234787 * db) * Double(1 << 23)).rounded(.toNearestOrEven))
    }

    static func drcLinear(code: Int, scale: Float) -> Double {
        exp2(3.32192809488736234787 * ((Double(code) * 0.25 - 31.75) * Double(scale) / 20.0))
    }

    static func scaled(_ x: Int32, dng: Int64, gain23: Int64 = 1 << 23) -> Int32 {
        let g = (dng * gain23 + (1 << 14)) >> 15
        let v = (Int64(x >> 8) * g + (1 << 22)) >> 23
        return Int32(min(max(v, -(1 << 23)), (1 << 23) - 1)) << 8
    }

    static func ramp(_ prev: Int64, _ next: Int64, _ n: Int, _ count: Int) -> Int64 {
        let num = (next - prev) * Int64(n) + Int64(count / 2)
        var q = num / Int64(count)
        if num % Int64(count) < 0 { q -= 1 }
        return prev + q
    }

    static func levelDB(_ a: [[[Int32]]], _ b: [[[Int32]]], frames range: Range<Int>) -> Double {
        func power(_ x: [[[Int32]]]) -> Double {
            x[range].flatMap { $0.flatMap { $0 } }.reduce(0.0) { $0 + Double($1) * Double($1) }
        }
        return 10 * log10(power(b) / power(a))
    }

    /// Samples that differ between two decodes, or Int.max when their shapes differ.
    static func differing<T: Equatable>(_ a: [[[T]]], _ b: [[[T]]]) -> Int {
        guard a.count == b.count, zip(a, b).allSatisfy({ $0.count == $1.count && zip($0, $1).allSatisfy { $0.count == $1.count } })
        else { return .max }
        return zip(a, b).reduce(0) { sum, frames in
            sum + zip(frames.0, frames.1).reduce(0) { $0 + zip($1.0, $1.1).filter { $0 != $1 }.count }
        }
    }

    static func sha256(_ d: Decoded) -> String {
        var bytes: [UInt8] = []
        for frame in d.fixed {
            for n in 0..<frame[0].count {
                for ch in frame.indices { withUnsafeBytes(of: frame[ch][n].littleEndian) { bytes += $0 } }
            }
        }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Options

    @Test("dialnorm is on, drc_scale 0, and dialnorm_db and drc_present are exported read-only")
    func options() throws {
        let codec = try #require(avcodec_find_decoder(AV_CODEC_ID_DTS))
        var context = avcodec_alloc_context3(codec)
        defer { avcodec_free_context(&context) }
        try #require(avcodec_open2(context, codec, nil) == 0)
        let priv = context!.pointee.priv_data
        var value: Int64 = -1
        var scale: Double = -1
        #expect(av_opt_get_int(priv, "dialnorm", 0, &value) >= 0 && value == 1)
        #expect(av_opt_get_double(priv, "drc_scale", 0, &scale) >= 0 && scale == 0)
        #expect(av_opt_get_int(priv, "dialnorm_db", 0, &value) >= 0 && value == 0)
        #expect(av_opt_get_int(priv, "drc_present", 0, &value) >= 0 && value == 0)
        #expect(av_opt_set_int(priv, "dialnorm_db", -5, 0) < 0, "read-only")
        #expect(av_opt_set_int(priv, "drc_present", 1, 0) < 0, "read-only")
    }

    // MARK: Bit identity

    @Test("a 0 dB gain leaves the fixed-point decode as it was before the patch, and dialnorm=0 ignores the field")
    func zeroGainIsUntouched() throws {
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        #expect(Self.sha256(plain) == Self.unpatchedFixedDecode)
        #expect(plain.dialnormDB.allSatisfy { $0 == 0 } && plain.drcPresent.allSatisfy { $0 == 0 })

        let otherRevision = try Self.decode(Self.edited { _, f in Self.setDialnorm(&f, vernum: 5, code: 9) }, bitexact: true)
        #expect(Self.differing(otherRevision.fixed, plain.fixed) == 0, "VERNUM 5 carries no dialnorm")
        #expect(otherRevision.dialnormDB.allSatisfy { $0 == 0 })

        let ignored = try Self.decode(Self.edited { _, f in Self.setDialnorm(&f, vernum: 7, code: 12) },
                                      bitexact: true, options: ["dialnorm": "0", "drc_scale": "0"])
        #expect(Self.differing(ignored.fixed, plain.fixed) == 0)
        #expect(ignored.dialnormDB.allSatisfy { $0 == -12 }, "exported whether applied or not")

        let floatPlain = try Self.decode(Self.frames(Self.tone), bitexact: false)
        let floatIgnored = try Self.decode(Self.edited { _, f in Self.setDialnorm(&f, vernum: 6, code: 3) },
                                           bitexact: false, options: ["dialnorm": "0"])
        #expect(!floatPlain.float.isEmpty && Self.differing(floatIgnored.float, floatPlain.float) == 0)
    }

    // MARK: Dialogue normalisation

    @Test("the core header's DIALNORM attenuates every sample by its gain",
          arguments: [(7, 12, -12), (6, 3, -19), (7, 1, -1), (6, 15, -31)])
    func coreDialnorm(vernum: Int, code: Int, dng: Int) throws {
        let packets = Self.edited { _, f in Self.setDialnorm(&f, vernum: vernum, code: code) }
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        let fixed = try Self.decode(packets, bitexact: true)
        let g = Self.q15[-dng]
        #expect(Self.differing(fixed.fixed, plain.fixed.map { $0.map { $0.map { Self.scaled($0, dng: g) } } }) == 0)
        #expect(fixed.dialnormDB.allSatisfy { $0 == Int64(dng) })
        #expect(abs(Self.levelDB(plain.fixed, fixed.fixed, frames: 1..<10) - Double(dng)) < 0.01)

        let floatPlain = try Self.decode(Self.frames(Self.tone), bitexact: false)
        let float = try Self.decode(packets, bitexact: false)
        let f = Float(Double(g) * (1.0 / 32768.0) * 1.0)
        #expect(Self.differing(float.float, floatPlain.float.map { $0.map { $0.map { $0 * f } } }) == 0)
    }

    @Test("DIALNORM_rev2aux takes priority over the core header's DIALNORM")
    func rev2auxDialnorm() throws {
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        let both = try Self.decode(Self.edited { _, f in
            Self.setDialnorm(&f, vernum: 7, code: 5)
            Self.appendRev2AUX(&f, dialnorm: 12)
        }, bitexact: true)
        #expect(both.dialnormDB.allSatisfy { $0 == -12 })
        #expect(Self.differing(both.fixed, plain.fixed.map { $0.map { $0.map { Self.scaled($0, dng: Self.q15[12]) } } }) == 0)

        // A chunk whose CRC fails is not a chunk: the core header's value applies
        let badCRC = try Self.decode(Self.edited { _, f in
            Self.setDialnorm(&f, vernum: 7, code: 5)
            Self.appendRev2AUX(&f, dialnorm: 12, corruptCRC: true)
        }, bitexact: true)
        #expect(badCRC.dialnormDB.allSatisfy { $0 == -5 })

        // A 4-byte chunk (ES downmix index only, as on Blu-ray 7.1 cores) carries no broadcast metadata
        let esOnly = try Self.decode(Self.edited { _, f in Self.appendRev2AUX(&f, esIndex: 216) },
                                     bitexact: true, options: ["drc_scale": "1"])
        #expect(Self.differing(esOnly.fixed, plain.fixed) == 0)
        #expect(esOnly.dialnormDB.allSatisfy { $0 == 0 } && esOnly.drcPresent.allSatisfy { $0 == 0 })
    }

    @Test("a new gain is interpolated over the frame that carries it, from the previous frame's")
    func transition() throws {
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        let stepped = try Self.decode(Self.edited { i, f in Self.setDialnorm(&f, vernum: 7, code: i >= 5 ? 12 : 0) },
                                      bitexact: true)
        let to = Self.q15[12]
        for i in 0..<10 {
            let expected = plain.fixed[i].map { channel in
                channel.enumerated().map { n, x in
                    Self.scaled(x, dng: i < 5 ? 1 << 15 : i == 5 ? Self.ramp(1 << 15, to, n, channel.count) : to)
                }
            }
            #expect(Self.differing([stepped.fixed[i]], [expected]) == 0, "frame \(i)")
        }
        #expect(stepped.fixed[5][0][0] == plain.fixed[5][0][0], "the ramp starts at the previous gain")
    }

    // MARK: Dynamic range control

    @Test("Rev2AUX DRC applies one code per subsubframe of 256 samples, at drc_scale's share")
    func rev2auxDRC() throws {
        let codes = [127 - 24, 127 - 8]   // -6 dB, then -2 dB
        let packets = Self.edited { _, f in Self.appendRev2AUX(&f, drc: codes, dialnorm: 3) }
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        for scale: Float in [1, 0.5] {
            let out = try Self.decode(packets, bitexact: true, options: ["drc_scale": "\(scale)"])
            #expect(out.drcPresent.allSatisfy { $0 == 1 } && out.dialnormDB.allSatisfy { $0 == -3 })
            let gains = codes.map { Self.drcGain23(code: $0, scale: scale) }
            #expect(Self.differing(out.fixed, plain.fixed.map { $0.map { channel in
                channel.enumerated().map { n, x in Self.scaled(x, dng: Self.q15[3], gain23: gains[n / 256]) }
            } }) == 0)
        }

        let float = try Self.decode(packets, bitexact: false, options: ["drc_scale": "1"])
        let floatPlain = try Self.decode(Self.frames(Self.tone), bitexact: false)
        let lin = codes.map { Self.drcLinear(code: $0, scale: 1) }
        #expect(Self.differing(float.float, floatPlain.float.map { $0.map { channel in
            channel.enumerated().map { n, x in x * Float(Double(Self.q15[3]) * (1.0 / 32768.0) * lin[n / 256]) }
        } }) == 0)

        let off = try Self.decode(packets, bitexact: true, options: ["dialnorm": "0"])
        #expect(Self.differing(off.fixed, plain.fixed) == 0, "drc_scale 0 by default")

        let unknownVersion = try Self.decode(Self.edited { _, f in Self.appendRev2AUX(&f, drc: codes, drcVersion: 2) },
                                             bitexact: true, options: ["drc_scale": "1"])
        #expect(Self.differing(unknownVersion.fixed, plain.fixed) == 0, "an unknown DRC version means no DRC")
        #expect(unknownVersion.drcPresent.allSatisfy { $0 == 1 })
    }

    @Test("the core's RANGE code applies over its subframe, and Rev2AUX DRC replaces it")
    func coreDRC() throws {
        let plain = try Self.decode(Self.frames(Self.tone), bitexact: true)
        let range = Self.edited { i, f in Self.insertRange(&f, frame: i, code: 127 - 40) }   // -10 dB
        for scale: Float in [1, 0.5] {
            let out = try Self.decode(range, bitexact: true, options: ["drc_scale": "\(scale)"])
            let g = Self.drcGain23(code: 127 - 40, scale: scale)
            #expect(Self.differing(out.fixed, plain.fixed.map { $0.map { $0.map { Self.scaled($0, dng: 1 << 15, gain23: g) } } }) == 0)
            #expect(abs(Self.levelDB(plain.fixed, out.fixed, frames: 1..<10) + 10 * Double(scale)) < 0.01)
        }
        let unscaled = try Self.decode(range, bitexact: true)
        #expect(Self.differing(unscaled.fixed, plain.fixed) == 0 && unscaled.drcPresent.allSatisfy { $0 == 1 })

        let replaced = try Self.decode(Self.edited { i, f in
            Self.insertRange(&f, frame: i, code: 127 - 40)
            Self.appendRev2AUX(&f, drc: [127 - 4, 127 - 4])
        }, bitexact: true, options: ["drc_scale": "1"])
        let g = Self.drcGain23(code: 127 - 4, scale: 1)
        #expect(Self.differing(replaced.fixed, plain.fixed.map { $0.map { $0.map { Self.scaled($0, dng: 1 << 15, gain23: g) } } }) == 0)
    }

    // MARK: XLL (FATE samples)

    static let fateSamples = ProcessInfo.processInfo.environment["FATE_SAMPLES"]
        .map { root in ["dts/master_audio_7.1_24bit.dts", "dts/dtsx_7.1.4_24bit.dts"].map { root + "/" + $0 } }
        .flatMap { paths in paths.allSatisfy { FileManager.default.fileExists(atPath: $0) } ? paths : nil }

    static func decodeFile(_ path: String, options: [String: String]) throws -> Decoded {
        var formatIn: UnsafeMutablePointer<AVFormatContext>?
        try #require(avformat_open_input(&formatIn, path, nil, nil) == 0)
        defer { avformat_close_input(&formatIn) }
        let codec = try #require(avcodec_find_decoder(AV_CODEC_ID_DTS))
        var context = avcodec_alloc_context3(codec)
        defer { avcodec_free_context(&context) }
        try #require(avcodec_parameters_to_context(context, formatIn!.pointee.streams[0]!.pointee.codecpar) >= 0)
        var dict: OpaquePointer?
        for (key, value) in options { av_dict_set(&dict, key, value, 0) }
        defer { av_dict_free(&dict) }
        try #require(avcodec_open2(context, codec, &dict) >= 0)
        var packet = av_packet_alloc(), frame = av_frame_alloc()
        defer { av_packet_free(&packet); av_frame_free(&frame) }
        var out = Decoded()
        while av_read_frame(formatIn, packet) >= 0 {
            _ = avcodec_send_packet(context, packet)
            av_packet_unref(packet)
            while avcodec_receive_frame(context, frame) >= 0 {
                try collect(frame!, context: context!, into: &out)
            }
        }
        return out
    }

    @Test("XLL streams without dialnorm or DRC decode the same whatever the options",
          .enabled(if: fateSamples != nil))
    func xllUnchanged() throws {
        for path in try #require(Self.fateSamples) {
            let off = try Self.decodeFile(path, options: ["dialnorm": "0"])
            let on = try Self.decodeFile(path, options: ["dialnorm": "1", "drc_scale": "1"])
            #expect(!off.fixed.isEmpty)
            #expect(Self.differing(on.fixed, off.fixed) == 0, "\(path)")
            #expect(on.dialnormDB.allSatisfy { $0 == 0 } && on.drcPresent.allSatisfy { $0 == 0 })
        }
    }
}
