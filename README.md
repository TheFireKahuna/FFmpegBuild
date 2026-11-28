<h1 align="center">FFmpegBuild</h1>

<p align="center">
  <b>Slim FFmpeg xcframeworks for Apple platforms.</b><br>
  Demux, decode, and a thin HLS-fMP4 mux path for AVPlayer bridging. No network stack, no CLI binaries.
</p>

<p align="center">
  <a href="https://github.com/superuser404notfound/FFmpegBuild/releases/latest"><img src="https://img.shields.io/github/v/release/superuser404notfound/FFmpegBuild?label=release&color=blue"></a>
  <a href="https://swiftpackageindex.com/superuser404notfound/FFmpegBuild"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsuperuser404notfound%2FFFmpegBuild%2Fbadge%3Ftype%3Dswift-versions"></a>
  <a href="https://swiftpackageindex.com/superuser404notfound/FFmpegBuild"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsuperuser404notfound%2FFFmpegBuild%2Fbadge%3Ftype%3Dplatforms"></a>
  <img src="https://img.shields.io/badge/FFmpeg-8.1-brightgreen">
  <img src="https://img.shields.io/badge/dav1d-1.5.4-blue">
  <img src="https://img.shields.io/badge/license-LGPL--2.1-lightgrey">
  <a href="https://ko-fi.com/superuser404"><img src="https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=kofi&logoColor=white"></a>
</p>

---

## Why

Full FFmpeg builds for iOS land at 40-70 MB because they bundle a TLS stack, encoders, filters, and a dozen protocols your app will never use. For a player, most of that is dead weight. Apple already ships HTTP/3, `URLSession`, `Network.framework`, VideoToolbox and AVFoundation. So this build strips out everything you don't need and keeps what you do.

**~10 MB per architecture, zero network dependencies, one build script.**

## In

| Library        | What it does                                          |
| -------------- | ----------------------------------------------------- |
| libavformat    | Demux MKV, MP4, WebM, MPEG-TS, MPEG-PS (VOB / DVD), HLS, AVI, ASF / WMV, OGG, FLV, RealMedia (.rm / .rmvb), VobSub (.idx + .sub), plus raw elementary streams (including DTS, TrueHD and LATM AAC) |
| libavcodec     | Decode video + audio (with VideoToolbox bridge)       |
| libavutil      | Shared primitives                                     |
| libswresample  | Audio resampling / channel remap / format convert     |
| libswscale     | Pixel-format convert (YUV → NV12 / P010) for the SW-decode path |
| libavfilter    | Trimmed filter set: zscale + tonemap + colorspace for HDR → SDR still extraction, bwdif + yadif for CPU deinterlacing on the SW-decode path, idet + fieldmatch + decimate for inverse telecine, yadif_videotoolbox + hwupload for GPU (Metal) deinterlacing of VideoToolbox frames, dialoguenhance + pan + acompressor + alimiter (with abuffer / abuffersink / aformat / aresample) for AetherEngine's audio shaping |
| **dav1d**      | Fast AV1 software decoder (separate xcframework)      |
| **zimg**       | zscale's resampling / colorspace backend (separate xcframework, link-only) |
| **libzvbi**    | DVB teletext decoder backend for `libzvbi_teletext` (separate xcframework, link-only) |

## Out

Anything the app layer should already handle or doesn't need:

- Network / TLS: FFmpeg reads from an `avio_alloc_context` callback, you wire `URLSession` to it
- Encoders, except FLAC and EAC3 (kept for the audio bridge that re-encodes non-streamable sources like TrueHD / DTS / DTS-HD MA. FLAC for the lossless 7.1 path, EAC3 5.1 for the default soundbar-compat path that surfaces surround via HDMI bitstream tunnel; AAC-LC, ALAC and the AC-3 encoder E-AC-3 pulls in, for the silence AetherEngine appends to a stream-copied track whose audio ends before its video, AetherEngine#847; 16- and 24-bit PCM, which the bridge's lossless path hands tvOS as `ipcm` instead of FLAC)
- Muxers, except MP4 / MOV / HLS (kept for the HLS-fMP4 producer that wraps streams for AVPlayer)
- libavdevice (libavfilter is included but trimmed to a handful of filters, see In)
- Most filters: libavfilter ships only buffer / buffersink / format / scale / zscale / tonemap / colorspace / bwdif / yadif / idet / fieldmatch / decimate / yadif_videotoolbox / hwupload, and on the audio side abuffer / abuffersink / aformat / aresample / pan / dialoguenhance / acompressor / alimiter
- Programs (`ffmpeg`, `ffplay`, `ffprobe`)
- Hardware accel layers other than VideoToolbox
- Text subtitle rendering (do that in SwiftUI)

## Build

```sh
./build.sh          # all platforms, dynamic frameworks (the shipped shape)
./build.sh static   # static variant, for apps that can meet LGPL 6(a) themselves
./build.sh package  # repackage frameworks without recompiling
./build.sh clean    # wipe everything
```

Needs Xcode 16+ and roughly 10-30 minutes depending on your machine. All sources (FFmpeg, dav1d, zimg, libzvbi) clone on first run.

Output lands in `Sources/` as xcframeworks, ready to consume via Swift Package Manager. The shipped xcframeworks contain **dynamic frameworks** (dylib-in-framework, `@rpath` install names); Xcode embeds and signs them in the app bundle automatically when you link the package. That is what keeps the LGPL relink requirement satisfiable for closed-source apps, see License below.

## Use

```swift
// Package.swift
dependencies: [
    .package(url: "https://github.com/superuser404notfound/FFmpegBuild", from: "3.14.0")
]

// Target:
.product(name: "AetherFFmpegBuild", package: "FFmpegBuild")
```

Pin `branch: "main"` instead of a version if you want to track the latest rebuilds (that is how [AetherEngine](https://github.com/superuser404notfound/AetherEngine) consumes it).

Then import the modules you need: `AetherLibavformat`, `AetherLibavcodec`, `AetherLibavutil`, `AetherLibswresample`, `AetherLibswscale`, `AetherLibavfilter`, `AetherLibdav1d`. (`AetherLibzimg` is a link-only backend for `zscale`, and `AetherLibzvbi` a link-only backend for the teletext decoder; you don't import either directly.) The umbrella `AetherFFmpegBuild` product links all of them plus the system frameworks (AudioToolbox, CoreMedia, CoreVideo, VideoToolbox) in one shot.

The FFmpeg API itself is unchanged: `avformat_open_input`, `avcodec_send_packet` and the rest keep their names. Only the module and framework names carry the prefix.

## Sitting next to another FFmpeg

Every FFmpeg packaged for Apple platforms declares the same target names, so before 3.0.0 this package could not resolve in an app that also had one. A fallback ladder with KSPlayer, mpv or MobileVLCKit in it is exactly such an app:

```
error: multiple similar targets 'Libavcodec', 'Libavfilter', 'Libavformat' and 3 others
appear in package 'ffmpegbuild' and 'ffmpegkit'
```

`moduleAliases` does not reach this: it renames Swift source targets, not binary ones. Two things had to change, and 3.0.0 changes both:

- **SwiftPM target and product names** are unique across the whole dependency graph. `AetherLibavcodec` no longer meets `Libavcodec`.
- **Framework bundle and install names**, because two `Libavcodec.framework` bundles cannot both live at `App.app/Frameworks/` under one `@rpath/Libavcodec.framework/Libavcodec`. The shipped install name is now `@rpath/AetherLibavcodec.framework/AetherLibavcodec`.

What the rename does **not** change is the C symbols: `_avcodec_open2` is still `_avcodec_open2` in every FFmpeg on earth. Distinct dynamic frameworks are enough on their own, because the two-level namespace records per reference which dylib it came from. A **static** FFmpeg in the same executable is the case that still bites: its symbols become definitions inside the executable and win for every object linked beside them. The fix there is to link the code that calls this build into its own dynamic framework, so its `_av*` bind at that framework's link. AetherEngine documents the recipe in [docs/api.md](https://github.com/superuser404notfound/AetherEngine/blob/main/docs/api.md#one-ffmpeg-and-it-has-to-be-the-engines).

## Decoder support

- **Video (hardware via VideoToolbox)**: H.264, HEVC up to Main10 (HDR10 / DV Profile 8)
- **Video (software)**: AV1 (dav1d), VP9, VP8, MPEG-2, MPEG-4, VC-1, QuickTime RLE (qtrle), and the legacy Microsoft tail: MS-MPEG4 v1 / v2 / v3 (DivX 3.x in pre-2005 AVI rips), WMV1 / WMV2, WMV3 (WMV9). A native `.wmv` / `.asf` plays whole: the `asf` demuxer and every WMA decoder ship with it, because a decoder left out is a file with silent audio (the consumer's bridge finds no decoder for the id and the session falls to video-only). The Flash tail is here for the same reason: FLV1 (Sorenson Spark) and On2 VP6 / VP6F / VP6A with the era's audio, so a legacy `.flv` plays whole where before only H.264-in-FLV did. Flash Screen Video stays out, it needs zlib
- **Audio**: AAC, AC3, EAC3 (incl. JOC detection for Atmos), FLAC, MP2, MP3 (both on the floating-point decoders, `mp2float` and `mp3float`: the fixed-point ones carry their synthesis filter's rounding error from frame to frame, so a decode started after a seek never matches a continuous one), Opus, Vorbis, TrueHD, MLP, DTS, ALAC, PCM (incl. Blu-ray LPCM via `pcm_bluray`, G.711 A-law / mu-law, big-endian and unsigned 8-bit), WMA Standard / Pro / Lossless / Voice, Nellymoser Asao, ADPCM-SWF, Speex
- **Subtitles**: SRT, ASS, SSA, WebVTT, PGS, DVB subtitle, DVB teletext (via libzvbi), DVD

HDR metadata (BT.2020, SMPTE ST 2084 / PQ, HLG, DV RPU) is preserved end-to-end so the decode pipeline can tag frames correctly.

## Size

Release configuration, dynamic framework binaries as embedded in the app (all six FFmpeg libraries plus the dav1d, zimg and zvbi backend frameworks):

| Target                            | FFmpeg    | dav1d    | zimg     | zvbi     | Total     |
| --------------------------------- | --------- | -------- | -------- | -------- | --------- |
| iOS / tvOS / visionOS arm64       | ~8.7 MB   | ~0.8 MB  | ~0.3 MB  | ~0.5 MB  | ~10.5 MB  |
| macOS universal (arm64 + x86_64)  | ~18.3 MB  | ~2.5 MB  | ~0.9 MB  | ~1.0 MB  | ~22.7 MB  |

Assembly-optimized paths are enabled where the Apple toolchain permits.

The dSYMs below add roughly 45 MB to a checkout of this package and nothing at all to your app: they are not embedded, Xcode moves them into the archive.

## Crash symbolication

Every slice a shipped app can embed (iOS, tvOS and visionOS device, macOS) carries its dSYM inside the xcframework. Xcode copies it into `.xcarchive/dSYMs` when it embeds the framework, so a crash inside FFmpeg symbolicates in the Organizer, and App Store Connect stops answering an upload with "The archive did not include a dSYM for Libavcodec.framework with the UUIDs [...]". Nothing to do on your side.

The libraries compile with `-gline-tables-only`: function names, file and line, and inlined frames, which is what a crash report resolves against, without the type information that makes up the bulk of full `-g` DWARF. Generated code is unchanged and the shipped binaries are still stripped; the debug information lives in the dSYM only.

Simulator slices ship without dSYMs deliberately. They reach neither an archive nor a user's crash report, and they would put another 45 MB of binaries into every clone. `./build.sh` writes theirs to `build/dsyms` if you want them locally.

Symbols and binaries are a pair per build. A dSYM from one release symbolicates nothing in an app that shipped another, because the UUIDs differ, and releases before 3.3.0 have no dSYMs at all: the debug information was never compiled in, so it cannot be produced for them after the fact.

## Privacy manifest

The frameworks that call one of Apple's required-reason APIs carry their own `PrivacyInfo.xcprivacy`, so an app embedding them does not declare FFmpeg's calls on its behalf and App Store Connect does not answer the upload with ITMS-91053 (FFmpegBuild#10). Today that is `AetherLibavformat`, `AetherLibavutil` and `AetherLibzvbi`, which `stat` files: file timestamp, reasons C617.1 (files in the app's own container) and 3B52.1 (media the user opened). None of them tracks or collects anything.

`build.sh` derives each manifest from the symbols the shipped binary imports, so an update that starts or stops calling one of these APIs changes the manifest with it, and `PrivacyManifestTests` checks the committed frameworks against their own symbol tables.

## Local FFmpeg patches

`build.sh` applies twenty-eight patches to the FFmpeg source after checkout (each documented in place; the largest live in `patches/`):

- **`patch_ffmpeg`**: balances autoreleased Metal objects in `vf_yadif_videotoolbox.m` (upstream over-release crashes host apps whose GCD queues pop their last-resort autorelease pool at session teardown).
- **`patch_ffmpeg_pgssub`**: `pgssubdec.c` emits an empty (clearing) subtitle instead of dropping a display set whose palette is missing, outside `AV_EF_EXPLODE`. PGS carries no end time, a cue is closed by the start of its successor, so dropping a damaged set also dropped the successor that closes the previous cue, and the predecessor overstayed its authored end until the next intact set arrived (AetherEngine issue 142). The pts is already set and no rect is allocated at that point, so this is the same clearing form the `object_count == 0` path returns. The first version of this patch instead kept the palette/object cache across an Epoch-Continue PCS; that was withdrawn because retained objects occupy the fixed `MAX_EPOCH_OBJECTS` slots and made a conformant connection set fail with "Too many objects in epoch". Proposed upstream as FFmpeg PR 23851.
- **`patch_ffmpeg_visionos`**: `videotoolbox.c` skips `kCVPixelBufferOpenGLESCompatibilityKey` on visionOS, where the key is unavailable because the platform has neither OpenGL ES nor OpenGL. Upstream selects it on `TARGET_OS_IPHONE`, which is 1 on visionOS (`TARGET_OS_IOS` is the one that is 0), so the hardware-decode path does not compile for `xros` without this. Nothing is lost: the attribute only asks CoreVideo to make the buffer bindable as a GL texture, and on visionOS every consumer is Metal, which the IOSurface properties set alongside it already cover.
- **`patch_ffmpeg_vc1_parser`**: `vc1_parser.c` seeds its parse context from `avctx->extradata` the way `vc1_decode_init` does. libavformat closes and reopens the parser on every reposition, so without this a seek lands on a zeroed `VC1Context` and the entry point BDU that follows is read at the wrong bit offset: `hrd_full[]` precedes `coded_size_flag` only when the sequence header set `hrd_param_flag`, which a zeroed context cannot know. The bit taken for `coded_size_flag` is then the leaky bucket fullness at that entry point, so a bucket below half falls back to a zero picture size ("Picture size 0x0 is invalid") and one above half takes a coded size out of the following payload, silently. Affects any VC-1 track whose encoder leaves the sequence header to the container (AetherEngine issue 490). Proposed upstream as FFmpeg PR 24458.
- **`patch_ffmpeg_dav1_tag`**: `isom_tags.c` and `movenc.c` learn the `dav1` sample entry, the AV1 variant of `av01` that MP4RA registers for Dolby Vision. Apple's HLS authoring spec requires it for Dolby Vision Profile 10.0, the AV1 analogue of HEVC Profile 5: an IPT-PQ-c2 signal with no compatible base layer, so `av01` is not an alternative there. FFmpeg carries the tag in neither direction, and both tables matter: without the `isom_tags.c` entry a `dav1` MP4 probes as "unknown codec", and without the `codec_mp4_tags` entry in `movenc.c` `validate_codec_tag()` rejects the requested tag and `avformat_write_header` fails with EINVAL, so a remux never starts. `dvh1` already sits in that second table, which is why the HEVC Profile 5 route works. The cross-compatible profiles (10.1 / 10.4) ride an `av01` sample entry with SUPPLEMENTAL-CODECS and are unaffected (AetherEngine issue 547).
- **`patch_ffmpeg_mpegts_mpeg1_probe`**: `mpegts.c` probes the payload of a PID labelled 0x03 (MPEG-1 audio), as it already does for 0x04 (MPEG-2 audio) and 0x0f (AAC). Upstream takes 0x03 at its word, so a restreamer that labels a DTS PID that way opens it as mp3, every packet fails with "Header missing", and the track never produces a frame (AetherEngine issue 641). A genuine MP2 or MP3 PID settles on its first PES packet, and a probe that finds nothing better keeps the PMT's codec. Proposed upstream as FFmpeg PR 24697. The same issue is why the raw `dts`, `truehd` and `loas` demuxers are enabled: the MPEG-TS content probe confirms a codec by running the raw demuxers' probes over the payload, so a codec without its raw demuxer in the build could never be confirmed, and the lenient mp3 probe named the track instead, whatever the label.
- **`patch_ffmpeg_eac3_dec3`**: `movenc.c` describes a Dolby Digital Plus track whose height channels and Atmos objects live in a dependent substream, the Blu-ray layout of an AC-3 core followed by an E-AC-3 dependent frame. Upstream builds the `dec3` box from the first access unit and gets two of its fields wrong there: `chan_loc` was taken from `chanmap` with a plain shift and a five-bit mask, although `chanmap` is read MSB-first and `chan_loc` spans nine bits, so 5.1.2 came out as no extra channels at all; and `complexity_index_type_a`, the ETSI TS 103 420 JOC extension, was read from the independent substream only, so the box lost it. tvOS then decodes the 5.1 bed and an Atmos receiver reports multichannel PCM (AetherEngine issue 728). The first half is upstream as `f10fdd6310` on master and is skipped once the pinned tag carries it; the second half is proposed upstream as FFmpeg PR 24963.
- **`patch_ffmpeg_movenc_fragment_end`**: `movenc.c` no longer aborts the process when a fragment is flushed with a packet still waiting in the interleaver that lies behind the samples already written for its track. `mov_flush_fragment` takes that packet's dts as the track end, but `check_pkt` may have moved the written samples past it (the first sample of a fragment is placed at the previous fragment's declared end, and later ones still below it are clamped), so the end fell before the last sample and `get_cluster_duration` hit `av_assert0(next_dts >= 0)`. Such a packet says nothing about where the track ends and is now skipped. Reached through AetherEngine's HLS segment muxer, which uses `frag_custom` and flushes with `av_write_frame(NULL)` (StreamX crash report, 2026-10-10). Proposed upstream as FFmpeg PR 25021.
- **`patch_ffmpeg_dca_x_heights`** (`patches/dca-xll-x-heights.patch`): the `dca` decoder decodes the height channels of DTS:X's standard presentation. They travel in a regular XLL channel set at the end of every lossless frame, behind the syncword upstream already recognises (it sets the "DTS-HD MA + DTS:X" profile) and then skips; the encoder also folds each of them at -3 dB into the 7.1 bed speaker under it. With the new decoder option `x_heights` (off by default) the decoder reads that channel set with FFmpeg's own XLL code and outputs 7.1.4 and removes the fold from the bed at output resolution, rounded as the encoder rounded it (`bed - ((height * 23170 + 0x4000) >> 15)` on the 24-bit samples), so each bed channel is the one authored for its speaker. Checked on FATE's `dts/dtsx_7.1.4_24bit.dts` (`DTSXHeightsOptionTests`, with `FATE_SAMPLES` set): the heights and the unfolded bed channels equal the decode without the option, and each folded channel equals it less the rounded fold. Without the option, and for every stream without the extension, the output is byte-identical to upstream (checked against FATE's DTS suite with and without downmix). A frame whose extension does not decode keeps 7.1.4 with silent heights. The alternate presentations (FFmpeg labels some "DTS:X IMAX") carry the same four fixed heights after one to five object channels; the same option locates that height channel set behind their CRC-protected prefix and control blocks and outputs it the same way, the fold removed at the presentation's own gain (D0 at unity, D1 and D3 at -3 dB; D4, whose gain has not been measured, keeps its bed as coded), while the object channels are never decoded and stay in the bed where the encoder folded them. An alternate stream without heights keeps its 7.1. This replaces LibDTSX in AetherEngine (#798), whose port of this decoder combined with Apache-2.0 code came out LGPL-3.0-or-later.
- **`patch_ffmpeg_dca_dialnorm_drc`** (`patches/dca-dialnorm-drc.patch`): the `dca` decoder applies DTS dialogue normalisation and, on request, dynamic range control, following ETSI TS 102 114 V1.6.1. Upstream reads none of the gain fields: the core header's VERNUM and DIALNORM (VERNUM 7 gives -DIALNORM dB, 6 gives -16 - DIALNORM, any other 0) and per-subframe RANGE code, the Rev2AUX chunk at the end of the core frame (found on 4-byte boundaries backward from the frame end and used only when its CRC-16 checks, whatever `err_detect` says; ES downmix index, per-subsubframe DRC, DIALNORM_rev2aux), and the EXSS asset's nuDRCCode, nuDialNormCode, nuDRC2ChDmixCode and revision 2 DRC, which sits after the decoder navigation data (a descriptor that ends before it, as older streams' do, decodes as before). One dialnorm gain applies to the whole output per frame: the asset's nuDialNormCode scales every channel of the asset, the core's channels included, while the core fields scale the core's output, so applying both would attenuate the core channels twice and the extension channels once; the asset's value wins when present, else DIALNORM_rev2aux, which the spec puts above the core field, else the core field. DRC the same way: the asset's revision 2 DRC replaces nuDRCCode, nuDRC2ChDmixCode and the Rev2AUX DRC, as the spec says; then nuDRCCode, or nuDRC2ChDmixCode when the decoder outputs a two-channel downmix of a wider asset; then the Rev2AUX DRC, which replaces the core RANGE codes; then the RANGE codes; an unknown DRC version means no DRC. Option `dialnorm` (on by default) applies the gain, which only attenuates (0 to -31 dB); a change is interpolated linearly over the frame that carries it from the previous frame's gain, as the spec's coefficient smoothing does (its printed loop increments the sample index twice, read here as once), on the linear gain in Q15. Option `drc_scale` (0 to 1, default 0, the AC-3 decoder's meaning) applies that share of each DRC code's dB value, which changes at its subframe or subsubframe boundaries. The gain is applied to the decoded frame on every path: on S32P and S16P in integers at the 24-bit or 16-bit output resolution, `(x * g + 2^22) >> 23` with clipping, on the float core path as a float multiply. A 0 dB gain with `drc_scale` 0 leaves the frame untouched, so the output is byte-identical to the decoder without the patch on every path (checked against FATE's DTS suite, core, XLL and downmix). Exported read-only for logging: `dialnorm_db`, the gain the last frame carries, and `drc_present`. Every title surveyed in the library carries 0 dB and no DRC, so this changes nothing there. Tested on fixtures made from FFmpeg's own DTS encoder with the header bits rewritten (`DTSDialnormDRCTests`): the level drops by exactly the gain, precedence, a Rev2AUX chunk, core and Rev2AUX DRC, the frame transition, and byte identity at 0 dB; XLL identity on FATE samples with `FATE_SAMPLES` set.
- **`patch_ffmpeg_av1_delayed_rap`** (`patches/av1-delayed-rap.patch`): an AV1 Temporal Unit that carries a Sequence Header and opens with a hidden Key Frame (`show_frame = 0`) refreshing all eight reference slots is a keyframe. Encodes built on forward key frames open every GOP that way, and decoding from such a unit is correct right away, but upstream treats it as an inter frame in two places: `av1_parser` reports only a shown Key Frame, and for Matroska video that verdict replaces the block's flag; and muxers (mkvmerge, lavf) leave the SimpleBlock flag off, so `matroskadec` never builds an index and every seek fails, including the one back to the start after probing. The reporting file reached AetherEngine without a single keyframe and never started (AetherEngine issue 931). The patch adds `ff_av1_is_random_access_point()` to `libavformat/av1.c`, which reads the first frame header up to `refresh_frame_flags`; `matroskadec` flags an unflagged AV1 SimpleBlock that passes it and `av1_parser` reports the same case. A hidden Key Frame with a partial refresh, which libaom writes for `--enable-fwd-kf`, is left alone, since frames after it still reference the previous shown Key Frame. Proposed upstream as FFmpeg PR 25607.
- **`patch_ffmpeg_matroska_skip_attachments`** (`patches/matroska-skip-attachments.patch`): the matroska demuxer gains an AVClass with the option `skip_attachments` (off by default). Matroska attachments, in practice the fonts of ASS subtitles, are read in full while the file opens, before the first packet: tens of megabytes on anime releases, about 11 s of a WAN open in the report (AetherEngine issue 956). With the option the open passes over the Attachments element, both where mkvmerge and lavf write it (before the first Cluster) and behind the Clusters, where mkvpropedit appends it and only the SeekHead points at it. No attachment streams are created, Tags that target one are dropped without a warning, and tracks, their indices and packets are unchanged. Without the option the demuxer is unchanged.
- **`patch_ffmpeg_matroska_byte_seek_done`** (`patches/matroska-byte-seek-done.patch`): the matroska demuxer forgets an end of stream after a byte seek. It latches end of stream in its private `done` flag, and only its own `read_seek` cleared it, but `AVSEEK_FLAG_BYTE` and the generic fallback a failed index seek takes never reach `read_seek`. So once a file had been read to its end, or a read had failed, every later read returned EOF wherever the seek landed (AetherEngine issue 944: a subtitle side reader read EOF at second 0 of an 888 s file). `read_packet` now honours `io_repositioned` like oggdec and av1dec: it resets the parsing state at the new position, drops queued packets and a pending keyframe skip, and clears the flag.
- **`patch_ffmpeg_matroska_tts`**: `matroskadec.c` logs a warning when a Matroska track carries a `TrackTimestampScale` other than 1.0. Timestamp behavior stays exactly as upstream implements it, which is what RFC 9559 specifies (block timestamps and BlockDuration are Track Ticks). The element is deprecated (maxver 3) and many readers ignore it, so a file carrying it may have been authored against such readers and mistime silently; the warning surfaces that condition (AetherEngine issue 145). Until 2.1.x this patch clamped TTS to 1.0; the clamp rested on a wrong reading of the RFC and was dropped after upstream review (FFmpeg PR 23852).
- **`patch_ffmpeg_matroska_track_id`**: `matroskadec.c` puts each stream's TrackNumber in `AVStream.id`, as the mov and mpegts demuxers already carry their track ID and PID. Streams are created in TrackEntry order with `id` left at 0, so a reader of the file's own structures (the Cues, which list every block by TrackNumber) could only infer which stream a track became by replaying libavformat's rules for skipping a TrackEntry. AetherEngine reads a file's subtitle blocks from its Cues.
- **`patch_ffmpeg_generated_start_time`**: `demux.c` records `AVStream.start_time` for a stream whose packets carry no timestamps (WAV, W64, raw ADTS AAC). The demux core numbers such packets from `RELATIVE_TS_BASE`, which `av_read_frame()` takes off, so the first packet comes out at 0, but `update_initial_timestamps()` records a start only from a container's own timestamp, so the stream was left with none. After probing, a stream the core numbered and never anchored gets the start its packets carry (plus `skip_samples`, as the core adds itself), flagged in `FFStream.start_time_generated` so that a container timestamp arriving later replaces it; a stream probing saw no packet of is left alone. AetherEngine lays the grid a stream's audio frames sit on from its start.
- **`patch_ffmpeg_bluray_20bit`**: `pcm-bluray.c` decodes Blu-ray LPCM at 20 bits per sample. The format stores 20-bit samples in the same 24-bit words as 24-bit ones, and the decoder already reads the depth from the header (its table lists 20) and three bytes per sample for anything but 16-bit, then refuses 20 by name ("unsupported sample depth (20)"), so such a track never produced a frame and probing read no parameters from it. Accepted, it decodes through the 24-bit path and states `bits_per_raw_sample` 20.
- **`patch_ffmpeg_dvd_lpcm_alignment`**: DVD LPCM decodes from any packet. Its sample blocks straddle packets, and the PES header's first access unit pointer says where a packet's first whole access unit begins, but `mpeg.c` skipped the pointer with the rest of the private-stream header, so a decoder opened or flushed at a packet that starts mid-block read every block from the wrong byte for as long as it ran (16-bit stereo: left and right swapped; 20/24-bit: noise), and a flush kept the block carried over from before the seek. `mpeg.c` now hands the pointer on as `AV_PKT_DATA_STRINGS_METADATA` `first_access_unit_pointer`; `pcm-dvd.c` gains a `flush`, starts a fresh run at the packet's first whole block (waiting for a packet in which an access unit starts), and stamps each frame at its first sample, since the PES time is the access unit's. FFmpeg's own DVD muxer (not built here) writes the pointer as 4 whatever the packet holds.
- **`patch_ffmpeg_libdav1d_get_buffer2`** (`patches/libdav1d-get-buffer2.patch`): the `libdav1d` wrapper allocates its pictures through the caller's `get_buffer2()` when one is installed, and declares `AV_CODEC_CAP_DR1`. Upstream takes every picture from a private buffer pool and never asks the caller, so a caller that wants the picture in memory of its own (AetherEngine decodes into GPU-visible buffers the GPU reads in place) had to copy every frame. The caller is asked for the picture at the 128-aligned size libdav1d decodes at, with `AV_GET_BUFFER_FLAG_REF`, and a picture that misses libdav1d's alignment contract (64-byte plane starts and linesizes, one linesize for both chroma planes) is refused with `EINVAL`. Without a caller's `get_buffer2()` the pool is used as before.
- **`patch_ffmpeg_vt_pixel_buffer_attributes`** (`patches/videotoolbox-pixel-buffer-attributes.patch`): `AVVTFramesContext` gains `pixel_buffer_attributes`, extra CVPixelBuffer attributes (Metal compatibility, a display layer's recommendation) for the pictures the frames context's pool makes, and `yadif_videotoolbox` copies them from its input frames context to its output, so the deinterlaced pictures are made like the caller's own and can be displayed without a copy. `yadif_videotoolbox` also refuses a pixel format it has no texture format for when it configures, where upstream logged an error for every frame and left the frame unwritten.
- **`patch_ffmpeg_libdav1d_colour`** (`patches/libdav1d-colour-per-sequence.patch`): the `libdav1d` wrapper takes each sequence header's colour description as it stands. Upstream copied primaries, transfer and matrix only from a header that carries a description, so a later header without one kept the previous header's values, where AV1 6.4.2 infers unspecified (dav1d writes those). Frames after such a header were labelled with a stale matrix: after an `MC_IDENTITY` sequence, 4:4:4 frames came out as GBR, and film grain clipped chroma at 235 where the reference clips at 240 (four Argon conformance streams). dav1d's unknown chroma location becomes `AVCHROMA_LOC_UNSPECIFIED` rather than the previous location.
- **`patch_ffmpeg_h264_colour`** (`patches/h264-colour-per-sps.patch`): `h264_slice.c` takes each SPS's colour description and range as it stands. Upstream copied them only from an SPS with a video signal type and a colour description, so a later SPS without them (a broadcast channel switching from an HD programme tagged BT.709 to an untagged SD one) kept the previous SPS's values. What an SPS leaves out is now unspecified (H.264 E.2.1), the range included, so a container's declaration can still fill it.
- **`patch_ffmpeg_alternative_transfer`** (`patches/h2645-alternative-transfer-cvs.patch`): the alternative transfer characteristics SEI (how HLG is signalled over a BT.2020 transfer, 3GPP TS 26.118) lasts one coded video sequence, as H.265 D.3 and H.264 define it. Upstream never cleared it, so once seen it overrode the transfer of every later picture, an SDR programme after an HLG one included, and H.264 did not carry it between frame threads, so with frame threading only the pictures decoded on the thread that parsed it took it. A new coded video sequence without the message ends it (HEVC: IDR, BLA or after an end of sequence, back to the SPS's transfer; H.264: an IDR picture), and it crosses threads with the other persistent SEI state.
- **`patch_ffmpeg_mlp_output_timing`** (`patches/mlp-output-timing.patch`): the TrueHD / MLP decoder (`mlpdec.c`) states the restart header's `output_timing` on the access unit's frame, as the frame metadata entry `mlp_output_timing`: the frame the unit plays at, modulo 2^16, at the stream's rate. Upstream reads past the field. Every restart header carries it (every major sync, at most 128 access units apart), and the access units between play one unit's samples after each other, so a caller places every decoded frame from the stream's own clock instead of from container timestamps (a remux's can drift milliseconds off their frames). Frames whose access unit carries no restart header have no entry; decoding is unchanged.
- **`patch_ffmpeg_matroska_export_cues`** (`patches/matroska-export-cues.patch`): the matroska demuxer gains the option `export_cues` (off by default). With it the open reads the Cues through the SeekHead, where it would otherwise wait for the first seek, and exports three read-only values on its private context: `cue_points`, an int64 array with five values per CueTrackPositions whose track became a stream, in file order (stream index, CueTime in segment ticks, cluster position from the start of the file, CueRelativePosition and CueDuration, -1 where absent; empty unless the Cues parsed whole); `track_coding`, an int64 array per stream with a ContentEncodings element, in stream order (stream index, number of ContentEncoding elements, then the first one's ContentEncodingType, ContentEncodingScope as coded, ContentCompAlgo, the size of ContentCompSettings and its bytes, one value each); and `timestamp_scale`, nanoseconds per segment tick. Read them with `av_opt_get_array()` / `av_opt_get_int()` on `AVFormatContext.priv_data`. A player that reads subtitle blocks and keyframes by byte range needs exactly the fields the demuxer parsed and dropped, and parsed the Cues and Tracks a second time for them. The seek index and packets are unchanged; without the option nothing is exported (`MatroskaExportCuesTests`).
- **`patch_ffmpeg_mov_export_trex_count`** (`patches/mov-export-trex-count.patch`): the mov demuxer exports `trex_count`, a read-only option on its private context: the number of trex boxes the moov carried, above 0 for a fragmented file, which the demuxer knew and did not say (`MovFragmentTests`).
- **`patch_ffmpeg_movenc_fragment_preroll`** (`patches/movenc-fragment-preroll.patch`): the new movflags value `frag_preroll` writes the audio pre-roll sample group in fragments, as Apple's HLS writer does. Each traf of an audio track whose codec parameters carry `seek_preroll` and `frame_size`, and that holds a sample which is not a sync sample, gets after its `tfdt` an `sgpd` (version 1, grouping type `prol`, one entry, roll distance `seek_preroll / frame_size` rounded up) and an `sbgp` putting every sample that is not a sync sample in that entry (group description index 0x10001) and the sync samples in none. The moof size pass accounts for the boxes, so `trun` data offsets stay right, with or without `separate_moof`. Without the flag the output is unchanged, so stream-copied Opus, which carries `seek_preroll`, is not affected (`MovFragmentTests`).
- **`patch_ffmpeg_movenc_frag_discont_before_check`** (`patches/movenc-frag-discont-before-check.patch`): movflags `frag_discont` takes effect before movenc checks the packet's timestamps. Upstream checked the first packet after the flag against the end of the samples already written for its track, so a packet starting before that end, which is what a discontinuity allows, read as out of order: its dts was moved to that end plus one, its pts dropped, and the packets after it below the moved dts followed. AetherEngine's segment muxer reaches it by writing the moov early from one primed audio frame, discarding that fragment and setting `frag_discont` again: after a prime covering 0 to 1024, a first real packet at 0 came out at 1025 with no pts (`MovencFragDiscontTests`). A packet after the written samples is unchanged.

## Build record

The binaries are built on a local Mac, not in CI, so there is no attestation. Instead every build writes `BUILD-INFO.txt`, committed with the binaries it describes:

- the upstream tag and resolved commit of FFmpeg, dav1d, zimg and libzvbi, and a SHA-256 over the changes the patch functions made to each tree (tracked edits plus added files such as the libzvbi stub),
- the SHA-256 of `build.sh` and of every file in `patches/`,
- macOS, Xcode, clang and SDK versions, and the versions of meson, ninja, autotools and pkg-config,
- FFmpeg's configure line for every slice, as recorded in its `config.h`,
- the SHA-256 of every shipped binary.

The inputs are captured right after patching, before anything compiles, so `./build.sh package` does not credit the current toolchain with older objects. Releases up to 3.9.0 have no build record; for those, the toolchain can still be read from the binaries (`LC_BUILD_VERSION`) and their dSYMs (`DW_AT_producer`). A rebuild from the same inputs is not expected to be byte-identical.

## Keeping the pins current

The versions this package builds are shell variables in `build.sh`, not a manifest, so no dependency bot sees them. `Scripts/check-upstream.py` compares all five (FFmpeg, dav1d, zimg, libzvbi, and `dolby_vision` over in [LibDovi](https://github.com/superuser404notfound/LibDovi)) against what upstream has published:

```bash
python3 Scripts/check-upstream.py --libdovi ../LibDovi/build.sh
```

It exits 1 when something is behind and prints why, with any published security advisory for that project attached as context. FFmpeg is compared against the newest patch on the pinned minor line rather than the newest tag overall: moving off `8.1` is a deliberate decision, not a weekly reminder.

The [Upstream watch](.github/workflows/upstream-watch.yml) workflow runs it every Monday and keeps exactly one issue: opened when a pin falls behind, rewritten while it stays behind, and closed by the run that finds everything current again. Nothing is posted when there is nothing to do.

## Built with

This package is vibe-coded, assembled and maintained by [Vincent Herbst](https://github.com/superuser404notfound) in close pair-programming with **Claude** (Anthropic). The commit log is the receipt: nearly every commit carries a `Co-Authored-By: Claude` trailer.

## License

**LGPL-2.1-or-later** ([LICENSE](LICENSE)), matching upstream FFmpeg's default license. The build enables neither `--enable-gpl` nor `--enable-version3`, so no GPL or LGPL-3.0 components are compiled in. Per component:

| Component | License |
| --- | --- |
| FFmpeg (all six libraries) | LGPL-2.1-or-later |
| dav1d | BSD-2-Clause |
| zimg | WTFPL |
| libzvbi (library sources) | LGPL-2.0-or-later, `ure.c` MIT |
| Build scripts / SPM stubs (this repo) | LGPL-2.1-or-later |

libzvbi's three GPL-2 source files (`packet-830.c`, `pdc.c`, `exp-vtx.c`) are **excluded from the build** and the two referenced entry points are replaced with LGPL stubs (`build.sh`, `patch_zvbi`), so the shipped binaries contain no GPL code. All license texts live in [LICENSES/](LICENSES/).

### Shipping in an App Store app

The xcframeworks are dynamic frameworks on purpose: LGPL section 6 requires that end users can swap in a modified version of the library. With dynamic linking your app binary stays yours (closed source is fine) and the obligations reduce to:

1. Link the package normally; Xcode embeds the frameworks in `YourApp.app/Frameworks/`. Do not merge them into the app binary (no mergeable-library trickery), that would recreate static linking.
2. Reproduce the license texts from [LICENSES/](LICENSES/) somewhere reasonable (acknowledgements screen, bundled file).
3. State that your app uses FFmpeg and friends, and link to the source of the exact build you ship (a tagged release of this repo, or your fork if you modified it).

If you build the `static` variant instead, those steps are not sufficient: LGPL 6(a) then requires you to provide your app's object files (or full source) so users can relink. That is realistic for open-source apps and rarely anything else, which is why static is not the shipped shape.

---

<p align="center"><sub>Used by <a href="https://github.com/superuser404notfound/AetherEngine">AetherEngine</a>.</sub></p>
