using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using CoreGraphics;
using Foundation;
using NsoPlatform;
using UIKit;

namespace NsoIosApp
{
    public sealed class IosRenderBackend : INsoPlatformBackend
    {
        private readonly string _resRoot;
        private readonly string _rmsRoot;
        private readonly Func<UIViewController> _vcProvider;

        private readonly Dictionary<string, NsoNativeTexture> _texCache = new();
        private readonly Dictionary<string, UIImage> _sheetUiCache = new();
        private readonly Dictionary<string, CGImage> _cropCache = new();
        private readonly Dictionary<string, UIFont> _fontCache = new();

        private CGContext _ctx;
        private int _rotationDepth;

        public int ScreenWidth { get; private set; }
        public int ScreenHeight { get; private set; }
        public string DeviceId { get; }

        public IosRenderBackend(int screenWidth, int screenHeight, Func<UIViewController> vcProvider)
        {
            ScreenWidth = global::System.Math.Max(640, screenWidth);
            ScreenHeight = global::System.Math.Max(480, screenHeight);
            _vcProvider = vcProvider;

            string bundlePath = NSBundle.MainBundle.ResourcePath ?? "";
            _resRoot = Path.Combine(bundlePath, "nso_res");

            string docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            _rmsRoot = Path.Combine(docs, "nso_rms");
            Directory.CreateDirectory(_rmsRoot);

            DeviceId = UIDevice.CurrentDevice.IdentifierForVendor?.AsString() ?? "NSO-IOS-ORIG";
        }

        public void UpdateResolution(int w, int h)
        {
            ScreenWidth = global::System.Math.Max(640, w);
            ScreenHeight = global::System.Math.Max(480, h);
        }

        public void BeginFrame(CGContext ctx, nfloat viewW, nfloat viewH)
        {
            _ctx = ctx;
            _rotationDepth = 0;
            if (_ctx == null) return;
            _ctx.SaveState();
            _ctx.InterpolationQuality = CGInterpolationQuality.Medium;
            _ctx.ScaleCTM(viewW / (nfloat)ScreenWidth, viewH / (nfloat)ScreenHeight);
        }

        public void EndFrame()
        {
            if (_ctx == null) return;
            while (_rotationDepth > 0)
            {
                _ctx.RestoreState();
                _rotationDepth--;
            }
            _ctx.RestoreState();
            _ctx = null;
        }

        // MARK: - Asset Loading

        public byte[] LoadRawAsset(string resourcePath)
        {
            string p = NsoResourcePathMapper.ResolveRawFile(_resRoot, resourcePath);
            if (p != null && File.Exists(p))
            {
                return File.ReadAllBytes(p);
            }
            return Array.Empty<byte>();
        }

        private CGImage LoadSheet(string relPath)
        {
            if (_sheetUiCache.TryGetValue(relPath, out var cachedUi)) return cachedUi.CGImage;
            string full = Path.Combine(_resRoot, relPath.Replace('/', Path.DirectorySeparatorChar));
            if (!File.Exists(full)) return null;
            var ui = UIImage.FromFile(full);
            if (ui?.CGImage != null)
            {
                _sheetUiCache[relPath] = ui;
                return ui.CGImage;
            }
            return null;
        }

        private static unsafe CGImage ScaleCgImage(CGImage src, int targetW, int targetH)
        {
            if (src == null || targetW <= 0 || targetH <= 0) return src;
            var buf = new byte[targetW * targetH * 4];
            fixed (byte* ptr = buf)
            {
                using var cs = CGColorSpace.CreateDeviceRGB();
                using var bctx = new CGBitmapContext((IntPtr)ptr, targetW, targetH, 8, targetW * 4, cs, CGImageAlphaInfo.PremultipliedLast);
                bctx.InterpolationQuality = CGInterpolationQuality.Medium;
                bctx.DrawImage(new CGRect(0, 0, targetW, targetH), src);
                return bctx.ToImage();
            }
        }

        private CGImage SliceTile(int tid, int idx1Based)
        {
            int z = idx1Based - 1;
            if (z < 0) return null;
            if (tid >= 1 && tid <= 4)
            {
                var cgA = LoadSheet($"t/{tid}a.png");
                if (cgA != null && cgA.Width > 0)
                {
                    int step = (int)cgA.Width;
                    int countA = (int)cgA.Height / step;
                    if (z < countA)
                    {
                        return cgA.WithImageInRect(new CGRect(0, z * step, step, step));
                    }
                    var cgB = LoadSheet($"t/{tid}b.png");
                    if (cgB != null && cgB.Width > 0)
                    {
                        int stepB = (int)cgB.Width;
                        int y = (z - countA) * stepB;
                        if (y >= 0 && y + stepB <= (int)cgB.Height)
                        {
                            return cgB.WithImageInRect(new CGRect(0, y, stepB, stepB));
                        }
                    }
                }
            }
            var cgFallback = LoadSheet($"t/{tid}.png");
            if (cgFallback != null && cgFallback.Width > 0)
            {
                int step = (int)cgFallback.Width;
                int y = z * step;
                if (y >= 0 && y + step <= (int)cgFallback.Height)
                {
                    var sub = cgFallback.WithImageInRect(new CGRect(0, y, step, step));
                    return step < 96 ? ScaleCgImage(sub, 96, 96) : sub;
                }
            }
            return null;
        }

        private CGImage SliceMiniTile(int tid, int idx1Based)
        {
            int z = idx1Based - 1;
            if (z < 0) return null;
            int targetMini = global::TileMap.miniSize * global::mGraphics.zoomLevel; // 2 * 4 = 8
            var cg = LoadSheet($"t/mini_{tid}.png");
            if (cg != null && cg.Width > 0)
            {
                int sz = (int)cg.Width;
                int y = z * sz;
                if (y >= 0 && y + sz <= (int)cg.Height)
                {
                    var sub = cg.WithImageInRect(new CGRect(0, y, sz, sz));
                    return (sz != targetMini) ? ScaleCgImage(sub, targetMini, targetMini) : sub;
                }
            }
            return null;
        }

        public NsoNativeTexture LoadTextureAsset(string resourcePath)
        {
            if (string.IsNullOrEmpty(resourcePath)) return null;
            if (_texCache.TryGetValue(resourcePath, out var cached)) return cached;

            var r = NsoResourcePathMapper.ResolveTexture(_resRoot, resourcePath);
            CGImage cg = null;

            if (r.Kind == NsoAssetKind.TileSlice)
            {
                cg = SliceTile(r.TileId, r.TileIndex1Based);
            }
            else if (r.Kind == NsoAssetKind.MiniSlice)
            {
                cg = SliceMiniTile(r.TileId, r.TileIndex1Based);
            }
            else if (r.Kind == NsoAssetKind.File && File.Exists(r.FilePath))
            {
                using var ui = UIImage.FromFile(r.FilePath);
                cg = ui?.CGImage;
                if (cg != null && r.TargetScale > 1)
                {
                    cg = ScaleCgImage(cg, (int)cg.Width * r.TargetScale, (int)cg.Height * r.TargetScale);
                }
            }

            if (cg == null) return null;
            var tex = new NsoNativeTexture((int)cg.Width, (int)cg.Height, cg);
            if (_texCache.Count < 1400)
            {
                _texCache[resourcePath] = tex;
            }
            return tex;
        }

        public NsoNativeTexture DecodeTextureBytes(byte[] bytes)
        {
            if (bytes == null || bytes.Length == 0) return null;
            try
            {
                using var data = NSData.FromArray(bytes);
                using var ui = UIImage.LoadFromData(data);
                var cg = ui?.CGImage;
                if (cg == null) return null;
                return new NsoNativeTexture((int)cg.Width, (int)cg.Height, cg);
            }
            catch
            {
                return null;
            }
        }

        public unsafe NsoNativeTexture CreateTextureFromRgba(int width, int height, byte[] rgba)
        {
            if (width <= 0 || height <= 0 || rgba == null || rgba.Length < width * height * 4) return null;
            fixed (byte* ptr = rgba)
            {
                using var cs = CGColorSpace.CreateDeviceRGB();
                using var bctx = new CGBitmapContext((IntPtr)ptr, width, height, 8, width * 4, cs, CGImageAlphaInfo.PremultipliedLast);
                var cg = bctx.ToImage();
                return cg != null ? new NsoNativeTexture(width, height, cg) : null;
            }
        }

        public unsafe byte[] ReadTextureRgba(NsoNativeTexture tex)
        {
            if (tex?.Handle is not CGImage cg) return new byte[global::System.Math.Max(1, (tex?.Width ?? 1) * (tex?.Height ?? 1) * 4)];
            int w = (int)cg.Width;
            int h = (int)cg.Height;
            var buf = new byte[w * h * 4];
            fixed (byte* ptr = buf)
            {
                using var cs = CGColorSpace.CreateDeviceRGB();
                using var bctx = new CGBitmapContext((IntPtr)ptr, w, h, 8, w * 4, cs, CGImageAlphaInfo.PremultipliedLast);
                bctx.DrawImage(new CGRect(0, 0, w, h), cg);
            }
            return buf;
        }

        // MARK: - CoreGraphics Drawing

        public void BeginGroup(float x, float y, float w, float h)
        {
            if (_ctx == null) return;
            _ctx.SaveState();
            _ctx.ClipToRect(new CGRect(x, y, w, h));
            _ctx.TranslateCTM(x, y);
        }

        public void EndGroup()
        {
            _ctx?.RestoreState();
        }

        public void PushRotation(float angleDeg, float pivotX, float pivotY)
        {
            if (_ctx == null) return;
            _ctx.SaveState();
            _rotationDepth++;
            _ctx.TranslateCTM(pivotX, pivotY);
            _ctx.RotateCTM((nfloat)(angleDeg * global::System.Math.PI / 180.0));
            _ctx.TranslateCTM(-pivotX, -pivotY);
        }

        public void ResetTransform()
        {
            if (_ctx == null) return;
            while (_rotationDepth > 0)
            {
                _ctx.RestoreState();
                _rotationDepth--;
            }
        }

        public void FillSolidRect(float x, float y, float w, float h, float r, float g, float b, float a)
        {
            if (_ctx == null || w <= 0f || h <= 0f) return;
            _ctx.SetFillColor(r, g, b, a);
            _ctx.FillRect(new CGRect(x, y, w, h));
        }

        public void DrawTexture(NsoNativeTexture tex, float dx, float dy, float dw, float dh, float sx, float sy, float sw, float sh)
        {
            if (_ctx == null || tex?.Handle is not CGImage fullCg) return;
            float rw = global::System.Math.Abs(dw);
            float rh = global::System.Math.Abs(dh);
            if (rw < 0.5f || rh < 0.5f) return;

            CGImage drawCg = fullCg;
            int isx = global::System.Math.Max(0, (int)global::System.Math.Round(sx));
            int isy = global::System.Math.Max(0, (int)global::System.Math.Round(sy));
            int isw = global::System.Math.Min((int)fullCg.Width - isx, (int)global::System.Math.Round(sw));
            int ish = global::System.Math.Min((int)fullCg.Height - isy, (int)global::System.Math.Round(sh));

            if (isw <= 0 || ish <= 0) return;

            if (isx != 0 || isy != 0 || isw != (int)fullCg.Width || ish != (int)fullCg.Height)
            {
                string ck = $"{((IntPtr)fullCg.Handle).ToInt64()}_{isx}_{isy}_{isw}_{ish}";
                if (!_cropCache.TryGetValue(ck, out drawCg))
                {
                    if (_cropCache.Count > 700) _cropCache.Clear();
                    drawCg = fullCg.WithImageInRect(new CGRect(isx, isy, isw, ish));
                    if (drawCg == null) return;
                    _cropCache[ck] = drawCg;
                }
            }

            float rx = dw < 0f ? dx + dw : dx;
            float ry = dh < 0f ? dy + dh : dy;

            _ctx.SaveState();
            _ctx.TranslateCTM(rx + (dw < 0f ? rw : 0f), ry + (dh < 0f ? 0f : rh));
            _ctx.ScaleCTM(dw < 0f ? -1f : 1f, dh < 0f ? 1f : -1f);
            _ctx.DrawImage(new CGRect(0, 0, rw, rh), drawCg);
            _ctx.RestoreState();
        }

        private UIFont GetFont(string key, float sizePx, bool bold)
        {
            string fk = $"{key}_{(int)sizePx}_{(bold ? 1 : 0)}";
            if (_fontCache.TryGetValue(fk, out var f)) return f;
            float pt = global::System.Math.Max(8f, sizePx);
            f = bold ? UIFont.BoldSystemFontOfSize(pt) : UIFont.SystemFontOfSize(pt);
            _fontCache[fk] = f;
            return f;
        }

        public void DrawText(string text, float x, float y, float w, float h, string fontName, float fontSizePx, bool bold, int align, float r, float g, float b, float a)
        {
            if (_ctx == null || string.IsNullOrEmpty(text)) return;
            var font = GetFont(fontName, fontSizePx, bold);
            using var ns = new NSString(text);
            using var para = new NSMutableParagraphStyle
            {
                Alignment = align == 1 ? UITextAlignment.Right : (align == 2 ? UITextAlignment.Center : UITextAlignment.Left)
            };
            var rect = new CGRect(x, y, global::System.Math.Max(10f, w), global::System.Math.Max(fontSizePx * 1.6f, h));

            // Crisp dark drop shadow for readability over bright sky/maps
            if (r + g + b > 0.35f)
            {
                var shAttrs = new UIStringAttributes
                {
                    Font = font,
                    ForegroundColor = UIColor.FromRGBA((nfloat)0f, (nfloat)0f, (nfloat)0f, (nfloat)(0.78f * a)),
                    ParagraphStyle = para
                };
                ns.DrawString(new CGRect(rect.X + 2, rect.Y + 2, rect.Width, rect.Height), shAttrs);
            }

            var attrs = new UIStringAttributes
            {
                Font = font,
                ForegroundColor = UIColor.FromRGBA((nfloat)r, (nfloat)g, (nfloat)b, (nfloat)a),
                ParagraphStyle = para
            };
            ns.DrawString(rect, attrs);
        }

        public void MeasureText(string text, string fontName, float fontSizePx, bool bold, out float width, out float height)
        {
            if (string.IsNullOrEmpty(text))
            {
                width = 0f;
                height = fontSizePx * 1.18f;
                return;
            }
            var font = GetFont(fontName, fontSizePx, bold);
            using var ns = new NSString(text);
            var attrs = new UIStringAttributes { Font = font };
            var sz = ns.GetSizeUsingAttributes(attrs);
            width = (float)sz.Width;
            height = (float)sz.Height;
        }

        // MARK: - RMS File Persistence

        private string RmsFilePath(string key)
        {
            string safe = Convert.ToHexString(System.Text.Encoding.UTF8.GetBytes(key ?? "empty"));
            return Path.Combine(_rmsRoot, safe + ".rms");
        }

        public string GetPref(string key)
        {
            try
            {
                string p = RmsFilePath(key);
                return File.Exists(p) ? File.ReadAllText(p) : "";
            }
            catch { return ""; }
        }

        public void SetPref(string key, string value)
        {
            try
            {
                File.WriteAllText(RmsFilePath(key), value ?? "");
            }
            catch { }
        }

        public void DeletePref(string key)
        {
            try
            {
                string p = RmsFilePath(key);
                if (File.Exists(p)) File.Delete(p);
            }
            catch { }
        }

        public void DeleteAllPrefs()
        {
            try
            {
                if (Directory.Exists(_rmsRoot))
                {
                    foreach (var f in Directory.GetFiles(_rmsRoot))
                    {
                        File.Delete(f);
                    }
                }
            }
            catch { }
        }

        // MARK: - Native iOS Keyboard & URL

        public void OpenKeyboard(string initialText, bool isPassword, bool isNumber, string placeholder, Action<string, bool> onDone)
        {
            NSRunLoop.Main.BeginInvokeOnMainThread(() =>
            {
                var vc = _vcProvider?.Invoke();
                if (vc == null)
                {
                    onDone?.Invoke(initialText ?? "", false);
                    return;
                }
                string title = string.IsNullOrWhiteSpace(placeholder) ? "Nhập nội dung" : placeholder;
                var alert = UIAlertController.Create(title, null, UIAlertControllerStyle.Alert);
                alert.AddTextField(tf =>
                {
                    tf.Text = initialText ?? "";
                    tf.Placeholder = placeholder ?? "";
                    tf.SecureTextEntry = isPassword;
                    tf.KeyboardType = isNumber ? UIKeyboardType.NumberPad : UIKeyboardType.Default;
                    tf.AutocorrectionType = UITextAutocorrectionType.No;
                    tf.AutocapitalizationType = UITextAutocapitalizationType.None;
                });
                alert.AddAction(UIAlertAction.Create("Hủy", UIAlertActionStyle.Cancel, _ =>
                {
                    onDone?.Invoke(initialText ?? "", false);
                }));
                alert.AddAction(UIAlertAction.Create("OK", UIAlertActionStyle.Default, _ =>
                {
                    string val = alert.TextFields != null && alert.TextFields.Length > 0 ? (alert.TextFields[0].Text ?? "") : "";
                    onDone?.Invoke(val, true);
                }));
                vc.PresentViewController(alert, true, null);
            });
        }

        public void OpenUrl(string url)
        {
            if (string.IsNullOrWhiteSpace(url)) return;
            NSRunLoop.Main.BeginInvokeOnMainThread(() =>
            {
                var nsUrl = NSUrl.FromString(url);
                if (nsUrl != null)
                {
                    UIApplication.SharedApplication.OpenUrl(nsUrl, new UIApplicationOpenUrlOptions(), null);
                }
            });
        }

        public void Log(string level, string message)
        {
            Console.WriteLine($"[NSO/{level}] {message}");
        }
    }
}
