using System;

namespace NsoPlatform
{
    public sealed class NsoNativeTexture
    {
        public int Width { get; }
        public int Height { get; }
        public object Handle { get; }

        public NsoNativeTexture(int width, int height, object handle)
        {
            Width = width;
            Height = height;
            Handle = handle;
        }
    }

    public interface INsoPlatformBackend
    {
        int ScreenWidth { get; }
        int ScreenHeight { get; }
        string DeviceId { get; }

        byte[] LoadRawAsset(string resourcePath);
        NsoNativeTexture LoadTextureAsset(string resourcePath);
        NsoNativeTexture DecodeTextureBytes(byte[] bytes);
        NsoNativeTexture CreateTextureFromRgba(int width, int height, byte[] rgba);
        byte[] ReadTextureRgba(NsoNativeTexture tex);

        void BeginGroup(float x, float y, float w, float h);
        void EndGroup();
        void PushRotation(float angleDeg, float pivotX, float pivotY);
        void ResetTransform();
        void FillSolidRect(float x, float y, float w, float h, float r, float g, float b, float a);
        void DrawTexture(NsoNativeTexture tex, float dx, float dy, float dw, float dh, float sx, float sy, float sw, float sh);
        void DrawText(string text, float x, float y, float w, float h, string fontName, float fontSizePx, bool bold, int align, float r, float g, float b, float a);
        void MeasureText(string text, string fontName, float fontSizePx, bool bold, out float width, out float height);

        string GetPref(string key);
        void SetPref(string key, string value);
        void DeletePref(string key);
        void DeleteAllPrefs();

        void OpenKeyboard(string initialText, bool isPassword, bool isNumber, string placeholder, Action<string, bool> onDone);
        void OpenUrl(string url);
        void Log(string level, string message);
    }

    public static class NsoHost
    {
        public static INsoPlatformBackend Backend { get; set; }

        public static void EnsureBackend()
        {
            if (Backend == null)
            {
                throw new InvalidOperationException("NsoHost.Backend must be initialized before booting Ninja School.");
            }
        }
    }
}
