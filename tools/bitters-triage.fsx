#!/usr/bin/env -S dotnet fsi
// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Dev-only GPU frame-profile, pass-batching, and A/B regression analyzer for Bitters logs.
// Parses bitters-profile, bitters-frame-probe, bitters-present-gpu, bitters-shader,
// bitters-vk, bitters-draw, and bitters-cs trace lines in a single streaming pass.

open System
open System.Collections.Generic
open System.IO
open System.Text
open System.Text.RegularExpressions

type ProfileSample = {
    Frame: int
    WindowFrames: int
    DrawMs: int
    CtxMs: int
    MapMs: int
    UpdMs: int
    QueryMs: int
    QueryBeg: int
    QueryOk: int
    GpuMs: int
    Tex3DUpd: int
    PresMs: int
    WaitMs: int
    Flushes: int
}

type FrameProbe = {
    Frame: int
    Width: int
    Height: int
    Fmt: int
    MeanLuma: int
    NonBlackPct: int
    BrightPct: int
    Buckets: int
    FrameDraws: int
    PassBegins: int64
    PassReuses: int64
}

type PresentGpu = {
    Frame: int
    SrcSize: string
    DstSize: string
    TotalDraws: int64
    GpuDraws: int64
    Flushes: int64
}

type BittersSummary = {
    TotalLines: int64
    Profiles: ProfileSample list
    Probes: FrameProbe list
    LastPresent: PresentGpu option
    ShadersByKind: (string * int) list
    ShaderOkTotal: int
    ShaderDxbcBytes: int64
    ShaderSpvWords: int64
    ShaderFailures: (string * int) list
    VulkanErrors: (string * int) list
    DrawFailures: (string * int) list
    DispatchFailures: (string * int) list
}

module Patterns =
    let private mk (p: string) = Regex(p, RegexOptions.Compiled)

    let profile =
        mk @"bitters-profile\s+#(\d+):\s+draw=(\d+)ms\s+ctx=(\d+)ms\s+map=(\d+)ms\s+upd=(\d+)ms\s+q=(\d+)ms\(beg=(\d+)\s+ok=(\d+)[^)]*\)\s+gpu=(\d+)ms\((\d+)\)\s+t3upd=(\d+)\s+pres=(\d+)ms\s+wait=(\d+)ms\s+flushes=(\d+)"

    let frameProbe =
        mk @"bitters-frame-probe\s+#(\d+):\s+(\d+)x(\d+)\s+fmt=(\d+)\s+mean_luma=(\d+)\s+nonblack_pct=(\d+)\s+bright_pct=(\d+)\s+buckets=(\d+)\s+frame_draws=(\d+)(?:\s+pass_begins=(\d+)\s+pass_reuses=(\d+))?"

    let presentGpu =
        mk @"bitters-present-gpu\s+#(\d+):\s+(\d+x\d+)->(\d+x\d+)\s+draws=(\d+)\s+gpu=(\d+)\s+flushes=(\d+)"

    let shaderOk =
        mk @"bitters-shader:\s+ok\s+kind=([^\s]+)\s+len=(\d+)\s+spv_words=(\d+)"

    let shaderFail =
        mk @"bitters-shader:\s+compileDxbcToSpirv\s+failed\s+\(([^)]+)\)\s+stage=([^\s]+)\s+kind=([^\s]+)(?:.*?op=(\d+))?"

    let vkErr = mk @"bitters-vk:\s+([^\s]+)\s+failed\s+res=([^\s]+)"
    let drawFail = mk @"bitters-draw:\s+recordDraw\s+#\d+\s+FAILED\s+err=([^\s]+)"
    let csFail = mk @"bitters-cs:\s+(recordDispatch(?:Indirect)?)\s+#\d+\s+FAILED\s+err=([^\s]+)"

let (|Rx|_|) (re: Regex) (line: string) =
    let m = re.Match(line)
    if m.Success then
        Some [ for i in 1 .. m.Groups.Count - 1 -> m.Groups.[i].Value ]
    else
        None

let bump (dict: Dictionary<string, int>) (key: string) =
    match dict.TryGetValue(key) with
    | true, v -> dict.[key] <- v + 1
    | false, _ -> dict.[key] <- 1

let sortedCounts (dict: Dictionary<string, int>) =
    dict |> Seq.map (fun kv -> kv.Key, kv.Value) |> Seq.sortBy (fun (k, c) -> (-c, k)) |> Seq.toList

let analyzeLines (lines: seq<string>) : BittersSummary =
    let mutable totalLines = 0L
    let profiles = ResizeArray<ProfileSample>()
    let probes = ResizeArray<FrameProbe>()
    let mutable lastPresent: PresentGpu option = None
    let shadersByKind = Dictionary<string, int>(StringComparer.Ordinal)
    let mutable shaderOkTotal = 0
    let mutable dxbcBytes = 0L
    let mutable spvWords = 0L
    let shaderFails = Dictionary<string, int>(StringComparer.Ordinal)
    let vkErrors = Dictionary<string, int>(StringComparer.Ordinal)
    let drawFails = Dictionary<string, int>(StringComparer.Ordinal)
    let csFails = Dictionary<string, int>(StringComparer.Ordinal)

    for raw in lines do
        totalLines <- totalLines + 1L
        let line = raw.TrimEnd('\r')
        if line.Contains("bitters-") then
            match line with
            | Rx Patterns.profile [ f; draw; ctx; map; upd; q; qBeg; qOk; gpu; winF; t3; pres; wait; fl ] ->
                profiles.Add {
                    Frame = int f
                    WindowFrames = max 1 (int winF)
                    DrawMs = int draw
                    CtxMs = int ctx
                    MapMs = int map
                    UpdMs = int upd
                    QueryMs = int q
                    QueryBeg = int qBeg
                    QueryOk = int qOk
                    GpuMs = int gpu
                    Tex3DUpd = int t3
                    PresMs = int pres
                    WaitMs = int wait
                    Flushes = int fl
                }
            | Rx Patterns.frameProbe [ f; w; h; fmt; luma; nb; br; b; fd; pb; pr ] ->
                probes.Add {
                    Frame = int f
                    Width = int w
                    Height = int h
                    Fmt = int fmt
                    MeanLuma = int luma
                    NonBlackPct = int nb
                    BrightPct = int br
                    Buckets = int b
                    FrameDraws = int fd
                    PassBegins = if String.IsNullOrEmpty(pb) then 0L else int64 pb
                    PassReuses = if String.IsNullOrEmpty(pr) then 0L else int64 pr
                }
            | Rx Patterns.presentGpu [ f; src; dst; draws; gpu; fl ] ->
                lastPresent <- Some {
                    Frame = int f
                    SrcSize = src
                    DstSize = dst
                    TotalDraws = int64 draws
                    GpuDraws = int64 gpu
                    Flushes = int64 fl
                }
            | Rx Patterns.shaderOk [ kind; len; words ] ->
                shaderOkTotal <- shaderOkTotal + 1
                dxbcBytes <- dxbcBytes + int64 len
                spvWords <- spvWords + int64 words
                bump shadersByKind kind
            | Rx Patterns.shaderFail [ err; stage; kind; op ] ->
                let opTag = if String.IsNullOrEmpty(op) then "" else $" op={op}"
                bump shaderFails $"{stage}/{kind}: {err}{opTag}"
            | Rx Patterns.vkErr [ fnName; res ] ->
                bump vkErrors $"{fnName} res={res}"
            | Rx Patterns.drawFail [ err ] ->
                bump drawFails err
            | Rx Patterns.csFail [ fnName; err ] ->
                bump csFails $"{fnName} err={err}"
            | _ -> ()

    {
        TotalLines = totalLines
        Profiles = Seq.toList profiles
        Probes = Seq.toList probes
        LastPresent = lastPresent
        ShadersByKind = sortedCounts shadersByKind
        ShaderOkTotal = shaderOkTotal
        ShaderDxbcBytes = dxbcBytes
        ShaderSpvWords = spvWords
        ShaderFailures = sortedCounts shaderFails
        VulkanErrors = sortedCounts vkErrors
        DrawFailures = sortedCounts drawFails
        DispatchFailures = sortedCounts csFails
    }

type ProfileAverages = {
    WindowCount: int
    TotalFrames: int
    AvgGpuMs: float
    MaxGpuMs: float
    AvgCpuMs: float
    AvgDrawMs: float
    AvgCtxMs: float
    AvgMapMs: float
    AvgUpdMs: float
    AvgQueryMs: float
    AvgPresMs: float
    AvgWaitMs: float
    AvgFlushesPerFrame: float
    EstGpuFps: float
    EstBoundFps: float
}

let computeAverages (samples: ProfileSample list) : ProfileAverages option =
    if samples.IsEmpty then None
    else
        let totalFrames = samples |> List.sumBy (fun s -> s.WindowFrames)
        let fTot = float (max 1 totalFrames)
        let sumF fn = samples |> List.sumBy (fun s -> float (fn s))
        let avgGpu = sumF (fun s -> s.GpuMs) / fTot
        let maxGpu = samples |> List.map (fun s -> float s.GpuMs / float s.WindowFrames) |> List.max
        let avgDraw = sumF (fun s -> s.DrawMs) / fTot
        let avgCtx = sumF (fun s -> s.CtxMs) / fTot
        let avgMap = sumF (fun s -> s.MapMs) / fTot
        let avgUpd = sumF (fun s -> s.UpdMs) / fTot
        let avgQ = sumF (fun s -> s.QueryMs) / fTot
        let avgPres = sumF (fun s -> s.PresMs) / fTot
        let avgWait = sumF (fun s -> s.WaitMs) / fTot
        let avgCpu = avgDraw + avgCtx + avgMap + avgUpd + avgQ + avgPres
        let lastFlushes = (List.last samples).Flushes
        let lastFrame = max 1 (List.last samples).Frame
        let flushesPerFrame = float lastFlushes / float lastFrame
        let estGpuFps = if avgGpu > 0.001 then 1000.0 / avgGpu else 0.0
        let boundMs = max avgGpu (avgCpu + avgWait)
        let estBoundFps = if boundMs > 0.001 then 1000.0 / boundMs else 0.0
        Some {
            WindowCount = samples.Length
            TotalFrames = totalFrames
            AvgGpuMs = avgGpu
            MaxGpuMs = maxGpu
            AvgCpuMs = avgCpu
            AvgDrawMs = avgDraw
            AvgCtxMs = avgCtx
            AvgMapMs = avgMap
            AvgUpdMs = avgUpd
            AvgQueryMs = avgQ
            AvgPresMs = avgPres
            AvgWaitMs = avgWait
            AvgFlushesPerFrame = flushesPerFrame
            EstGpuFps = estGpuFps
            EstBoundFps = estBoundFps
        }

let passReusePct (fp: FrameProbe) =
    let tot = fp.PassBegins + fp.PassReuses
    if tot > 0L then (float fp.PassReuses / float tot) * 100.0 else 0.0

let printReport (label: string) (s: BittersSummary) =
    printfn "bitters-triage  source=%s  lines=%d" label s.TotalLines

    match s.LastPresent with
    | Some p ->
        printfn "  Present:     #%d  %s->%s  draws=%d (gpu=%d)  flushes=%d"
            p.Frame p.SrcSize p.DstSize p.TotalDraws p.GpuDraws p.Flushes
    | None -> ()

    if s.ShaderOkTotal > 0 || not s.ShaderFailures.IsEmpty then
        let kinds = s.ShadersByKind |> List.map (fun (k, c) -> sprintf "%s=%d" k c) |> String.concat " "
        printfn "  Shaders:     ok=%d (%s)  failed=%d  dxbc=%.1f KiB -> spirv=%.1f KiB"
            s.ShaderOkTotal kinds
            (s.ShaderFailures |> List.sumBy snd)
            (float s.ShaderDxbcBytes / 1024.0)
            (float (s.ShaderSpvWords * 4L) / 1024.0)

    let errCount =
        (s.ShaderFailures |> List.sumBy snd)
        + (s.VulkanErrors |> List.sumBy snd)
        + (s.DrawFailures |> List.sumBy snd)
        + (s.DispatchFailures |> List.sumBy snd)
    if errCount > 0 then
        printfn "  GPU Errors:  shader=%d  vk=%d  draw=%d  dispatch=%d"
            (s.ShaderFailures |> List.sumBy snd)
            (s.VulkanErrors |> List.sumBy snd)
            (s.DrawFailures |> List.sumBy snd)
            (s.DispatchFailures |> List.sumBy snd)

    match computeAverages s.Profiles with
    | None ->
        printfn "\n  (No bitters-profile windows found; run with BITTERS_PROFILE=1 to capture timing windows.)"
    | Some avg ->
        printfn "\nTiming Summary (%d windows, %d frames):" avg.WindowCount avg.TotalFrames
        printfn "  GPU time:    %.2f ms/frame avg (%.2f ms/frame peak)  -> ~%.1f GPU FPS"
            avg.AvgGpuMs avg.MaxGpuMs avg.EstGpuFps
        printfn "  CPU time:    %.2f ms/frame avg (draw=%.2f ctx=%.2f map=%.2f upd=%.2f q=%.2f pres=%.2f)"
            avg.AvgCpuMs avg.AvgDrawMs avg.AvgCtxMs avg.AvgMapMs avg.AvgUpdMs avg.AvgQueryMs avg.AvgPresMs
        printfn "  Wait/Flush:  wait=%.2f ms/frame  flushes=%.2f/frame  est_bound=~%.1f FPS"
            avg.AvgWaitMs avg.AvgFlushesPerFrame avg.EstBoundFps

        printfn "\nPer-Window Breakdown (ms/frame):"
        printfn "  %-7s %5s %7s %7s %7s %6s %6s %6s %7s %7s"
            "Frame" "WinF" "GPU" "CPU" "Draw" "Ctx" "Map" "Qry" "GPUFPS" "QryOK%"
        for p in s.Profiles do
            let wf = float p.WindowFrames
            let gpuMs = float p.GpuMs / wf
            let drawMs = float p.DrawMs / wf
            let ctxMs = float p.CtxMs / wf
            let mapMs = float p.MapMs / wf
            let qMs = float p.QueryMs / wf
            let cpuMs = float (p.DrawMs + p.CtxMs + p.MapMs + p.UpdMs + p.QueryMs + p.PresMs) / wf
            let gpuFps = if gpuMs > 0.001 then 1000.0 / gpuMs else 0.0
            let qPct = if p.QueryBeg > 0 then (float p.QueryOk / float p.QueryBeg) * 100.0 else 100.0
            printfn "  #%-6d %5d %7.2f %7.2f %7.2f %6.2f %6.2f %6.2f %7.1f %6.1f%%"
                p.Frame p.WindowFrames gpuMs cpuMs drawMs ctxMs mapMs qMs gpuFps qPct

    if not s.Probes.IsEmpty then
        printfn "\nFrame Probes (%d samples):" s.Probes.Length
        printfn "  %-7s %-10s %5s %8s %7s %7s %7s %9s"
            "Frame" "Size" "Luma" "NonBlk%" "Brgt%" "Bckts" "Draws" "PassReuse"
        for fp in s.Probes do
            printfn "  #%-6d %-10s %5d %7d%% %6d%% %7d %7d %8.1f%%"
                fp.Frame (sprintf "%dx%d" fp.Width fp.Height)
                fp.MeanLuma fp.NonBlackPct fp.BrightPct fp.Buckets fp.FrameDraws (passReusePct fp)

    let dumpErrs title (items: (string * int) list) =
        if not items.IsEmpty then
            printfn "\n%s:" title
            for (k, c) in items |> List.truncate 15 do
                printfn "  %6dx  %s" c k
    dumpErrs "Shader Compilation Failures" s.ShaderFailures
    dumpErrs "Vulkan Errors" s.VulkanErrors
    dumpErrs "Draw Failures" s.DrawFailures
    dumpErrs "Compute Dispatch Failures" s.DispatchFailures

let printCompare (beforeLabel: string) (before: BittersSummary) (afterLabel: string) (after: BittersSummary) =
    printfn "bitters-triage [COMPARE]"
    printfn "  Before: %s" beforeLabel
    printfn "  After:  %s" afterLabel

    let pctDelta (a: float) (b: float) =
        if Math.Abs(a) < 1e-6 then "n/a"
        else sprintf "%+.1f%%" (((b - a) / a) * 100.0)

    match computeAverages before.Profiles, computeAverages after.Profiles with
    | Some ba, Some aa ->
        printfn "\nMetric (ms/frame lower is better):"
        let row (name: string) (bv: float) (av: float) (lowerBetter: bool) =
            let tag =
                if abs (av - bv) < 0.05 then "="
                elif (lowerBetter && av < bv) || (not lowerBetter && av > bv) then "BETTER"
                else "WORSE"
            printfn "  %-18s %8.2f -> %8.2f  (%7s)  %s" name bv av (pctDelta bv av) tag
        row "GPU ms/frame" ba.AvgGpuMs aa.AvgGpuMs true
        row "CPU ms/frame" ba.AvgCpuMs aa.AvgCpuMs true
        row "  draw ms/frame" ba.AvgDrawMs aa.AvgDrawMs true
        row "  ctx ms/frame" ba.AvgCtxMs aa.AvgCtxMs true
        row "  map ms/frame" ba.AvgMapMs aa.AvgMapMs true
        row "  query ms/frame" ba.AvgQueryMs aa.AvgQueryMs true
        row "  wait ms/frame" ba.AvgWaitMs aa.AvgWaitMs true
        row "Flushes/frame" ba.AvgFlushesPerFrame aa.AvgFlushesPerFrame true
        row "Est GPU FPS" ba.EstGpuFps aa.EstGpuFps false
    | _ ->
        printfn "\n  (Timing comparison unavailable: one or both logs lack bitters-profile lines.)"

    match List.tryLast before.Probes, List.tryLast after.Probes with
    | Some bp, Some ap ->
        printfn "\nLast Frame Probe:"
        printfn "  Mean luma:     %d -> %d" bp.MeanLuma ap.MeanLuma
        printfn "  Non-black %%:   %d%% -> %d%%" bp.NonBlackPct ap.NonBlackPct
        printfn "  Color buckets: %d -> %d" bp.Buckets ap.Buckets
        printfn "  Pass reuse %%:  %.1f%% -> %.1f%%" (passReusePct bp) (passReusePct ap)
        if bp.MeanLuma > 0 && ap.MeanLuma = 0 then
            printfn "  WARNING: possible black-screen regression (mean_luma dropped to 0)"
    | _ -> ()

let printJson (s: BittersSummary) =
    let avg = computeAverages s.Profiles
    let lastProbe = List.tryLast s.Probes
    printfn "{"
    printfn "  \"total_lines\": %d," s.TotalLines
    printfn "  \"profile_windows\": %d," s.Profiles.Length
    printfn "  \"shaders_ok\": %d," s.ShaderOkTotal
    printfn "  \"shader_failures\": %d," (s.ShaderFailures |> List.sumBy snd)
    printfn "  \"vulkan_errors\": %d," (s.VulkanErrors |> List.sumBy snd)
    printfn "  \"draw_failures\": %d," (s.DrawFailures |> List.sumBy snd)
    match avg with
    | Some a ->
        printfn "  \"avg_gpu_ms\": %.3f," a.AvgGpuMs
        printfn "  \"avg_cpu_ms\": %.3f," a.AvgCpuMs
        printfn "  \"avg_flushes_per_frame\": %.3f," a.AvgFlushesPerFrame
        printfn "  \"est_gpu_fps\": %.2f," a.EstGpuFps
    | None ->
        printfn "  \"avg_gpu_ms\": null,"
    match lastProbe with
    | Some fp ->
        printfn "  \"last_probe\": {\"frame\": %d, \"mean_luma\": %d, \"nonblack_pct\": %d, \"buckets\": %d, \"pass_reuse_pct\": %.2f}"
            fp.Frame fp.MeanLuma fp.NonBlackPct fp.Buckets (passReusePct fp)
    | None ->
        printfn "  \"last_probe\": null"
    printfn "}"

let runSelfTest () =
    let sampleA = [
        "bitters-shader: ok kind=vertex len=1024 spv_words=512"
        "bitters-shader: ok kind=pixel len=2048 spv_words=1024"
        "bitters-frame-probe #960: 1920x1080 fmt=24 mean_luma=32 nonblack_pct=81 bright_pct=29 buckets=124 frame_draws=2610 pass_begins=50000 pass_reuses=450000"
        "bitters-profile #960: draw=360ms ctx=600ms map=60ms upd=12ms q=24ms(beg=1000 ok=1000 z=900 nz=100 e0=0 ovf=0 ssub=950 scur=1000) gpu=1200ms(120) t3upd=4 pres=12ms wait=0ms flushes=960"
        "bitters-present-gpu #960: 1920x1080->1920x1080 draws=700000 gpu=700000 flushes=960"
    ]
    let sampleB = [
        "bitters-profile #960: draw=240ms ctx=360ms map=48ms upd=12ms q=12ms(beg=1000 ok=990 ssub=950 scur=1000) gpu=600ms(120) t3upd=4 pres=12ms wait=0ms flushes=480"
        "bitters-frame-probe #960: 1920x1080 fmt=24 mean_luma=33 nonblack_pct=82 bright_pct=30 buckets=126 frame_draws=2610 pass_begins=40000 pass_reuses=460000"
    ]
    let a = analyzeLines sampleA
    let b = analyzeLines sampleB
    let assertEq name actual expected =
        if actual <> expected then failwithf "self-test failed (%s): got %A, expected %A" name actual expected

    assertEq "shaders_ok" a.ShaderOkTotal 2
    assertEq "profiles_a" a.Profiles.Length 1
    assertEq "profiles_b" b.Profiles.Length 1
    let avA = (computeAverages a.Profiles).Value
    let avB = (computeAverages b.Profiles).Value
    assertEq "gpu_ms_a" (Math.Round(avA.AvgGpuMs, 2)) 10.0
    assertEq "gpu_ms_b" (Math.Round(avB.AvgGpuMs, 2)) 5.0
    assertEq "gpu_fps_b" (Math.Round(avB.EstGpuFps, 1)) 200.0
    assertEq "pass_reuse_a" (Math.Round(passReusePct a.Probes.Head, 1)) 90.0
    printfn "bitters-triage self-test: PASS"

let printUsage () =
    eprintfn "Usage:"
    eprintfn "  dotnet fsi tools/bitters-triage.fsx [--json] <logfile | ->"
    eprintfn "  dotnet fsi tools/bitters-triage.fsx --compare <before.log> <after.log>"
    eprintfn "  dotnet fsi tools/bitters-triage.fsx --self-test"

let readStdinLines () : seq<string> =
    seq {
        let mutable line = Console.ReadLine()
        while not (isNull line) do
            yield line
            line <- Console.ReadLine()
    }

let loadSource (path: string) =
    if path = "-" then
        readStdinLines () |> analyzeLines
    else
        if not (File.Exists(path)) then
            eprintfn "bitters-triage: file not found: %s" path
            exit 1
        File.ReadLines(path) |> analyzeLines

let main (args: string[]) =
    match args with
    | [| "-h" |] | [| "--help" |] -> printUsage (); exit 0
    | [| "--self-test" |] -> runSelfTest (); exit 0
    | [| "--compare"; beforePath; afterPath |] ->
        let before = loadSource beforePath
        let after = loadSource afterPath
        printCompare beforePath before afterPath after
    | [| "--json"; path |] | [| path; "--json" |] ->
        loadSource path |> printJson
    | [| path |] when not (path.StartsWith("-") && path <> "-") ->
        let label = if path = "-" then "<stdin>" else path
        loadSource path |> printReport label
    | _ ->
        printUsage ()
        exit 2

fsi.CommandLineArgs |> Array.skip 1 |> main
