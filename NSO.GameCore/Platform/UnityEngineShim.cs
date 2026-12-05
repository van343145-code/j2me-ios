using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net.Http;
using System.Text;
using NsoPlatform;

namespace UnityEngine
{
    public enum RuntimePlatform
    {
        OSXEditor = 0,
        OSXPlayer = 1,
        WindowsPlayer = 2,
        IPhonePlayer = 8,
        Android = 11
    }

    public enum ScreenOrientation
    {
        Unknown = 0,
        Portrait = 1,
        PortraitUpsideDown = 2,
        LandscapeLeft = 3,
        LandscapeRight = 4,
        AutoRotation = 5
    }

    public enum iPhoneGeneration
    {
        Unknown = 0,
        iPhone = 1,
        iPhone3G = 2,
        iPhone3GS = 3,
        iPodTouch1Gen = 4,
        iPodTouch2Gen = 5,
        iPodTouch3Gen = 6,
        iPad1Gen = 7,
        iPhone4 = 8,
        iPodTouch4Gen = 9,
        iPad2Gen = 10,
        iPhone4S = 11,
        iPhone5 = 12,
        iPhoneUnknown = 100
    }

    public static class iPhoneSettings
    {
        public static iPhoneGeneration generation = iPhoneGeneration.iPhoneUnknown;
    }

    public static class SystemInfo
    {
        public static string deviceUniqueIdentifier => NsoHost.Backend?.DeviceId ?? "NSO-IOS-DEVICE-0001";
        public static string operatingSystem => "iPhone OS 17.0";
    }

    public static class Application
    {
        public static RuntimePlatform platform = RuntimePlatform.IPhonePlayer;
        public static bool runInBackground = true;
        public static int targetFrameRate = 30;
        public static string persistentDataPath = "";

        public static void OpenURL(string url) => NsoHost.Backend?.OpenUrl(url);
        public static void Quit() { }
    }

    public static class Screen
    {
        public static int width => NsoHost.Backend?.ScreenWidth ?? 1680;
        public static int height => NsoHost.Backend?.ScreenHeight ?? 1040;
        public static bool fullScreen = true;
        public static ScreenOrientation orientation = ScreenOrientation.LandscapeLeft;

        public static void SetResolution(int w, int h, bool fullscreen) { }
    }

    public static class Time
    {
        private static readonly Stopwatch _sw = Stopwatch.StartNew();
        public static float time => (float)_sw.Elapsed.TotalSeconds;
        public static float deltaTime => 1f / 30f;
    }

    public static class Debug
    {
        public static void Log(object msg) => NsoHost.Backend?.Log("INFO", msg?.ToString() ?? "");
        public static void LogWarning(object msg) => NsoHost.Backend?.Log("WARN", msg?.ToString() ?? "");
        public static void LogError(object msg) => NsoHost.Backend?.Log("ERR", msg?.ToString() ?? "");
    }

    public static class Mathf
    {
        public static float Atan(float f) => (float)System.Math.Atan(f);
        public static float Atan2(float y, float x) => (float)System.Math.Atan2(y, x);
        public static float Ceil(float f) => (float)System.Math.Ceiling(f);
        public static float Floor(float f) => (float)System.Math.Floor(f);
        public static float Abs(float f) => System.Math.Abs(f);
        public static float Sqrt(float f) => (float)System.Math.Sqrt(f);
        public static float Sin(float f) => (float)System.Math.Sin(f);
        public static float Cos(float f) => (float)System.Math.Cos(f);
        public static int Clamp(int v, int min, int max) => v < min ? min : (v > max ? max : v);
        public static float Clamp(float v, float min, float max) => v < min ? min : (v > max ? max : v);
    }

    public struct Color
    {
        public float r, g, b, a;

        public Color(float r, float g, float b) : this(r, g, b, 1f) { }
        public Color(float r, float g, float b, float a)
        {
            this.r = r;
            this.g = g;
            this.b = b;
            this.a = a > 1f ? (a / 255f) : a;
        }

        public static Color white => new Color(1f, 1f, 1f, 1f);
        public static Color black => new Color(0f, 0f, 0f, 1f);
        public static Color red => new Color(1f, 0f, 0f, 1f);
        public static Color green => new Color(0f, 1f, 0f, 1f);
        public static Color blue => new Color(0f, 0f, 1f, 1f);
        public static Color yellow => new Color(1f, 0.92f, 0.016f, 1f);
        public static Color gray => new Color(0.5f, 0.5f, 0.5f, 1f);
        public static Color grey => gray;
        public static Color clear => new Color(0f, 0f, 0f, 0f);
        public static Color cyan => new Color(0f, 1f, 1f, 1f);
    }

    public struct Vector2
    {
        public float x, y;
        public Vector2(float x, float y) { this.x = x; this.y = y; }
        public float magnitude => (float)System.Math.Sqrt(x * x + y * y);
        public static Vector2 zero => new Vector2(0f, 0f);
        public static Vector2 operator +(Vector2 a, Vector2 b) => new Vector2(a.x + b.x, a.y + b.y);
        public static Vector2 operator -(Vector2 a, Vector2 b) => new Vector2(a.x - b.x, a.y - b.y);
        public static Vector2 operator *(Vector2 a, float d) => new Vector2(a.x * d, a.y * d);
    }

    public struct Vector3
    {
        public float x, y, z;
        public Vector3(float x, float y, float z) { this.x = x; this.y = y; this.z = z; }
        public Vector3(float x, float y) : this(x, y, 0f) { }
        public static Vector3 zero => new Vector3(0f, 0f, 0f);
        public static Vector3 one => new Vector3(1f, 1f, 1f);
        public static Vector3 operator *(Vector3 a, float d) => new Vector3(a.x * d, a.y * d, a.z * d);
    }

    public struct Quaternion
    {
        public float x, y, z, w;
        public static Quaternion identity => new Quaternion { x = 0, y = 0, z = 0, w = 1 };
    }

    public struct Matrix4x4
    {
        public float m00, m11, m22, m33;
        public static Matrix4x4 identity => new Matrix4x4 { m00 = 1, m11 = 1, m22 = 1, m33 = 1 };
        public void SetTRS(Vector3 pos, Quaternion q, Vector3 s) { m00 = s.x; m11 = s.y; m22 = s.z; m33 = 1f; }
        public static Matrix4x4 operator *(Matrix4x4 a, Matrix4x4 b) => a;
    }

    public struct Rect
    {
        public float x, y, width, height;
        public Rect(float x, float y, float width, float height)
        {
            this.x = x;
            this.y = y;
            this.width = width;
            this.height = height;
        }
        public float xMin => x;
        public float yMin => y;
        public float xMax => x + width;
        public float yMax => y + height;
    }

    public enum FilterMode { Point = 0, Bilinear = 1, Trilinear = 2 }
    public enum TextureWrapMode { Repeat = 0, Clamp = 1 }

    public class Object
    {
        public string name = "";
        public static void Destroy(Object obj) { }
        public static void DestroyImmediate(Object obj) { }
    }

    public class Texture : Object
    {
        public int width;
        public int height;
        public int anisoLevel;
        public FilterMode filterMode;
        public float mipMapBias;
        public TextureWrapMode wrapMode;
        public NsoNativeTexture Native;
    }

    public class Texture2D : Texture
    {
        private byte[] _rgba;
        private bool _isSolid1x1;
        private Color _solidColor;

        public Texture2D(int w, int h)
        {
            width = System.Math.Max(1, w);
            height = System.Math.Max(1, h);
        }

        public Texture2D(NsoNativeTexture native)
        {
            Native = native;
            width = native?.Width ?? 1;
            height = native?.Height ?? 1;
        }

        public bool IsSolid1x1 => _isSolid1x1;
        public Color SolidColor => _solidColor;

        public bool LoadImage(byte[] data)
        {
            if (data == null || data.Length == 0 || NsoHost.Backend == null) return false;
            var nat = NsoHost.Backend.DecodeTextureBytes(data);
            if (nat == null) return false;
            Native = nat;
            width = nat.Width;
            height = nat.Height;
            _rgba = null;
            _isSolid1x1 = false;
            return true;
        }

        private void EnsureRgba()
        {
            if (_rgba != null) return;
            if (Native != null && NsoHost.Backend != null)
            {
                _rgba = NsoHost.Backend.ReadTextureRgba(Native);
            }
            if (_rgba == null || _rgba.Length != width * height * 4)
            {
                _rgba = new byte[width * height * 4];
            }
        }

        public void SetPixel(int x, int y, Color color)
        {
            if (width == 1 && height == 1 && x == 0 && y == 0)
            {
                _isSolid1x1 = true;
                _solidColor = color;
                return;
            }
            EnsureRgba();
            if (x < 0 || x >= width || y < 0 || y >= height) return;
            // Unity SetPixel is bottom-up (y=0 is bottom row)
            int destY = height - 1 - y;
            int idx = (destY * width + x) * 4;
            _rgba[idx] = (byte)Mathf.Clamp((int)(color.r * 255f), 0, 255);
            _rgba[idx + 1] = (byte)Mathf.Clamp((int)(color.g * 255f), 0, 255);
            _rgba[idx + 2] = (byte)Mathf.Clamp((int)(color.b * 255f), 0, 255);
            _rgba[idx + 3] = (byte)Mathf.Clamp((int)(color.a * 255f), 0, 255);
            _isSolid1x1 = false;
        }

        public Color GetPixel(int x, int y)
        {
            if (_isSolid1x1) return _solidColor;
            EnsureRgba();
            if (x < 0 || x >= width || y < 0 || y >= height) return Color.clear;
            int srcY = height - 1 - y;
            int idx = (srcY * width + x) * 4;
            return new Color(_rgba[idx] / 255f, _rgba[idx + 1] / 255f, _rgba[idx + 2] / 255f, _rgba[idx + 3] / 255f);
        }

        public Color[] GetPixels() => GetPixels(0, 0, width, height);

        public Color[] GetPixels(int x, int y, int blockWidth, int blockHeight)
        {
            EnsureRgba();
            var result = new Color[System.Math.Max(0, blockWidth * blockHeight)];
            int k = 0;
            for (int row = 0; row < blockHeight; row++)
            {
                int srcY = height - 1 - (y + row);
                for (int col = 0; col < blockWidth; col++)
                {
                    int sx = x + col;
                    if (sx >= 0 && sx < width && srcY >= 0 && srcY < height)
                    {
                        int idx = (srcY * width + sx) * 4;
                        result[k] = new Color(_rgba[idx] / 255f, _rgba[idx + 1] / 255f, _rgba[idx + 2] / 255f, _rgba[idx + 3] / 255f);
                    }
                    k++;
                }
            }
            return result;
        }

        public void SetPixels(int x, int y, int blockWidth, int blockHeight, Color[] colors)
        {
            if (colors == null) return;
            EnsureRgba();
            _isSolid1x1 = false;
            int k = 0;
            for (int row = 0; row < blockHeight; row++)
            {
                int destY = height - 1 - (y + row);
                for (int col = 0; col < blockWidth; col++)
                {
                    if (k >= colors.Length) return;
                    int dx = x + col;
                    if (dx >= 0 && dx < width && destY >= 0 && destY < height)
                    {
                        var c = colors[k];
                        int idx = (destY * width + dx) * 4;
                        _rgba[idx] = (byte)Mathf.Clamp((int)(c.r * 255f), 0, 255);
                        _rgba[idx + 1] = (byte)Mathf.Clamp((int)(c.g * 255f), 0, 255);
                        _rgba[idx + 2] = (byte)Mathf.Clamp((int)(c.b * 255f), 0, 255);
                        _rgba[idx + 3] = (byte)Mathf.Clamp((int)(c.a * 255f), 0, 255);
                    }
                    k++;
                }
            }
        }

        public void Apply()
        {
            if (_isSolid1x1) return;
            if (_rgba != null && NsoHost.Backend != null)
            {
                Native = NsoHost.Backend.CreateTextureFromRgba(width, height, _rgba);
            }
        }
    }

    public class TextAsset : Object
    {
        public byte[] bytes { get; }
        public string text { get; }
        public TextAsset(byte[] data)
        {
            bytes = data ?? Array.Empty<byte>();
            text = Encoding.UTF8.GetString(bytes);
        }
        public TextAsset(string s)
        {
            text = s ?? "";
            bytes = Encoding.UTF8.GetBytes(text);
        }
    }

    public class Font : Object
    {
        public string FontKey { get; }
        public float BaseLogicalSize { get; }
        public bool IsBold { get; }

        public Font(string key, float baseLogicalSize, bool bold)
        {
            FontKey = key;
            BaseLogicalSize = baseLogicalSize;
            IsBold = bold;
        }
    }

    public class AudioClip : Object { }

    public class Component : Object
    {
        public T GetComponent<T>() where T : Component, new() => new T();
    }

    public class Camera : Component
    {
        public Color backgroundColor = Color.black;
    }

    public class Transform : Component
    {
        public Vector3 position;
    }

    public class AudioListener : Component
    {
        public static float volume = 1f;
    }

    public class AudioSource : Component
    {
        public AudioClip clip;
        public float volume = 1f;
        public bool loop;
        public bool isPlaying;
        public void Play() { }
        public void Pause() { }
        public void Stop() { }
        public void PlayOneShot(AudioClip c, float vol = 1f) { }
    }

    public class GameObject : Object
    {
        public Transform transform = new Transform();
        public GameObject() { }
        public GameObject(string n) { name = n; }
        public static GameObject Find(string n) => new GameObject(n);
        public T GetComponent<T>() where T : Component, new() => new T();
        public T AddComponent<T>() where T : Component, new() => new T();
    }

    public class WaitForSeconds
    {
        public float seconds;
        public WaitForSeconds(float s) { seconds = s; }
    }

    public class MonoBehaviour : Component
    {
        public bool useGUILayout = false;
        public object StartCoroutine(System.Collections.IEnumerator routine) => null;
    }

    public static class Resources
    {
        public static Object Load(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            // Font lookup (`res/x4/normalFont0..5`)
            if (path.Contains("normalFont"))
            {
                string key = path.Substring(path.LastIndexOf('/') + 1);
                return key switch
                {
                    "normalFont0" => new Font(key, 9.5f, true),   // small numbers
                    "normalFont1" => new Font(key, 10.5f, false), // tahoma_7
                    "normalFont2" => new Font(key, 11.0f, false), // default gI
                    "normalFont3" => new Font(key, 11.5f, true),  // tahoma_7b / tahoma_8b
                    "normalFont4" => new Font(key, 12.0f, true),  // numberb
                    "normalFont5" => new Font(key, 15.0f, true),  // bigNumber
                    _ => new Font(key, 11.0f, false)
                };
            }
            var nat = NsoHost.Backend?.LoadTextureAsset(path);
            return nat != null ? new Texture2D(nat) : null;
        }

        public static Object Load(string path, Type systemType)
        {
            if (systemType == typeof(TextAsset))
            {
                var bytes = NsoHost.Backend?.LoadRawAsset(path);
                return bytes != null ? new TextAsset(bytes) : new TextAsset(Array.Empty<byte>());
            }
            if (systemType == typeof(AudioClip))
            {
                return null;
            }
            return Load(path);
        }

        public static void UnloadUnusedAssets() { }
    }

    public enum TextAnchor
    {
        UpperLeft = 0,
        UpperCenter = 1,
        UpperRight = 2,
        MiddleLeft = 3,
        MiddleCenter = 4,
        MiddleRight = 5,
        LowerLeft = 6,
        LowerCenter = 7,
        LowerRight = 8
    }

    public class GUIStyleState
    {
        public Color textColor = Color.white;
    }

    public class GUIContent
    {
        public string text;
        public GUIContent(string text) { this.text = text ?? ""; }
    }

    public class GUIStyle
    {
        public Font font;
        public TextAnchor alignment = TextAnchor.UpperLeft;
        public GUIStyleState normal = new GUIStyleState();

        public GUIStyle() { }
        public GUIStyle(GUIStyle other)
        {
            if (other != null)
            {
                font = other.font;
                alignment = other.alignment;
                normal.textColor = other.normal.textColor;
            }
        }

        public Vector2 CalcSize(GUIContent content)
        {
            string s = content?.text ?? "";
            if (NsoHost.Backend == null) return new Vector2(s.Length * 7f * mGraphics.zoomLevel, 12f * mGraphics.zoomLevel);
            float sz = (font?.BaseLogicalSize ?? 11f) * mGraphics.zoomLevel;
            NsoHost.Backend.MeasureText(s, font?.FontKey ?? "normalFont2", sz, font?.IsBold ?? false, out float w, out float h);
            return new Vector2(w, h);
        }
    }

    public class GUISkin
    {
        public GUIStyle label = new GUIStyle();
    }

    public static class GUIUtility
    {
        public static void RotateAroundPivot(float angle, Vector2 pivotPoint)
        {
            NsoHost.Backend?.PushRotation(angle, pivotPoint.x, pivotPoint.y);
        }
    }

    public static class GUI
    {
        public static GUISkin skin = new GUISkin();
        private static Matrix4x4 _matrix = Matrix4x4.identity;
        public static Matrix4x4 matrix
        {
            get => _matrix;
            set
            {
                _matrix = value;
                NsoHost.Backend?.ResetTransform();
            }
        }

        public static void BeginGroup(Rect position)
        {
            NsoHost.Backend?.BeginGroup(position.x, position.y, position.width, position.height);
        }

        public static void EndGroup()
        {
            NsoHost.Backend?.EndGroup();
        }

        public static void DrawTexture(Rect position, Texture image)
        {
            if (image == null || NsoHost.Backend == null) return;
            if (image is Texture2D t2 && t2.IsSolid1x1)
            {
                var c = t2.SolidColor;
                NsoHost.Backend.FillSolidRect(position.x, position.y, position.width, position.height, c.r, c.g, c.b, c.a);
                return;
            }
            if (image.Native != null)
            {
                NsoHost.Backend.DrawTexture(image.Native, position.x, position.y, position.width, position.height, 0, 0, image.width, image.height);
            }
        }

        public static void Label(Rect position, string text, GUIStyle style)
        {
            if (string.IsNullOrEmpty(text) || NsoHost.Backend == null) return;
            var f = style?.font;
            float sz = (f?.BaseLogicalSize ?? 11f) * mGraphics.zoomLevel;
            var c = style?.normal?.textColor ?? Color.white;
            int align = (style?.alignment == TextAnchor.UpperRight) ? 1 : ((style?.alignment == TextAnchor.UpperCenter) ? 2 : 0);
            NsoHost.Backend.DrawText(text, position.x, position.y, position.width, position.height, f?.FontKey ?? "normalFont2", sz, f?.IsBold ?? false, align, c.r, c.g, c.b, c.a);
        }
    }

    public static class Graphics
    {
        public static void DrawTexture(Rect screenRect, Texture texture)
        {
            GUI.DrawTexture(screenRect, texture);
        }

        public static void DrawTexture(Rect screenRect, Texture texture, Rect sourceRect, int leftBorder, int rightBorder, int topBorder, int bottomBorder)
        {
            if (texture == null || NsoHost.Backend == null) return;
            if (texture is Texture2D t2 && t2.IsSolid1x1)
            {
                var c = t2.SolidColor;
                NsoHost.Backend.FillSolidRect(screenRect.x, screenRect.y, screenRect.width, screenRect.height, c.r, c.g, c.b, c.a);
                return;
            }
            if (texture.Native == null) return;
            float sx = sourceRect.x * texture.width;
            float sw = sourceRect.width * texture.width;
            float sh = sourceRect.height * texture.height;
            float sy = texture.height - (sourceRect.y * texture.height) - sh;
            NsoHost.Backend.DrawTexture(texture.Native, screenRect.x, screenRect.y, screenRect.width, screenRect.height, sx, sy, sw, sh);
        }
    }

    public static class PlayerPrefs
    {
        public static string GetString(string key, string defaultValue = "")
        {
            return NsoHost.Backend?.GetPref(key) ?? defaultValue;
        }
        public static void SetString(string key, string value)
        {
            NsoHost.Backend?.SetPref(key, value ?? "");
        }
        public static void DeleteKey(string key)
        {
            NsoHost.Backend?.DeletePref(key);
        }
        public static void DeleteAll()
        {
            NsoHost.Backend?.DeleteAllPrefs();
        }
    }

    public enum EventType { Repaint = 0, KeyDown = 1, KeyUp = 2, Layout = 3 }

    public enum KeyCode
    {
        None = 0, A = 97, B = 98, C = 99, D = 100, E = 101, F = 102, G = 103, H = 104, I = 105,
        J = 106, K = 107, L = 108, M = 109, N = 110, O = 111, P = 112, Q = 113, R = 114, S = 115,
        T = 116, U = 117, V = 118, W = 119, X = 120, Y = 121, Z = 122,
        Alpha0 = 48, Alpha1 = 49, Alpha2 = 50, Alpha3 = 51, Alpha4 = 52, Alpha5 = 53, Alpha6 = 54, Alpha7 = 55, Alpha8 = 56, Alpha9 = 57,
        Space = 32, F1 = 282, F2 = 283, Equals = 61, Minus = 45, F3 = 284, UpArrow = 273, DownArrow = 274,
        LeftArrow = 276, RightArrow = 275, Backspace = 8, Return = 13, Period = 46, At = 64, Tab = 9,
        Keypad0 = 256, Keypad1 = 257, Keypad2 = 258, Keypad3 = 259, Keypad4 = 260,
        Keypad5 = 261, Keypad6 = 262, Keypad7 = 263, Keypad8 = 264, Keypad9 = 265,
        Escape = 27
    }

    public class Event
    {
        public static Event current = new Event();
        public EventType type = EventType.Repaint;
        public KeyCode keyCode = KeyCode.None;
    }

    public static class Input
    {
        public static Vector3 mousePosition;
        public static bool anyKeyDown;
        public static LocationService location = new LocationService();
        public static bool GetMouseButtonDown(int button) => false;
        public static bool GetMouseButton(int button) => false;
        public static bool GetMouseButtonUp(int button) => false;
    }

    public enum LocationServiceStatus { Stopped = 0, Initializing = 1, Running = 2, Failed = 3 }

    public class LocationInfo
    {
        public float latitude;
        public float longitude;
    }

    public class LocationService
    {
        public bool isEnabledByUser => false;
        public LocationServiceStatus status => LocationServiceStatus.Stopped;
        public LocationInfo lastData => new LocationInfo();
        public void Start() { }
        public void Start(float desiredAccuracyInMeters, float updateDistanceInMeters) { }
        public void Stop() { }
    }

    public enum TouchScreenKeyboardType
    {
        Default = 0,
        ASCIICapable = 1,
        NumberPad = 4
    }

    public class TouchScreenKeyboard
    {
        public static bool hideInput;
        public string text = "";
        public bool done;
        public bool active;

        public static TouchScreenKeyboard Open(string text, TouchScreenKeyboardType keyboardType, bool b1, bool b2, bool secure, bool b3, string textPlaceholder)
        {
            var kb = new TouchScreenKeyboard { text = text ?? "", done = false, active = true };
            if (NsoHost.Backend != null)
            {
                NsoHost.Backend.OpenKeyboard(
                    text ?? "",
                    secure,
                    keyboardType == TouchScreenKeyboardType.NumberPad,
                    textPlaceholder ?? "",
                    (result, submitted) =>
                    {
                        kb.text = result ?? "";
                        kb.active = false;
                        kb.done = true;
                    }
                );
            }
            else
            {
                kb.active = false;
                kb.done = true;
            }
            return kb;
        }
    }

    public class WWW
    {
        public bool isDone { get; private set; }
        public string text { get; private set; } = "";
        public string error { get; private set; }

        public WWW(string url)
        {
            try
            {
                using var hc = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
                text = hc.GetStringAsync(url).GetAwaiter().GetResult();
            }
            catch (Exception ex)
            {
                error = ex.Message;
                text = "";
            }
            isDone = true;
        }
    }
}
