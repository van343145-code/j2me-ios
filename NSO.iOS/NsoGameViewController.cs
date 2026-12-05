using System;
using System.Collections.Generic;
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

    internal sealed class QltkAccountCell : UITableViewCell
    {
        public const string ReuseId = "QltkAccCell";

        private readonly UIView _card;
        private readonly UIView _dot;
        private readonly UILabel _userLabel;
        private readonly UILabel _serverBadge;
        private readonly UILabel _subLabel;
        private readonly UIButton _loginBtn;
        private readonly UIButton _editBtn;

        private Action _onLogin;
        private Action _onEdit;

        public QltkAccountCell(string reuseId) : base(UITableViewCellStyle.Default, reuseId)
        {
            BackgroundColor = UIColor.Clear;
            ContentView.BackgroundColor = UIColor.Clear;
            SelectionStyle = UITableViewCellSelectionStyle.None;

            _card = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)20, (byte)26, (byte)36)
            };
            _card.Layer.CornerRadius = 10;
            _card.Layer.BorderWidth = 1f;
            _card.Layer.BorderColor = UIColor.FromRGB((byte)38, (byte)48, (byte)64).CGColor;

            _dot = new UIView();
            _dot.Layer.CornerRadius = 4.5f;

            _userLabel = new UILabel
            {
                Font = UIFont.BoldSystemFontOfSize(14f),
                TextColor = UIColor.White
            };

            _serverBadge = new UILabel
            {
                Font = UIFont.BoldSystemFontOfSize(10.5f),
                TextColor = UIColor.FromRGB((byte)255, (byte)222, (byte)110),
                BackgroundColor = UIColor.FromRGB((byte)58, (byte)36, (byte)14),
                TextAlignment = UITextAlignment.Center,
                ClipsToBounds = true
            };
            _serverBadge.Layer.CornerRadius = 5f;

            _subLabel = new UILabel
            {
                Font = UIFont.SystemFontOfSize(11.5f),
                TextColor = UIColor.FromRGB((byte)155, (byte)168, (byte)190)
            };

            _loginBtn = UIButton.FromType(UIButtonType.System);
            _loginBtn.TitleLabel.Font = UIFont.BoldSystemFontOfSize(12f);
            _loginBtn.Layer.CornerRadius = 7f;
            _loginBtn.TouchUpInside += (_, _) => _onLogin?.Invoke();

            _editBtn = UIButton.FromType(UIButtonType.System);
            _editBtn.SetTitle("Sửa", UIControlState.Normal);
            _editBtn.SetTitleColor(UIColor.FromRGB((byte)200, (byte)210, (byte)228), UIControlState.Normal);
            _editBtn.TitleLabel.Font = UIFont.BoldSystemFontOfSize(11.5f);
            _editBtn.BackgroundColor = UIColor.FromRGB((byte)33, (byte)42, (byte)58);
            _editBtn.Layer.CornerRadius = 7f;
            _editBtn.TouchUpInside += (_, _) => _onEdit?.Invoke();

            _card.AddSubviews(_dot, _userLabel, _serverBadge, _subLabel, _loginBtn, _editBtn);
            ContentView.AddSubview(_card);
        }

        public void Bind(QltkAccount acc, string serverName, bool isActive, bool isConnected, Action onLogin, Action onEdit)
        {
            _onLogin = onLogin;
            _onEdit = onEdit;

            _userLabel.Text = acc.Username;
            _serverBadge.Text = $" {serverName} ";

            string charPart = !string.IsNullOrEmpty(acc.CharName)
                ? $"{acc.CharName}" + (acc.LastLevel > 0 ? $" (Lv.{acc.LastLevel})" : "")
                : $"Slot NV #{acc.CharSlot + 1}";
            string mapPart = !string.IsNullOrEmpty(acc.LastMap) ? $" · {acc.LastMap}" : "";
            string notePart = !string.IsNullOrEmpty(acc.Note) ? $" · {acc.Note}" : "";
            _subLabel.Text = $"{charPart}{mapPart}{notePart}";

            if (isActive && isConnected)
            {
                _dot.BackgroundColor = UIColor.FromRGB((byte)34, (byte)197, (byte)94);
                _card.Layer.BorderColor = UIColor.FromRGB((byte)34, (byte)197, (byte)94).CGColor;
                _loginBtn.SetTitle("Vào lại", UIControlState.Normal);
                _loginBtn.SetTitleColor(UIColor.White, UIControlState.Normal);
                _loginBtn.BackgroundColor = UIColor.FromRGB((byte)22, (byte)130, (byte)64);
            }
            else if (isActive)
            {
                _dot.BackgroundColor = UIColor.FromRGB((byte)245, (byte)158, (byte)11);
                _card.Layer.BorderColor = UIColor.FromRGB((byte)245, (byte)158, (byte)11).CGColor;
                _loginBtn.SetTitle("Đang vào", UIControlState.Normal);
                _loginBtn.SetTitleColor(UIColor.Black, UIControlState.Normal);
                _loginBtn.BackgroundColor = UIColor.FromRGB((byte)245, (byte)196, (byte)81);
            }
            else
            {
                _dot.BackgroundColor = UIColor.FromRGB((byte)100, (byte)116, (byte)139);
                _card.Layer.BorderColor = UIColor.FromRGB((byte)38, (byte)48, (byte)64).CGColor;
                _loginBtn.SetTitle("Vào Game", UIControlState.Normal);
                _loginBtn.SetTitleColor(UIColor.Black, UIControlState.Normal);
                _loginBtn.BackgroundColor = UIColor.FromRGB((byte)245, (byte)196, (byte)81);
            }
            SetNeedsLayout();
        }

        public override void LayoutSubviews()
        {
            base.LayoutSubviews();
            nfloat w = ContentView.Bounds.Width;
            nfloat h = ContentView.Bounds.Height;
            _card.Frame = new CGRect(10, 4, w - 20, h - 8);
            nfloat cw = _card.Bounds.Width;

            _dot.Frame = new CGRect(10, 15, 9, 9);
            nfloat editW = 44;
            nfloat loginW = 74;
            _editBtn.Frame = new CGRect(cw - editW - 8, 15, editW, 30);
            _loginBtn.Frame = new CGRect(cw - editW - loginW - 14, 15, loginW, 30);

            nfloat rightLimit = _loginBtn.Frame.X - 8;
            nfloat badgeW = 62;
            nfloat userMaxW = (nfloat)global::System.Math.Max(60.0, (double)(rightLimit - 26 - badgeW - 6));
            _userLabel.Frame = new CGRect(25, 9, userMaxW, 20);
            _serverBadge.Frame = new CGRect((nfloat)global::System.Math.Min((double)(25 + userMaxW + 4), (double)(rightLimit - badgeW)), 10, badgeW, 18);
            _subLabel.Frame = new CGRect(25, 32, rightLimit - 25, 18);
        }
    }

    internal sealed class QltkAccountsTableSource : UITableViewSource
    {
        private readonly QltkAccountStore _store;
        private readonly Func<NsoEngineSnapshot> _snapshotProvider;
        private readonly Action<QltkAccount> _onLogin;
        private readonly Action<QltkAccount> _onEdit;

        public QltkAccountsTableSource(
            QltkAccountStore store,
            Func<NsoEngineSnapshot> snapshotProvider,
            Action<QltkAccount> onLogin,
            Action<QltkAccount> onEdit)
        {
            _store = store;
            _snapshotProvider = snapshotProvider;
            _onLogin = onLogin;
            _onEdit = onEdit;
        }

        public override nint RowsInSection(UITableView tableview, nint section) => _store.Accounts.Count;

        public override nfloat GetHeightForRow(UITableView tableView, NSIndexPath indexPath) => 68f;

        public override UITableViewCell GetCell(UITableView tableView, NSIndexPath indexPath)
        {
            var cell = tableView.DequeueReusableCell(QltkAccountCell.ReuseId) as QltkAccountCell
                ?? new QltkAccountCell(QltkAccountCell.ReuseId);

            int row = indexPath.Row;
            if (row < 0 || row >= _store.Accounts.Count) return cell;

            var acc = _store.Accounts[row];
            var servers = NsoQltkBridge.GetServerNames();
            string svName = (acc.ServerIndex >= 0 && acc.ServerIndex < servers.Length) ? servers[acc.ServerIndex] : $"SV{acc.ServerIndex + 1}";
            var snap = _snapshotProvider();
            bool isActive = !string.IsNullOrEmpty(snap.ActiveUsername) &&
                            snap.ActiveUsername.Equals(acc.Username, StringComparison.OrdinalIgnoreCase);

            cell.Bind(acc, svName, isActive, snap.IsConnected, () => _onLogin(acc), () => _onEdit(acc));
            return cell;
        }
    }

    /// <summary>
    /// Portrait iPhone Master Controller:
    /// - Top: Header bar + Live 164-file TeaMobi Ninja School iOS 4x Retina HD Viewport (collapsible to true 0 FPS GPU!)
    /// - Middle: Live Telemetry Strip (Server, Char, Lv, HP/MP, Map, Zone, XY, Xu/Yen, FPS)
    /// - Bottom: Full QLTK Account Manager (Add / Bulk Import / 1-Tap Login / Edit / Delete) + Controls & Live Log Console
    /// </summary>
    public sealed class NsoGameViewController : UIViewController
    {
        private const int LogicalGameW = 420;
        private const int LogicalGameH = 262;

        private IosRenderBackend _backend;
        private QltkAccountStore _accountStore;
        private NsoGameView _gameView;
        private CADisplayLink _displayLink;
        private NSTimer _logicTimer;
        private NSTimer _uiRefreshTimer;

        // Top Bar
        private UIView _headerBar;
        private UIView _statusDot;
        private UILabel _titleLabel;
        private UILabel _activeAccLabel;
        private UIButton _hideUiBtn;
        private UIButton _expandBtn;
        private UIButton _quickAddBtn;

        // Game Viewport Container + 0-FPS Banner
        private UIView _gameContainer;
        private UIView _zeroFpsBanner;
        private UILabel _zeroFpsLabel;
        private UIButton _resumeUiBtn;

        // Live Telemetry Strip
        private UIView _telemetryBar;
        private UILabel _telemetryLine1;
        private UILabel _telemetryLine2;

        // QLTK Section (Bottom)
        private UISegmentedControl _tabControl;
        private UIView _accountsPanel;
        private UIView _accountsToolbar;
        private UIButton _addAccBtn;
        private UIButton _bulkImportBtn;
        private UIButton _disconnectBtn;
        private UITableView _accountsTable;
        private UILabel _emptyHintLabel;

        // Controls & Log Tab
        private UIView _controlsPanel;
        private UIView _switchesCard;
        private UISwitch _swHideUi;
        private UISwitch _swAudio;
        private UISwitch _swAutoChar;
        private UISwitch _swAutoReconnect;
        private UIView _quickActionsBar;
        private UIButton _btnChangeZone;
        private UIButton _btnChatMap;
        private UIButton _btnSelectSv;
        private UIButton _btnDisconnect2;
        private UITextView _logConsole;

        // Bulk Import Modal Overlay
        private UIView _bulkOverlay;
        private UIView _bulkCard;
        private UITextView _bulkTextView;

        private bool _booted;
        private bool _expandedGame;
        private int _lastLogCount = -1;
        private string _lastTableSig = "";

        public override bool PrefersStatusBarHidden() => false;
        public override UIStatusBarStyle PreferredStatusBarStyle() => UIStatusBarStyle.LightContent;
        public override UIInterfaceOrientationMask GetSupportedInterfaceOrientations() => UIInterfaceOrientationMask.Portrait;

        public override void ViewDidLoad()
        {
            base.ViewDidLoad();
            View.BackgroundColor = UIColor.FromRGB((byte)11, (byte)14, (byte)20);
            UIApplication.SharedApplication.IdleTimerDisabled = true;
            BackgroundAudioKeeper.Shared.SetEnabled(true);
            _accountStore = new QltkAccountStore();
        }

        public override void ViewDidLayoutSubviews()
        {
            base.ViewDidLayoutSubviews();
            if (!_booted && View.Bounds.Width > 0 && View.Bounds.Height > 0)
            {
                _booted = true;
                BootEngineAndBuildUi();
            }
            LayoutPortraitHierarchy();
        }

        private void BootEngineAndBuildUi()
        {
            // Fixed crisp 4x Retina HD TeaMobi canvas: 420x262 logical -> 1680x1048 pixels (mGraphics.zoomLevel == 4!)
            _backend = new IosRenderBackend(LogicalGameW * 4, LogicalGameH * 4, () => this);
            NsoHost.Backend = _backend;

            if (global::LanguageScr.loadLanguageID() < 0)
            {
                global::LanguageScr.saveLanguageID(0);
            }

            global::Main.BootNative();
            NsoQltkBridge.AppendLog("SYS", $"Khởi động lõi 164 file TeaMobi iOS gốc ({LogicalGameW}x{LogicalGameH} @ 4x HD) · Màn hình Dọc + QLTK.");

            BuildHeaderBar();
            BuildGameContainer();
            BuildTelemetryBar();
            BuildQltkSection();
            BuildBulkImportOverlay();

            // 1. 30Hz Logic + TCP Network + QLTK Bridge Timer (runs continuously EVEN AT 0 FPS!)
            _logicTimer = NSTimer.CreateRepeatingScheduledTimer(1.0 / 30.0, _ =>
            {
                global::Main.TickLogic();
            });
            NSRunLoop.Main.AddTimer(_logicTimer, NSRunLoopMode.Common);

            // 2. 30 FPS CADisplayLink (completely PAUSED to 0.0 FPS GPU when HideGameUI == true!)
            _displayLink = CADisplayLink.Create(() =>
            {
                if (!global::Main.HideGameUI)
                {
                    _gameView?.SetNeedsDisplay();
                }
            });
            _displayLink.PreferredFramesPerSecond = 30;
            _displayLink.AddToRunLoop(NSRunLoop.Main, NSRunLoopMode.Common);

            // 3. 2Hz UI Telemetry & Log Refresh Timer
            _uiRefreshTimer = NSTimer.CreateRepeatingScheduledTimer(0.5, _ => RefreshLiveUi());
            NSRunLoop.Main.AddTimer(_uiRefreshTimer, NSRunLoopMode.Common);

            RefreshLiveUi();
        }

        private void BuildHeaderBar()
        {
            _headerBar = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)17, (byte)22, (byte)32)
            };

            _statusDot = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)100, (byte)116, (byte)139)
            };
            _statusDot.Layer.CornerRadius = 4.5f;

            _titleLabel = new UILabel
            {
                Text = "NSO iOS · QLTK",
                Font = UIFont.BoldSystemFontOfSize(14.5f),
                TextColor = UIColor.FromRGB((byte)255, (byte)224, (byte)112)
            };

            _activeAccLabel = new UILabel
            {
                Text = "Sẵn sàng · 164 file gốc",
                Font = UIFont.SystemFontOfSize(10.5f),
                TextColor = UIColor.FromRGB((byte)148, (byte)163, (byte)184)
            };

            _hideUiBtn = MakePillButton("Ẩn 0 FPS", UIColor.FromRGB((byte)255, (byte)230, (byte)110), UIColor.FromRGB((byte)68, (byte)30, (byte)10), UIColor.FromRGB((byte)214, (byte)168, (byte)80));
            _hideUiBtn.TouchUpInside += (_, _) => SetHideGameUI(!global::Main.HideGameUI);

            _expandBtn = MakePillButton("Phóng to", UIColor.FromRGB((byte)215, (byte)226, (byte)242), UIColor.FromRGB((byte)30, (byte)41, (byte)59), UIColor.FromRGB((byte)62, (byte)76, (byte)98));
            _expandBtn.TouchUpInside += (_, _) =>
            {
                if (global::Main.HideGameUI) SetHideGameUI(false);
                _expandedGame = !_expandedGame;
                _expandBtn.SetTitle(_expandedGame ? "Thu gọn" : "Phóng to", UIControlState.Normal);
                LayoutPortraitHierarchy();
            };

            _quickAddBtn = MakePillButton("+ Acc", UIColor.Black, UIColor.FromRGB((byte)245, (byte)196, (byte)81), UIColor.FromRGB((byte)245, (byte)196, (byte)81));
            _quickAddBtn.TouchUpInside += (_, _) => ShowAddOrEditAccountDialog(null);

            _headerBar.AddSubviews(_statusDot, _titleLabel, _activeAccLabel, _hideUiBtn, _expandBtn, _quickAddBtn);
            View.AddSubview(_headerBar);
        }

        private void BuildGameContainer()
        {
            _gameContainer = new UIView
            {
                BackgroundColor = UIColor.Black,
                ClipsToBounds = true
            };

            _gameView = new NsoGameView(CGRect.Empty, _backend);
            _gameContainer.AddSubview(_gameView);

            _zeroFpsBanner = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)8, (byte)11, (byte)16),
                Hidden = true
            };
            _zeroFpsBanner.Layer.BorderWidth = 1f;
            _zeroFpsBanner.Layer.BorderColor = UIColor.FromRGB((byte)34, (byte)197, (byte)94).CGColor;

            _zeroFpsLabel = new UILabel
            {
                Text = "ĐÃ ẨN UI XEM GAME · 0 FPS GPU\nLuồng game 30Hz + TCP + Silent Audio vẫn hoạt động 100%",
                Font = UIFont.BoldSystemFontOfSize(11.5f),
                TextColor = UIColor.FromRGB((byte)134, (byte)239, (byte)172),
                Lines = 2
            };

            _resumeUiBtn = MakePillButton("Hiện lại UI", UIColor.Black, UIColor.FromRGB((byte)34, (byte)197, (byte)94), UIColor.FromRGB((byte)34, (byte)197, (byte)94));
            _resumeUiBtn.TouchUpInside += (_, _) => SetHideGameUI(false);

            _zeroFpsBanner.AddSubviews(_zeroFpsLabel, _resumeUiBtn);
            _gameContainer.AddSubview(_zeroFpsBanner);
            View.AddSubview(_gameContainer);
        }

        private void BuildTelemetryBar()
        {
            _telemetryBar = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)15, (byte)20, (byte)29)
            };
            _telemetryBar.Layer.BorderWidth = 0.5f;
            _telemetryBar.Layer.BorderColor = UIColor.FromRGB((byte)36, (byte)46, (byte)62).CGColor;

            _telemetryLine1 = new UILabel
            {
                Text = "Chưa kết nối · Màn hình: SelectServerScr",
                Font = UIFont.BoldSystemFontOfSize(11.5f),
                TextColor = UIColor.FromRGB((byte)255, (byte)230, (byte)130),
                LineBreakMode = UILineBreakMode.TailTruncation
            };

            _telemetryLine2 = new UILabel
            {
                Text = "GPU: 30 FPS · Audio giữ nền: BẬT",
                Font = UIFont.FromName("Menlo-Regular", 10.5f) ?? UIFont.SystemFontOfSize(10.5f),
                TextColor = UIColor.FromRGB((byte)148, (byte)163, (byte)184),
                LineBreakMode = UILineBreakMode.TailTruncation
            };

            _telemetryBar.AddSubviews(_telemetryLine1, _telemetryLine2);
            View.AddSubview(_telemetryBar);
        }

        private void BuildQltkSection()
        {
            _tabControl = new UISegmentedControl(new object[] { "Tài khoản QLTK", "Điều khiển & Nhật ký" })
            {
                SelectedSegment = 0,
                BackgroundColor = UIColor.FromRGB((byte)22, (byte)28, (byte)40),
                SelectedSegmentTintColor = UIColor.FromRGB((byte)245, (byte)196, (byte)81)
            };
            _tabControl.SetTitleTextAttributes(new UIStringAttributes
            {
                ForegroundColor = UIColor.FromRGB((byte)190, (byte)200, (byte)218),
                Font = UIFont.BoldSystemFontOfSize(12f)
            }, UIControlState.Normal);
            _tabControl.SetTitleTextAttributes(new UIStringAttributes
            {
                ForegroundColor = UIColor.Black,
                Font = UIFont.BoldSystemFontOfSize(12f)
            }, UIControlState.Selected);
            _tabControl.ValueChanged += (_, _) =>
            {
                bool showAccounts = _tabControl.SelectedSegment == 0;
                _accountsPanel.Hidden = !showAccounts;
                _controlsPanel.Hidden = showAccounts;
            };
            View.AddSubview(_tabControl);

            // --- TAB 0: Accounts Panel ---
            _accountsPanel = new UIView { BackgroundColor = UIColor.Clear };
            _accountsToolbar = new UIView { BackgroundColor = UIColor.Clear };

            _addAccBtn = MakeActionButton("+ Thêm Acc", UIColor.Black, UIColor.FromRGB((byte)245, (byte)196, (byte)81));
            _addAccBtn.TouchUpInside += (_, _) => ShowAddOrEditAccountDialog(null);

            _bulkImportBtn = MakeActionButton("+ Nhập loạt", UIColor.White, UIColor.FromRGB((byte)37, (byte)99, (byte)235));
            _bulkImportBtn.TouchUpInside += (_, _) => OpenBulkImportOverlay();

            _disconnectBtn = MakeActionButton("Ngắt TCP", UIColor.White, UIColor.FromRGB((byte)153, (byte)27, (byte)27));
            _disconnectBtn.TouchUpInside += (_, _) =>
            {
                NsoQltkBridge.RequestDisconnect();
                RefreshLiveUi();
            };

            _accountsToolbar.AddSubviews(_addAccBtn, _bulkImportBtn, _disconnectBtn);

            _accountsTable = new UITableView(CGRect.Empty, UITableViewStyle.Plain)
            {
                BackgroundColor = UIColor.Clear,
                SeparatorStyle = UITableViewCellSeparatorStyle.None,
                Source = new QltkAccountsTableSource(
                    _accountStore,
                    () => NsoQltkBridge.GetSnapshot(),
                    OnLoginAccountTapped,
                    ShowAddOrEditAccountDialog)
            };

            _emptyHintLabel = new UILabel
            {
                Text = "Chưa có tài khoản trong QLTK.\nBấm [+ Thêm Acc] hoặc [+ Nhập loạt] để lưu và vào game 1 chạm,\nhoặc chạm trực tiếp lên khung game Ninja School iOS ở phía trên!",
                Font = UIFont.SystemFontOfSize(12.5f),
                TextColor = UIColor.FromRGB((byte)130, (byte)145, (byte)168),
                TextAlignment = UITextAlignment.Center,
                Lines = 0
            };

            _accountsPanel.AddSubviews(_accountsToolbar, _accountsTable, _emptyHintLabel);
            View.AddSubview(_accountsPanel);

            // --- TAB 1: Controls & Live Log ---
            _controlsPanel = new UIView { BackgroundColor = UIColor.Clear, Hidden = true };

            _switchesCard = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)20, (byte)26, (byte)36)
            };
            _switchesCard.Layer.CornerRadius = 10f;
            _switchesCard.Layer.BorderWidth = 1f;
            _switchesCard.Layer.BorderColor = UIColor.FromRGB((byte)38, (byte)48, (byte)64).CGColor;

            _swHideUi = AddSwitchRow(_switchesCard, 0, "Ẩn UI xem game (tắt Render về 0 FPS)", false, on => SetHideGameUI(on));
            _swAudio = AddSwitchRow(_switchesCard, 1, "Giữ nền iOS khi ẩn UI / khóa màn (Audio)", true, on =>
            {
                BackgroundAudioKeeper.Shared.SetEnabled(on);
                NsoQltkBridge.AppendLog("SYS", on ? "Đã bật Silent Audio giữ kết nối nền." : "Đã tắt Silent Audio giữ nền.");
            });
            _swAutoChar = AddSwitchRow(_switchesCard, 2, "Tự chọn nhân vật (SelectCharScr)", true, on =>
            {
                NsoQltkBridge.AutoSelectChar = on;
                NsoQltkBridge.AppendLog("QLTK", on ? "Bật tự chọn nhân vật." : "Tắt tự chọn nhân vật.");
            });
            _swAutoReconnect = AddSwitchRow(_switchesCard, 3, "Tự đăng nhập lại khi mất mạng (5s)", true, on =>
            {
                NsoQltkBridge.AutoReconnect = on;
                NsoQltkBridge.AppendLog("QLTK", on ? "Bật Auto Reconnect." : "Tắt Auto Reconnect.");
            });

            _quickActionsBar = new UIView { BackgroundColor = UIColor.Clear };
            _btnChangeZone = MakeActionButton("Đổi khu", UIColor.White, UIColor.FromRGB((byte)30, (byte)64, (byte)175));
            _btnChangeZone.TouchUpInside += (_, _) => PromptChangeZone();

            _btnChatMap = MakeActionButton("Chat map", UIColor.White, UIColor.FromRGB((byte)15, (byte)118, (byte)110));
            _btnChatMap.TouchUpInside += (_, _) => PromptChatMap();

            _btnSelectSv = MakeActionButton("Chọn SV", UIColor.Black, UIColor.FromRGB((byte)245, (byte)196, (byte)81));
            _btnSelectSv.TouchUpInside += (_, _) => NsoQltkBridge.RequestReturnToServerSelect();

            _btnDisconnect2 = MakeActionButton("Đăng xuất", UIColor.White, UIColor.FromRGB((byte)153, (byte)27, (byte)27));
            _btnDisconnect2.TouchUpInside += (_, _) => NsoQltkBridge.RequestDisconnect();

            _quickActionsBar.AddSubviews(_btnChangeZone, _btnChatMap, _btnSelectSv, _btnDisconnect2);

            _logConsole = new UITextView
            {
                Editable = false,
                Selectable = true,
                BackgroundColor = UIColor.FromRGB((byte)7, (byte)10, (byte)15),
                TextColor = UIColor.FromRGB((byte)165, (byte)243, (byte)202),
                Font = UIFont.FromName("Menlo-Regular", 10.5f) ?? UIFont.SystemFontOfSize(10.5f),
                Text = "[SYS] Đang chờ sự kiện từ lõi game..."
            };
            _logConsole.Layer.CornerRadius = 10f;
            _logConsole.Layer.BorderWidth = 1f;
            _logConsole.Layer.BorderColor = UIColor.FromRGB((byte)34, (byte)44, (byte)60).CGColor;

            _controlsPanel.AddSubviews(_switchesCard, _quickActionsBar, _logConsole);
            View.AddSubview(_controlsPanel);
        }

        private void BuildBulkImportOverlay()
        {
            _bulkOverlay = new UIView
            {
                BackgroundColor = UIColor.FromRGBA((byte)0, (byte)0, (byte)0, (byte)200),
                Hidden = true
            };

            _bulkCard = new UIView
            {
                BackgroundColor = UIColor.FromRGB((byte)20, (byte)26, (byte)36)
            };
            _bulkCard.Layer.CornerRadius = 14f;
            _bulkCard.Layer.BorderWidth = 1f;
            _bulkCard.Layer.BorderColor = UIColor.FromRGB((byte)70, (byte)86, (byte)112).CGColor;

            var lblTitle = new UILabel
            {
                Text = "Nhập nhanh nhiều tài khoản QLTK",
                Font = UIFont.BoldSystemFontOfSize(15f),
                TextColor = UIColor.FromRGB((byte)255, (byte)224, (byte)112),
                Tag = 101
            };

            var lblHint = new UILabel
            {
                Text = "Mỗi dòng 1 acc theo mẫu: taikhoan|matkhau|server|slot\nVí dụ: acc1|pass123|Kunai|1  hoặc  acc2|pass456|SV2|2",
                Font = UIFont.SystemFontOfSize(11.5f),
                TextColor = UIColor.FromRGB((byte)160, (byte)175, (byte)198),
                Lines = 2,
                Tag = 102
            };

            _bulkTextView = new UITextView
            {
                BackgroundColor = UIColor.FromRGB((byte)10, (byte)14, (byte)22),
                TextColor = UIColor.White,
                Font = UIFont.FromName("Menlo-Regular", 12f) ?? UIFont.SystemFontOfSize(12f),
                AutocorrectionType = UITextAutocorrectionType.No,
                AutocapitalizationType = UITextAutocapitalizationType.None,
                Text = ""
            };
            _bulkTextView.Layer.CornerRadius = 8f;
            _bulkTextView.Layer.BorderWidth = 1f;
            _bulkTextView.Layer.BorderColor = UIColor.FromRGB((byte)45, (byte)58, (byte)78).CGColor;

            var btnSave = MakeActionButton("Thêm vào QLTK", UIColor.Black, UIColor.FromRGB((byte)245, (byte)196, (byte)81));
            btnSave.Tag = 103;
            btnSave.TouchUpInside += (_, _) =>
            {
                int n = _accountStore.BulkImport(_bulkTextView.Text);
                _bulkTextView.ResignFirstResponder();
                _bulkOverlay.Hidden = true;
                _accountsTable.ReloadData();
                UpdateEmptyState();
                NsoQltkBridge.AppendLog("QLTK", $"Đã nhập {n} tài khoản vào danh sách QLTK.");
            };

            var btnCancel = MakeActionButton("Đóng", UIColor.White, UIColor.FromRGB((byte)51, (byte)65, (byte)85));
            btnCancel.Tag = 104;
            btnCancel.TouchUpInside += (_, _) =>
            {
                _bulkTextView.ResignFirstResponder();
                _bulkOverlay.Hidden = true;
            };

            _bulkCard.AddSubviews(lblTitle, lblHint, _bulkTextView, btnSave, btnCancel);
            _bulkOverlay.AddSubview(_bulkCard);
            View.AddSubview(_bulkOverlay);
        }

        private UISwitch AddSwitchRow(UIView parent, int index, string title, bool initial, Action<bool> onChange)
        {
            var row = new UIView { Tag = 200 + index };
            var lbl = new UILabel
            {
                Text = title,
                Font = UIFont.SystemFontOfSize(12.5f),
                TextColor = UIColor.White,
                Tag = 300
            };
            var sw = new UISwitch
            {
                On = initial,
                OnTintColor = UIColor.FromRGB((byte)34, (byte)197, (byte)94),
                Tag = 301
            };
            sw.ValueChanged += (_, _) => onChange(sw.On);
            row.AddSubviews(lbl, sw);
            parent.AddSubview(row);
            return sw;
        }

        private static UIButton MakePillButton(string title, UIColor textColor, UIColor bgColor, UIColor borderColor)
        {
            var b = UIButton.FromType(UIButtonType.System);
            b.SetTitle(title, UIControlState.Normal);
            b.SetTitleColor(textColor, UIControlState.Normal);
            b.TitleLabel.Font = UIFont.BoldSystemFontOfSize(11f);
            b.BackgroundColor = bgColor;
            b.Layer.CornerRadius = 7f;
            b.Layer.BorderWidth = 1f;
            b.Layer.BorderColor = borderColor.CGColor;
            return b;
        }

        private static UIButton MakeActionButton(string title, UIColor textColor, UIColor bgColor)
        {
            var b = UIButton.FromType(UIButtonType.System);
            b.SetTitle(title, UIControlState.Normal);
            b.SetTitleColor(textColor, UIControlState.Normal);
            b.TitleLabel.Font = UIFont.BoldSystemFontOfSize(12f);
            b.BackgroundColor = bgColor;
            b.Layer.CornerRadius = 8f;
            return b;
        }

        private void LayoutPortraitHierarchy()
        {
            if (!_booted || _headerBar == null) return;

            var safe = View.SafeAreaInsets;
            nfloat W = View.Bounds.Width;
            nfloat H = View.Bounds.Height;
            nfloat top = safe.Top;
            nfloat bottom = safe.Bottom;
            nfloat y = top;

            // 1. Top Header Bar (44 pt)
            nfloat headerH = 44;
            _headerBar.Frame = new CGRect(0, y, W, headerH);
            _statusDot.Frame = new CGRect(10, 17, 9, 9);

            nfloat addW = 54;
            nfloat expW = 64;
            nfloat hideW = 74;
            _quickAddBtn.Frame = new CGRect(W - addW - 8, 8, addW, 28);
            _expandBtn.Frame = new CGRect(_quickAddBtn.Frame.X - expW - 6, 8, expW, 28);
            _hideUiBtn.Frame = new CGRect(_expandBtn.Frame.X - hideW - 6, 8, hideW, 28);

            nfloat titleMaxW = (nfloat)global::System.Math.Max(80.0, (double)(_hideUiBtn.Frame.X - 28));
            _titleLabel.Frame = new CGRect(25, 5, titleMaxW, 18);
            _activeAccLabel.Frame = new CGRect(25, 23, titleMaxW, 15);
            y += headerH;

            // 2. Game Viewport Container (collapsible to 52pt OLED banner when HideGameUI == true!)
            nfloat usableH = H - top - bottom - headerH;
            nfloat gameContH;
            if (global::Main.HideGameUI)
            {
                gameContH = 52;
            }
            else if (_expandedGame)
            {
                gameContH = (nfloat)global::System.Math.Round((double)usableH * 0.62);
            }
            else
            {
                double idealH = (double)W * LogicalGameH / LogicalGameW;
                double maxSplitH = (double)usableH * 0.42;
                gameContH = (nfloat)global::System.Math.Min(idealH, maxSplitH);
            }

            _gameContainer.Frame = new CGRect(0, y, W, gameContH);
            if (global::Main.HideGameUI)
            {
                _gameView.Hidden = true;
                _zeroFpsBanner.Hidden = false;
                _zeroFpsBanner.Frame = new CGRect(8, 4, W - 16, gameContH - 8);
                nfloat btnW = 92;
                _resumeUiBtn.Frame = new CGRect(_zeroFpsBanner.Bounds.Width - btnW - 8, 8, btnW, 28);
                _zeroFpsLabel.Frame = new CGRect(10, 4, _resumeUiBtn.Frame.X - 16, _zeroFpsBanner.Bounds.Height - 8);
            }
            else
            {
                _gameView.Hidden = false;
                _zeroFpsBanner.Hidden = true;
                // Aspect-fit 420x262 inside _gameContainer with ZERO distortion!
                double aspect = (double)LogicalGameW / LogicalGameH;
                double fitW = (double)W;
                double fitH = fitW / aspect;
                if (fitH > (double)gameContH)
                {
                    fitH = (double)gameContH;
                    fitW = fitH * aspect;
                }
                _gameView.Frame = new CGRect((W - (nfloat)fitW) / 2, (gameContH - (nfloat)fitH) / 2, (nfloat)fitW, (nfloat)fitH);
            }
            y += gameContH;

            // 3. Telemetry Strip (40 pt)
            nfloat teleH = 40;
            _telemetryBar.Frame = new CGRect(0, y, W, teleH);
            _telemetryLine1.Frame = new CGRect(10, 4, W - 20, 16);
            _telemetryLine2.Frame = new CGRect(10, 21, W - 20, 15);
            y += teleH + 6;

            // 4. Segmented Tab Control (32 pt)
            nfloat tabH = 32;
            _tabControl.Frame = new CGRect(10, y, W - 20, tabH);
            y += tabH + 6;

            // 5. Remaining Bottom Area -> QLTK Panels
            nfloat remH = (nfloat)global::System.Math.Max(100, (double)(H - bottom - y));
            _accountsPanel.Frame = new CGRect(0, y, W, remH);
            _controlsPanel.Frame = new CGRect(0, y, W, remH);

            // Layout Tab 0: Accounts
            nfloat tbH = 34;
            _accountsToolbar.Frame = new CGRect(10, 0, W - 20, tbH);
            nfloat gap = 8;
            nfloat btnThird = (W - 20 - gap * 2) / 3;
            _addAccBtn.Frame = new CGRect(0, 0, btnThird, tbH);
            _bulkImportBtn.Frame = new CGRect(btnThird + gap, 0, btnThird, tbH);
            _disconnectBtn.Frame = new CGRect((btnThird + gap) * 2, 0, btnThird, tbH);

            _accountsTable.Frame = new CGRect(0, tbH + 6, W, remH - tbH - 6);
            _emptyHintLabel.Frame = new CGRect(24, tbH + 24, W - 48, 80);

            // Layout Tab 1: Controls & Log
            nfloat swCardH = 160;
            _switchesCard.Frame = new CGRect(10, 0, W - 20, swCardH);
            nfloat rowH = swCardH / 4;
            for (int i = 0; i < 4; i++)
            {
                var row = _switchesCard.ViewWithTag(200 + i);
                if (row != null)
                {
                    row.Frame = new CGRect(10, i * rowH, _switchesCard.Bounds.Width - 20, rowH);
                    var lbl = row.ViewWithTag(300);
                    var sw = row.ViewWithTag(301);
                    if (sw != null) sw.Frame = new CGRect(row.Bounds.Width - 52, (rowH - 31) / 2, 51, 31);
                    if (lbl != null) lbl.Frame = new CGRect(0, 0, row.Bounds.Width - 60, rowH);
                }
            }

            nfloat qaY = swCardH + 8;
            nfloat qaH = 34;
            _quickActionsBar.Frame = new CGRect(10, qaY, W - 20, qaH);
            nfloat qGap = 6;
            nfloat qBtnW = (W - 20 - qGap * 3) / 4;
            _btnChangeZone.Frame = new CGRect(0, 0, qBtnW, qaH);
            _btnChatMap.Frame = new CGRect((qBtnW + qGap) * 1, 0, qBtnW, qaH);
            _btnSelectSv.Frame = new CGRect((qBtnW + qGap) * 2, 0, qBtnW, qaH);
            _btnDisconnect2.Frame = new CGRect((qBtnW + qGap) * 3, 0, qBtnW, qaH);

            nfloat logY = qaY + qaH + 8;
            nfloat logH = (nfloat)global::System.Math.Max(60, (double)(remH - logY - 6));
            _logConsole.Frame = new CGRect(10, logY, W - 20, logH);

            // Bulk Import Overlay
            _bulkOverlay.Frame = View.Bounds;
            nfloat cardW = W - 28;
            nfloat cardH = 290;
            _bulkCard.Frame = new CGRect(14, top + 60, cardW, cardH);
            var bTitle = _bulkCard.ViewWithTag(101);
            var bHint = _bulkCard.ViewWithTag(102);
            var bSave = _bulkCard.ViewWithTag(103);
            var bCancel = _bulkCard.ViewWithTag(104);
            if (bTitle != null) bTitle.Frame = new CGRect(14, 12, cardW - 28, 22);
            if (bHint != null) bHint.Frame = new CGRect(14, 36, cardW - 28, 34);
            _bulkTextView.Frame = new CGRect(14, 76, cardW - 28, 154);
            if (bSave != null) bSave.Frame = new CGRect(14, 240, (cardW - 36) * 0.65f, 38);
            if (bCancel != null) bCancel.Frame = new CGRect(14 + (cardW - 36) * 0.65f + 8, 240, (cardW - 36) * 0.35f, 38);

            UpdateEmptyState();
        }

        private void UpdateEmptyState()
        {
            if (_emptyHintLabel != null)
            {
                _emptyHintLabel.Hidden = _accountStore.Accounts.Count > 0;
            }
        }

        private void SetHideGameUI(bool hide)
        {
            global::Main.HideGameUI = hide;
            if (_displayLink != null)
            {
                _displayLink.Paused = hide; // TRUE 0.0 FPS GPU!
            }
            if (_swHideUi != null && _swHideUi.On != hide)
            {
                _swHideUi.SetState(hide, true);
            }
            if (_hideUiBtn != null)
            {
                _hideUiBtn.SetTitle(hide ? "Xem UI" : "Ẩn 0 FPS", UIControlState.Normal);
                _hideUiBtn.BackgroundColor = hide
                    ? UIColor.FromRGB((byte)22, (byte)130, (byte)64)
                    : UIColor.FromRGB((byte)68, (byte)30, (byte)10);
                _hideUiBtn.SetTitleColor(hide ? UIColor.White : UIColor.FromRGB((byte)255, (byte)230, (byte)110), UIControlState.Normal);
            }
            NsoQltkBridge.AppendLog("UI", hide ? "Đã ẩn khung game -> Render GPU = 0 FPS (game & TCP vẫn chạy ngầm)." : "Đã bật lại khung hình game (30 FPS).");
            LayoutPortraitHierarchy();
            RefreshLiveUi();
        }

        private void OnLoginAccountTapped(QltkAccount acc)
        {
            if (acc == null) return;
            NsoQltkBridge.RequestLogin(
                acc.Username,
                acc.Password,
                acc.ServerIndex,
                acc.CharSlot,
                acc.CharName,
                _swAutoChar?.On ?? true,
                _swAutoReconnect?.On ?? true);
            RefreshLiveUi();
        }

        private void ShowAddOrEditAccountDialog(QltkAccount editing)
        {
            bool isEdit = editing != null;
            var servers = NsoQltkBridge.GetServerNames();
            int curSv = isEdit ? editing.ServerIndex : 0;
            string svPreview = (curSv >= 0 && curSv < servers.Length) ? servers[curSv] : "Kunai";

            var alert = UIAlertController.Create(
                isEdit ? $"Sửa tài khoản: {editing.Username}" : "Thêm tài khoản QLTK",
                $"Server chọn bằng số 1..{servers.Length} hoặc tên (1=Kunai, 2=Katana, 3=Tone, 4=Sanzu...)",
                UIAlertControllerStyle.Alert);

            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Tài khoản (Username)";
                tf.Text = isEdit ? editing.Username : "";
                tf.AutocorrectionType = UITextAutocorrectionType.No;
                tf.AutocapitalizationType = UITextAutocapitalizationType.None;
            });
            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Mật khẩu (Password)";
                tf.Text = isEdit ? editing.Password : "";
                tf.SecureTextEntry = true;
                tf.AutocorrectionType = UITextAutocorrectionType.No;
                tf.AutocapitalizationType = UITextAutocapitalizationType.None;
            });
            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Server (vd: Kunai hoặc 1..12)";
                tf.Text = svPreview;
                tf.AutocorrectionType = UITextAutocorrectionType.No;
            });
            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Slot nhân vật (1, 2 hoặc 3)";
                tf.Text = isEdit ? (editing.CharSlot + 1).ToString() : "1";
                tf.KeyboardType = UIKeyboardType.NumberPad;
            });
            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Ghi chú (tuỳ chọn)";
                tf.Text = isEdit ? editing.Note : "";
            });

            alert.AddAction(UIAlertAction.Create("Hủy", UIAlertActionStyle.Cancel, null));

            if (isEdit)
            {
                alert.AddAction(UIAlertAction.Create("Xóa Acc", UIAlertActionStyle.Destructive, _ =>
                {
                    _accountStore.Remove(editing.Id);
                    _accountsTable.ReloadData();
                    UpdateEmptyState();
                    NsoQltkBridge.AppendLog("QLTK", $"Đã xóa tài khoản {editing.Username}.");
                }));
            }

            alert.AddAction(UIAlertAction.Create("Lưu", UIAlertActionStyle.Default, _ =>
            {
                var fields = alert.TextFields;
                string u = fields[0].Text ?? "";
                string p = fields[1].Text ?? "";
                int svIdx = NsoQltkBridge.ResolveServerIndex(fields[2].Text);
                int slot = int.TryParse(fields[3].Text, out int s) ? global::System.Math.Clamp(s - 1, 0, 2) : 0;
                string note = fields[4].Text ?? "";

                var saved = _accountStore.AddOrUpdate(u, p, svIdx, slot, note, isEdit ? editing.Id : null);
                if (saved != null)
                {
                    _accountsTable.ReloadData();
                    UpdateEmptyState();
                    string sName = (svIdx >= 0 && svIdx < servers.Length) ? servers[svIdx] : $"SV{svIdx + 1}";
                    NsoQltkBridge.AppendLog("QLTK", $"Đã lưu acc [{saved.Username}] · {sName} · Slot {slot + 1}.");
                }
            }));

            if (!isEdit)
            {
                alert.AddAction(UIAlertAction.Create("Lưu & Vào ngay", UIAlertActionStyle.Default, _ =>
                {
                    var fields = alert.TextFields;
                    string u = fields[0].Text ?? "";
                    string p = fields[1].Text ?? "";
                    int svIdx = NsoQltkBridge.ResolveServerIndex(fields[2].Text);
                    int slot = int.TryParse(fields[3].Text, out int s) ? global::System.Math.Clamp(s - 1, 0, 2) : 0;
                    string note = fields[4].Text ?? "";

                    var saved = _accountStore.AddOrUpdate(u, p, svIdx, slot, note);
                    if (saved != null)
                    {
                        _accountsTable.ReloadData();
                        UpdateEmptyState();
                        OnLoginAccountTapped(saved);
                    }
                }));
            }

            PresentViewController(alert, true, null);
        }

        private void OpenBulkImportOverlay()
        {
            _bulkOverlay.Hidden = false;
            View.BringSubviewToFront(_bulkOverlay);
            _bulkTextView.BecomeFirstResponder();
        }

        private void PromptChangeZone()
        {
            var alert = UIAlertController.Create("Đổi khu nhanh", "Nhập số khu muốn chuyển (0 - 29):", UIAlertControllerStyle.Alert);
            alert.AddTextField(tf =>
            {
                tf.Placeholder = "Ví dụ: 5";
                tf.KeyboardType = UIKeyboardType.NumberPad;
            });
            alert.AddAction(UIAlertAction.Create("Hủy", UIAlertActionStyle.Cancel, null));
            alert.AddAction(UIAlertAction.Create("Chuyển khu", UIAlertActionStyle.Default, _ =>
            {
                if (int.TryParse(alert.TextFields[0].Text, out int z))
                {
                    NsoQltkBridge.RequestChangeZone(z);
                }
            }));
            PresentViewController(alert, true, null);
        }

        private void PromptChatMap()
        {
            var alert = UIAlertController.Create("Chat nhanh trong Map", "Nhập nội dung chat:", UIAlertControllerStyle.Alert);
            alert.AddTextField(tf => tf.Placeholder = "Nội dung chat...");
            alert.AddAction(UIAlertAction.Create("Hủy", UIAlertActionStyle.Cancel, null));
            alert.AddAction(UIAlertAction.Create("Gửi", UIAlertActionStyle.Default, _ =>
            {
                NsoQltkBridge.RequestChatMap(alert.TextFields[0].Text);
            }));
            PresentViewController(alert, true, null);
        }

        private void RefreshLiveUi()
        {
            if (!_booted) return;
            var snap = NsoQltkBridge.GetSnapshot();

            // Header dot & subtitle
            _statusDot.BackgroundColor = snap.IsConnected
                ? UIColor.FromRGB((byte)34, (byte)197, (byte)94)
                : UIColor.FromRGB((byte)100, (byte)116, (byte)139);

            string userTag = !string.IsNullOrEmpty(snap.ActiveUsername)
                ? $"{snap.ActiveUsername} · {snap.ServerName}"
                : $"{snap.ServerName} · {snap.ScreenName}";
            _activeAccLabel.Text = userTag;

            // Sync live char info back into QLTK card
            if (!string.IsNullOrEmpty(snap.ActiveUsername) && !string.IsNullOrEmpty(snap.CharName))
            {
                _accountStore.UpdateLiveTelemetry(snap.ActiveUsername, snap.CharName, snap.Level, snap.MapName);
            }

            // Telemetry Line 1 & 2
            string fpsStr = snap.HideGameUI ? "0 FPS (Ẩn UI)" : "30 FPS";
            string audioStr = BackgroundAudioKeeper.Shared.IsActive ? "Audio: BẬT" : "Audio: TẮT";

            if (!string.IsNullOrEmpty(snap.CharName))
            {
                _telemetryLine1.Text = $"● {snap.ServerName} · {snap.CharName} (Lv.{snap.Level}) · HP {snap.Hp}/{snap.MaxHp} · MP {snap.Mp}/{snap.MaxMp}";
                _telemetryLine2.Text = $"Map: {snap.MapName} [{snap.MapId}] · Khu {snap.ZoneId} · ({snap.X},{snap.Y}) · Xu {snap.Xu:N0} · {fpsStr}";
            }
            else
            {
                string connStr = snap.IsConnected ? "ONLINE" : "CHỜ";
                _telemetryLine1.Text = $"{connStr} · {snap.ServerName} ({snap.ServerEndpoint}) · {snap.StatusText}";
                _telemetryLine2.Text = $"Màn hình: {snap.ScreenName} · GPU: {fpsStr} · {audioStr}";
            }

            // Refresh QLTK table only when status/char/count changed so taps stay 100% responsive
            string sig = $"{_accountStore.Accounts.Count}|{snap.ActiveUsername}|{snap.IsConnected}|{snap.CharName}|{snap.Level}|{snap.MapName}";
            if (sig != _lastTableSig)
            {
                _lastTableSig = sig;
                _accountsTable?.ReloadData();
            }

            // Refresh log console if changed
            if (_logConsole != null && snap.RecentLogs != null && snap.RecentLogs.Length != _lastLogCount)
            {
                _lastLogCount = snap.RecentLogs.Length;
                _logConsole.Text = string.Join("\n", snap.RecentLogs);
                if (_logConsole.Text.Length > 0)
                {
                    _logConsole.ScrollRangeToVisible(new NSRange(_logConsole.Text.Length - 1, 1));
                }
            }
        }
    }
}
