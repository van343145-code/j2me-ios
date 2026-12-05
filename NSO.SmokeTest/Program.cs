using System;
using System.Collections.Generic;
using System.IO;
using NsoPlatform;

internal sealed class HeadlessTestBackend : INsoPlatformBackend
{
    private readonly string _resRoot;
    private readonly Dictionary<string, string> _prefs = new();
    public readonly List<string> MissingTextures = new();
    public readonly List<string> MissingRaw = new();
    public readonly List<string> Errors = new();
    public int DrawTexCalls;
    public int FillRectCalls;
    public int DrawTextCalls;

    public HeadlessTestBackend(string resRoot) { _resRoot = resRoot; }

    public int ScreenWidth => 1680;
    public int ScreenHeight => 1048;
    public string DeviceId => "TEST-DEVICE";

    private static (int w, int h) ReadPngDims(string path)
    {
        using var fs = File.OpenRead(path);
        var buf = new byte[24];
        if (fs.Read(buf, 0, 24) < 24) return (32, 32);
        int w = (buf[16] << 24) | (buf[17] << 16) | (buf[18] << 8) | buf[19];
        int h = (buf[20] << 24) | (buf[21] << 16) | (buf[22] << 8) | buf[23];
        return (System.Math.Max(1, w), System.Math.Max(1, h));
    }

    public byte[] LoadRawAsset(string resourcePath)
    {
        string p = NsoResourcePathMapper.ResolveRawFile(_resRoot, resourcePath);
        if (p == null) { MissingRaw.Add(resourcePath); return Array.Empty<byte>(); }
        return File.ReadAllBytes(p);
    }

    public NsoNativeTexture LoadTextureAsset(string resourcePath)
    {
        var r = NsoResourcePathMapper.ResolveTexture(_resRoot, resourcePath);
        if (r.Kind == NsoAssetKind.TileSlice) return new NsoNativeTexture(96, 96, resourcePath);
        if (r.Kind == NsoAssetKind.MiniSlice) return new NsoNativeTexture(8, 8, resourcePath);
        if (r.Kind == NsoAssetKind.File && File.Exists(r.FilePath))
        {
            var (w, h) = ReadPngDims(r.FilePath);
            return new NsoNativeTexture(w * r.TargetScale, h * r.TargetScale, r.FilePath);
        }
        MissingTextures.Add(resourcePath);
        return null;
    }

    public NsoNativeTexture DecodeTextureBytes(byte[] bytes) => new NsoNativeTexture(32, 32, "dyn");
    public NsoNativeTexture CreateTextureFromRgba(int width, int height, byte[] rgba) => new NsoNativeTexture(width, height, rgba);
    public byte[] ReadTextureRgba(NsoNativeTexture tex) => new byte[System.Math.Max(1, tex.Width * tex.Height * 4)];

    public void BeginGroup(float x, float y, float w, float h) { }
    public void EndGroup() { }
    public void PushRotation(float angleDeg, float pivotX, float pivotY) { }
    public void ResetTransform() { }
    public void FillSolidRect(float x, float y, float w, float h, float r, float g, float b, float a) => FillRectCalls++;
    public void DrawTexture(NsoNativeTexture tex, float dx, float dy, float dw, float dh, float sx, float sy, float sw, float sh) => DrawTexCalls++;
    public void DrawText(string text, float x, float y, float w, float h, string fontName, float fontSizePx, bool bold, int align, float r, float g, float b, float a) => DrawTextCalls++;
    public void MeasureText(string text, string fontName, float fontSizePx, bool bold, out float width, out float height)
    {
        width = (text?.Length ?? 0) * fontSizePx * 0.52f;
        height = fontSizePx * 1.15f;
    }

    public string GetPref(string key) => _prefs.TryGetValue(key, out var v) ? v : "";
    public void SetPref(string key, string value) => _prefs[key] = value;
    public void DeletePref(string key) => _prefs.Remove(key);
    public void DeleteAllPrefs() => _prefs.Clear();
    public void OpenKeyboard(string initialText, bool isPassword, bool isNumber, string placeholder, Action<string, bool> onDone) => onDone?.Invoke(initialText, true);
    public void OpenUrl(string url) { }
    public void Log(string level, string message)
    {
        if (level == "ERR") Errors.Add(message);
    }
}

internal static class Program
{
    private static int Main()
    {
        string resRoot = @"c:\Users\Admin\Documents\Codex\NSO-iOS-Original\NSO.iOS\Resources\nso_res";
        var backend = new HeadlessTestBackend(resRoot);
        NsoHost.Backend = backend;

        Console.WriteLine("1. Booting ALL 164 original TeaMobi iOS C# files...");
        global::Main.BootNative();
        Console.WriteLine($"   zoomLevel={mGraphics.zoomLevel}, GameCanvas={GameCanvas.w}x{GameCanvas.h}, servers={GameMidlet.nameServer?.Length}");

        // Step through SplashScr -> LanguageScr -> SelectServerScr -> LoginScr!
        LanguageScr.saveLanguageID(0);
        for (int i = 0; i < 20; i++)
        {
            global::Main.TickLogic();
            global::Main.PaintFrame();
        }
        Console.WriteLine($"   After 20 ticks: currentScreen={GameCanvas.currentScreen?.GetType().Name}");

        // Switch to LoginScr and paint!
        GameCanvas.loginScr.switchToMe();
        for (int i = 0; i < 5; i++)
        {
            global::Main.TickLogic();
            global::Main.PaintFrame();
        }
        Console.WriteLine($"   LoginScr active: currentScreen={GameCanvas.currentScreen?.GetType().Name}");

        // Load real Map 10 (Làng Kojin) & TileMap + MiniMap + Paint GameScr!
        TileMap.mapID = 10;
        TileMap.tileID = 1;
        TileMap.bgID = 0;
        TileMap.loadMapFromResource(10);
        TileMap.loadMap(1);
        GameScr.gI().switchToMe();
        for (int i = 0; i < 5; i++)
        {
            global::Main.TickLogic();
            global::Main.PaintFrame();
        }
        Console.WriteLine($"   GameScr Kojin Map 10 ({TileMap.tmw}x{TileMap.tmh}): draws tex={backend.DrawTexCalls} rect={backend.FillRectCalls} text={backend.DrawTextCalls}");

        // Test 0 FPS Hide-UI mode!
        int before = backend.DrawTexCalls;
        global::Main.HideGameUI = true;
        global::Main.TickLogic();
        global::Main.PaintFrame();
        if (backend.DrawTexCalls != before)
            throw new Exception("HideGameUI failed to suppress PaintFrame!");
        Console.WriteLine("   0 FPS HideGameUI verified: 0 draw calls while TickLogic ran cleanly!");

        // Verify QLTK bridge & server resolution & telemetry snapshot!
        if (NsoQltkBridge.ResolveServerIndex("Kunai") != 0 || NsoQltkBridge.ResolveServerIndex("SV2") != 1 || NsoQltkBridge.ResolveServerIndex("12") != 11)
            throw new Exception("QLTK ResolveServerIndex failed!");
        for (int i = 0; i < 4; i++) global::Main.TickLogic();
        var snap = NsoQltkBridge.GetSnapshot();
        if (!snap.HideGameUI || snap.MapId != 10 || snap.ScreenName != "GameScr")
            throw new Exception($"QLTK Snapshot mismatch: hide={snap.HideGameUI} map={snap.MapId} scr={snap.ScreenName}");
        Console.WriteLine($"   QLTK Bridge verified: ver={GameMidlet.VERSION}, sv={snap.ServerName}, map={snap.MapId}, scr={snap.ScreenName}, hide={snap.HideGameUI}, logs={snap.RecentLogs.Length}");

        Console.WriteLine($"   Missing textures ({backend.MissingTextures.Count}): {string.Join(", ", backend.MissingTextures)}");
        Console.WriteLine($"   Missing raw ({backend.MissingRaw.Count}): {string.Join(", ", backend.MissingRaw)}");
        Console.WriteLine($"   Errors ({backend.Errors.Count}):");
        foreach (var e in backend.Errors) Console.WriteLine("     ERR: " + e);

        Session_ME.gI().close();
        bool ok = backend.MissingTextures.Count == 0 && backend.MissingRaw.Count == 0;
        Console.WriteLine(ok ? "SMOKE TEST: PASS" : "SMOKE TEST: FAIL");
        Environment.Exit(ok ? 0 : 1);
        return 0;
    }
}
