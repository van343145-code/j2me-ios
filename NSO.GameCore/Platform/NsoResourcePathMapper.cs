using System;
using System.IO;
using System.Text.RegularExpressions;

namespace NsoPlatform
{
    public enum NsoAssetKind
    {
        File,
        TileSlice,
        MiniSlice,
        Missing
    }

    public readonly struct NsoResolvedAsset
    {
        public readonly NsoAssetKind Kind;
        public readonly string FilePath;
        public readonly int TileId;
        public readonly int TileIndex1Based;
        public readonly int TargetScale; // 1 = keep native, 4 = upscale 1x asset to 4x

        public NsoResolvedAsset(NsoAssetKind kind, string filePath, int tileId = 0, int tileIndex1Based = 0, int targetScale = 1)
        {
            Kind = kind;
            FilePath = filePath;
            TileId = tileId;
            TileIndex1Based = tileIndex1Based;
            TargetScale = targetScale;
        }
    }

    /// <summary>
    /// Maps every Unity `Resources.Load(...)` path from the 164 original TeaMobi iOS C# files
    /// onto our bundled 552 official 4x Retina iOS HD asset files (`nso_res/`).
    /// </summary>
    public static class NsoResourcePathMapper
    {
        private static readonly Regex TileRx = new Regex(@"^t/tile(\d+)/(\d+)$", RegexOptions.Compiled | RegexOptions.IgnoreCase);
        private static readonly Regex MiniRx = new Regex(@"^t/mini(\d+)/(\d+)$", RegexOptions.Compiled | RegexOptions.IgnoreCase);

        public static string StripUnityPrefix(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return "";
            string p = raw.Replace('\\', '/').TrimStart('/');
            if (p.StartsWith("res/", StringComparison.OrdinalIgnoreCase))
            {
                p = p.Substring(4);
            }
            if (p.Length >= 3 && (p[0] == 'x' || p[0] == 'X') && char.IsDigit(p[1]) && p[2] == '/')
            {
                p = p.Substring(3);
            }
            p = p.TrimStart('/');
            if (p.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
            {
                p = p.Substring(0, p.Length - 4);
            }
            return p;
        }

        public static string ResolveRawFile(string resRoot, string unityPath)
        {
            string rel = StripUnityPrefix(unityPath);
            if (rel.Equals("agent", StringComparison.OrdinalIgnoreCase))
                return Path.Combine(resRoot, "agent.txt");
            if (rel.Equals("provider", StringComparison.OrdinalIgnoreCase))
                return Path.Combine(resRoot, "provider.txt");
            if (rel.StartsWith("map/", StringComparison.OrdinalIgnoreCase))
            {
                string mapId = rel.Substring(4);
                string p = Path.Combine(resRoot, "maps", mapId);
                if (File.Exists(p)) return p;
            }
            string direct = Path.Combine(resRoot, rel.Replace('/', Path.DirectorySeparatorChar));
            if (File.Exists(direct)) return direct;
            string withTxt = direct + ".txt";
            if (File.Exists(withTxt)) return withTxt;
            return null;
        }

        public static NsoResolvedAsset ResolveTexture(string resRoot, string unityPath)
        {
            string rel = StripUnityPrefix(unityPath);
            if (string.IsNullOrEmpty(rel))
                return new NsoResolvedAsset(NsoAssetKind.Missing, null);

            // 1. Dynamic 96x96 tile slice (`/t/tile1/22` -> slice from `t/1a.png` / `t/1b.png`)
            var tm = TileRx.Match(rel);
            if (tm.Success)
            {
                int tid = int.Parse(tm.Groups[1].Value);
                int idx = int.Parse(tm.Groups[2].Value);
                return new NsoResolvedAsset(NsoAssetKind.TileSlice, resRoot, tid, idx);
            }

            // 2. Dynamic 8x8 minimap tile slice (`/t/mini1/22` -> slice from `t/mini_1.png`)
            var mm = MiniRx.Match(rel);
            if (mm.Success)
            {
                int tid = int.Parse(mm.Groups[1].Value);
                int idx = int.Parse(mm.Groups[2].Value);
                return new NsoResolvedAsset(NsoAssetKind.MiniSlice, resRoot, tid, idx);
            }

            // 3. Exact Logo aliases (`/tt` & `/tt1` -> 4x HD `hd/tt.png`)
            if (rel.Equals("tt", StringComparison.OrdinalIgnoreCase) || rel.Equals("tt1", StringComparison.OrdinalIgnoreCase))
            {
                string hdLogo = Path.Combine(resRoot, "hd", "tt.png");
                if (File.Exists(hdLogo)) return new NsoResolvedAsset(NsoAssetKind.File, hdLogo);
            }

            // 4. Direct match `<resRoot>/<rel>.png`
            string directPng = Path.Combine(resRoot, rel.Replace('/', Path.DirectorySeparatorChar) + ".png");
            if (File.Exists(directPng))
            {
                int scale = Needs4xUpscale(rel) ? 4 : 1;
                return new NsoResolvedAsset(NsoAssetKind.File, directPng, targetScale: scale);
            }

            // 5. Cross-folder fallbacks (e.g. `/u/select` -> `hd/select.png`, `/u/x` -> `hd/x.png`, `/u/wpt1` -> `u/wpt1.png`)
            string leaf = rel.Contains('/') ? rel.Substring(rel.LastIndexOf('/') + 1) : rel;
            foreach (string sub in new[] { "hd", "u", "e", "eff", "bg", "img", "t" })
            {
                string alt = Path.Combine(resRoot, sub, leaf + ".png");
                if (File.Exists(alt))
                {
                    int scale = Needs4xUpscale(sub + "/" + leaf) ? 4 : 1;
                    return new NsoResolvedAsset(NsoAssetKind.File, alt, targetScale: scale);
                }
            }

            // 6. Bundled effectdata fallback (`/eff_auto/...`)
            if (rel.StartsWith("eff_auto/", StringComparison.OrdinalIgnoreCase))
            {
                string e0 = Path.Combine(resRoot, "eff", "g10.png");
                if (File.Exists(e0)) return new NsoResolvedAsset(NsoAssetKind.File, e0);
            }

            return new NsoResolvedAsset(NsoAssetKind.Missing, null);
        }

        private static bool Needs4xUpscale(string relLower)
        {
            string r = relLower.ToLowerInvariant();
            // These few legacy JAR assets are 1x while all 548 core iOS assets are already 4x HD!
            return r == "t/wts" || r == "t/wts1" || r == "t/uwt" || r == "bg/bg111" || r == "bg/bg314" || r == "hd/transparent";
        }
    }
}
