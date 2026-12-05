using System;
using CoreAnimation;
using CoreGraphics;
using Foundation;
using NsoPlatform;
using UIKit;

namespace NsoIosApp
{
    public sealed class NsoGameView : UIView
    {
        private readonly IosRenderBackend _backend;

        public NsoGameView(CGRect frame, IosRenderBackend backend) : base(frame)
        {
            _backend = backend;
            Opaque = true;
            BackgroundColor = UIColor.Black;
            MultipleTouchEnabled = false;
            ContentScaleFactor = UIScreen.MainScreen.Scale;
        }

        public override void Draw(CGRect rect)
        {
            if (global::Main.HideGameUI) return;
            var ctx = UIGraphics.GetCurrentContext();
            if (ctx == null) return;
            _backend.BeginFrame(ctx, Bounds.Width, Bounds.Height);
            global::Main.PaintFrame();
            _backend.EndFrame();
        }

        private (float px, float py) ToGamePixels(UITouch touch)
        {
            var pt = touch.LocationInView(this);
            float scaleX = Bounds.Width > 0 ? _backend.ScreenWidth / (float)Bounds.Width : 1f;
            float scaleY = Bounds.Height > 0 ? _backend.ScreenHeight / (float)Bounds.Height : 1f;
            return ((float)pt.X * scaleX, (float)pt.Y * scaleY);
        }

        public override void TouchesBegan(NSSet touches, UIEvent evt)
        {
            if (touches.AnyObject is UITouch t)
            {
                var (px, py) = ToGamePixels(t);
                global::Main.OnPointerDown(px, py);
            }
        }

        public override void TouchesMoved(NSSet touches, UIEvent evt)
        {
            if (touches.AnyObject is UITouch t)
            {
                var (px, py) = ToGamePixels(t);
                global::Main.OnPointerMove(px, py);
            }
        }

        public override void TouchesEnded(NSSet touches, UIEvent evt)
        {
            if (touches.AnyObject is UITouch t)
            {
                var (px, py) = ToGamePixels(t);
                global::Main.OnPointerUp(px, py);
            }
        }

        public override void TouchesCancelled(NSSet touches, UIEvent evt)
        {
            if (touches.AnyObject is UITouch t)
            {
                var (px, py) = ToGamePixels(t);
                global::Main.OnPointerUp(px, py);
            }
        }
    }

    public sealed class NsoGameViewController : UIViewController
    {
        private IosRenderBackend _backend;
        private NsoGameView _gameView;
        private CADisplayLink _displayLink;
        private NSTimer _logicTimer;
        private NSTimer _oledStatusTimer;

        private UIButton _hideUiButton;
        private UIView _oledOverlay;
        private UILabel _oledInfoLabel;
        private bool _booted;

        public override bool PrefersStatusBarHidden() => true;
        public override UIInterfaceOrientationMask GetSupportedInterfaceOrientations() => UIInterfaceOrientationMask.Landscape;

        public override void ViewDidLoad()
        {
            base.ViewDidLoad();
            View.BackgroundColor = UIColor.Black;
            UIApplication.SharedApplication.IdleTimerDisabled = true;
            BackgroundAudioKeeper.Shared.SetEnabled(true);
        }

        public override void ViewDidLayoutSubviews()
        {
            base.ViewDidLayoutSubviews();
            if (!_booted && View.Bounds.Width > 0 && View.Bounds.Height > 0)
            {
                _booted = true;
                BootEngine();
            }
            if (_gameView != null)
            {
                _gameView.Frame = View.Bounds;
            }
            if (_hideUiButton != null)
            {
                nfloat btnW = 112;
                nfloat btnH = 26;
                _hideUiButton.Frame = new CGRect((View.Bounds.Width - btnW) / 2, 6, btnW, btnH);
            }
            if (_oledOverlay != null)
            {
                _oledOverlay.Frame = View.Bounds;
            }
        }

        private void BootEngine()
        {
            // Compute exact iPhone aspect-matched 4x Retina HD pixel canvas (`mGraphics.zoomLevel == 4` guaranteed!)
            double w = global::System.Math.Max((double)View.Bounds.Width, (double)View.Bounds.Height);
            double h = global::System.Math.Min((double)View.Bounds.Width, (double)View.Bounds.Height);
            double aspect = h > 0 ? (w / h) : (16.0 / 9.0);
            int logicalH = 270;
            int logicalW = global::System.Math.Max(420, (int)global::System.Math.Round(logicalH * aspect));
            int pxW = logicalW * 4;
            int pxH = logicalH * 4;

            _backend = new IosRenderBackend(pxW, pxH, () => this);
            NsoHost.Backend = _backend;

            // Default Vietnamese language on first launch so it goes straight to SelectServerScr -> LoginScr!
            if (global::LanguageScr.loadLanguageID() < 0)
            {
                global::LanguageScr.saveLanguageID(0);
            }

            global::Main.BootNative();

            _gameView = new NsoGameView(View.Bounds, _backend);
            View.AddSubview(_gameView);

            // Compact floating top-center [Ẩn UI · 0 FPS] toggle button
            _hideUiButton = UIButton.FromType(UIButtonType.System);
            _hideUiButton.SetTitle("Ẩn UI · 0 FPS", UIControlState.Normal);
            _hideUiButton.SetTitleColor(UIColor.FromRGB((byte)255, (byte)232, (byte)86), UIControlState.Normal);
            _hideUiButton.TitleLabel.Font = UIFont.BoldSystemFontOfSize(11);
            _hideUiButton.BackgroundColor = UIColor.FromRGBA((byte)60, (byte)20, (byte)0, (byte)215);
            _hideUiButton.Layer.CornerRadius = 6;
            _hideUiButton.Layer.BorderWidth = 1;
            _hideUiButton.Layer.BorderColor = UIColor.FromRGB((byte)214, (byte)168, (byte)96).CGColor;
            _hideUiButton.TouchUpInside += (_, _) => SetHideGameUI(true);
            View.AddSubview(_hideUiButton);

            BuildOledOverlay();

            // 1. Continuous 30Hz Logic & Network Timer (runs EVEN WHEN UI is hidden at 0 FPS!)
            _logicTimer = NSTimer.CreateRepeatingScheduledTimer(1.0 / 30.0, _ =>
            {
                global::Main.TickLogic();
            });
            NSRunLoop.Main.AddTimer(_logicTimer, NSRunLoopMode.Common);

            // 2. CADisplayLink (30 FPS GPU Render — PAUSED to 0.0 FPS when HideGameUI is enabled!)
            _displayLink = CADisplayLink.Create(() =>
            {
                if (!global::Main.HideGameUI)
                {
                    _gameView?.SetNeedsDisplay();
                }
            });
            _displayLink.PreferredFramesPerSecond = 30;
            _displayLink.AddToRunLoop(NSRunLoop.Main, NSRunLoopMode.Common);
        }

        private void BuildOledOverlay()
        {
            _oledOverlay = new UIView(View.Bounds)
            {
                BackgroundColor = UIColor.Black,
                Hidden = true
            };

            var stack = new UIStackView
            {
                Axis = UILayoutConstraintAxis.Vertical,
                Alignment = UIStackViewAlignment.Center,
                Spacing = 12,
                TranslatesAutoresizingMaskIntoConstraints = false
            };

            var title = new UILabel
            {
                Text = "ĐÃ ẨN UI XEM GAME · 0 FPS GPU",
                TextColor = UIColor.FromRGB((byte)255, (byte)232, (byte)86),
                Font = UIFont.BoldSystemFontOfSize(16),
                TextAlignment = UITextAlignment.Center
            };

            _oledInfoLabel = new UILabel
            {
                Text = "Game vẫn đang chạy ngầm bình thường...",
                TextColor = UIColor.White,
                Font = UIFont.FromName("Menlo-Regular", 12.5f) ?? UIFont.SystemFontOfSize(12.5f),
                Lines = 0,
                TextAlignment = UITextAlignment.Center
            };

            var resumeBtn = UIButton.FromType(UIButtonType.System);
            resumeBtn.SetTitle("   Hiện lại UI Game   ", UIControlState.Normal);
            resumeBtn.SetTitleColor(UIColor.FromRGB((byte)255, (byte)232, (byte)86), UIControlState.Normal);
            resumeBtn.TitleLabel.Font = UIFont.BoldSystemFontOfSize(15);
            resumeBtn.BackgroundColor = UIColor.FromRGB((byte)146, (byte)50, (byte)0);
            resumeBtn.Layer.CornerRadius = 8;
            resumeBtn.Layer.BorderWidth = 1.5f;
            resumeBtn.Layer.BorderColor = UIColor.FromRGB((byte)255, (byte)207, (byte)80).CGColor;
            resumeBtn.ContentEdgeInsets = new UIEdgeInsets(10, 20, 10, 20);
            resumeBtn.TouchUpInside += (_, _) => SetHideGameUI(false);

            stack.AddArrangedSubview(title);
            stack.AddArrangedSubview(_oledInfoLabel);
            stack.AddArrangedSubview(resumeBtn);

            _oledOverlay.AddSubview(stack);
            NSLayoutConstraint.ActivateConstraints(new[]
            {
                stack.CenterXAnchor.ConstraintEqualTo(_oledOverlay.CenterXAnchor),
                stack.CenterYAnchor.ConstraintEqualTo(_oledOverlay.CenterYAnchor),
                stack.WidthAnchor.ConstraintLessThanOrEqualTo(_oledOverlay.WidthAnchor, 0.88f)
            });

            View.AddSubview(_oledOverlay);
        }

        private void SetHideGameUI(bool hide)
        {
            global::Main.HideGameUI = hide;
            if (_displayLink != null)
            {
                _displayLink.Paused = hide; // TRUE 0.0 FPS GPU when hidden!
            }
            if (_gameView != null) _gameView.Hidden = hide;
            if (_hideUiButton != null) _hideUiButton.Hidden = hide;
            if (_oledOverlay != null) _oledOverlay.Hidden = !hide;

            _oledStatusTimer?.Invalidate();
            _oledStatusTimer = null;

            if (hide)
            {
                RefreshOledText();
                _oledStatusTimer = NSTimer.CreateRepeatingScheduledTimer(1.5, _ => RefreshOledText());
            }
        }

        private void RefreshOledText()
        {
            if (_oledInfoLabel == null) return;
            try
            {
                bool connected = global::Session_ME.gI().isConnected();
                string ip = global::GameMidlet.IP;
                int port = global::GameMidlet.PORT;
                string srv = !string.IsNullOrEmpty(ip) ? $"{ip}:{port}" : "Chưa chọn";
                string scr = global::GameCanvas.currentScreen?.GetType().Name ?? "Loading";
                var me = global::Char.getMyChar();
                string mapName = global::TileMap.mapName;
                int mapId = global::TileMap.mapID;
                int zoneId = global::TileMap.zoneID;
                string charLine = (me != null && !string.IsNullOrEmpty(me.cName))
                    ? $"Nhân vật: {me.cName} (Lv.{me.clevel})  |  HP: {me.cHP}/{me.cMaxHP}  MP: {me.cMP}/{me.cMaxMP}\nMap: {mapName} [{mapId}] · Khu {zoneId} · XY: ({me.cx}, {me.cy})"
                    : $"Màn hình hiện tại: {scr}";
                _oledInfoLabel.Text =
                    $"TCP Socket: {(connected ? "ĐANG HOẠT ĐỘNG" : "CHỜ KẾT NỐI")}  ({srv})\n" +
                    $"{charLine}\n" +
                    $"Giữ nền iOS (Audio): {(BackgroundAudioKeeper.Shared.IsActive ? "ĐANG BẬT" : "TẮT")}  ·  Render GPU: 0 FPS";
            }
            catch
            {
                _oledInfoLabel.Text = "Game đang hoạt động ngầm · Render GPU: 0 FPS";
            }
        }
    }
}
