using System;
using System.Collections.Generic;
using System.Linq;

namespace NsoPlatform
{
    public sealed class NsoEngineSnapshot
    {
        public bool IsConnected;
        public string ScreenName = "Loading";
        public string ServerName = "";
        public string ServerEndpoint = "";
        public string ActiveUsername = "";
        public string CharName = "";
        public int Level;
        public int Hp;
        public int MaxHp;
        public int Mp;
        public int MaxMp;
        public int Xu;
        public int Yen;
        public int Luong;
        public int MapId = -1;
        public string MapName = "";
        public int ZoneId = -1;
        public int X;
        public int Y;
        public bool HideGameUI;
        public bool AutoSelectChar;
        public bool AutoReconnect;
        public string StatusText = "Sẵn sàng";
        public string[] RecentLogs = Array.Empty<string>();
    }

    /// <summary>
    /// Thread-safe bridge connecting the iOS Portrait QLTK panel directly to the 164 original TeaMobi C# files.
    /// All engine mutations execute strictly inside Main.TickLogic() under Main's _gameLock.
    /// </summary>
    public static class NsoQltkBridge
    {
        private static readonly object _sync = new object();
        private static readonly Queue<Action> _pendingActions = new Queue<Action>();
        private static readonly List<string> _logs = new List<string>(80);

        private static string _activeUser = "";
        private static string _activePass = "";
        private static int _activeServerIndex = 0;
        private static int _preferredCharSlot = 0; // 0, 1, 2
        private static string _preferredCharName = "";
        private static bool _autoSelectChar = true;
        private static bool _autoReconnect = true;
        private static bool _manualDisconnect = true;
        private static bool _loginPendingConnect;
        private static bool _charSelectedSent;
        private static int _connectWaitTicks;
        private static int _disconnectTicks;
        private static string _statusText = "Sẵn sàng · Chọn tài khoản bên dưới";
        private static string _lastLoggedScreen = "";
        private static int _lastLoggedMap = -999;

        private static NsoEngineSnapshot _cachedSnapshot = new NsoEngineSnapshot();

        public static bool AutoSelectChar
        {
            get { lock (_sync) return _autoSelectChar; }
            set { lock (_sync) _autoSelectChar = value; }
        }

        public static bool AutoReconnect
        {
            get { lock (_sync) return _autoReconnect; }
            set { lock (_sync) _autoReconnect = value; }
        }

        public static string ActiveUsername
        {
            get { lock (_sync) return _activeUser; }
        }

        public static void AppendLog(string tag, string message)
        {
            string line = $"[{DateTime.Now:HH:mm:ss}] [{tag}] {message}";
            lock (_sync)
            {
                _logs.Add(line);
                if (_logs.Count > 60)
                {
                    _logs.RemoveRange(0, _logs.Count - 60);
                }
            }
        }

        public static string[] GetServerNames()
        {
            var names = global::GameMidlet.nameServer;
            if (names != null && names.Length > 0)
            {
                return (string[])names.Clone();
            }
            return new[]
            {
                "Kunai", "Katana", "Tone", "Sanzu", "Sensha", "Fukiya",
                "Oshin", "Haruna", "Kojin", "Bokken", "Shuriken", "Tessen"
            };
        }

        public static int ResolveServerIndex(string serverText)
        {
            var names = GetServerNames();
            if (string.IsNullOrWhiteSpace(serverText)) return 0;
            string s = serverText.Trim();
            if (int.TryParse(s, out int num))
            {
                if (num >= 1 && num <= names.Length) return num - 1;
                if (num >= 0 && num < names.Length) return num;
            }
            string upper = s.ToUpperInvariant();
            if (upper.StartsWith("SV") && int.TryParse(upper.Substring(2), out int svNum))
            {
                if (svNum >= 1 && svNum <= names.Length) return svNum - 1;
            }
            for (int i = 0; i < names.Length; i++)
            {
                if (names[i].Equals(s, StringComparison.OrdinalIgnoreCase) ||
                    names[i].IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    return i;
                }
            }
            return 0;
        }

        /// <summary>
        /// Triggers a full 1-tap login using the original TeaMobi SelectServerScr + LoginScr + Service protocol.
        /// Works identically whether game UI is visible (30 FPS) or hidden (0 FPS GPU).
        /// </summary>
        public static void RequestLogin(
            string username,
            string password,
            int serverIndex,
            int charSlot0Based = 0,
            string preferredCharName = "",
            bool? autoSelectChar = null,
            bool? autoReconnect = null)
        {
            string u = (username ?? "").Trim();
            string p = (password ?? "").Trim();
            if (string.IsNullOrEmpty(u))
            {
                AppendLog("QLTK", "Thiếu tên tài khoản!");
                return;
            }

            lock (_sync)
            {
                _activeUser = u;
                _activePass = p;
                _activeServerIndex = global::System.Math.Max(0, serverIndex);
                _preferredCharSlot = global::System.Math.Clamp(charSlot0Based, 0, 2);
                _preferredCharName = (preferredCharName ?? "").Trim();
                if (autoSelectChar.HasValue) _autoSelectChar = autoSelectChar.Value;
                if (autoReconnect.HasValue) _autoReconnect = autoReconnect.Value;
                _manualDisconnect = false;
                _disconnectTicks = 0;
                _statusText = $"Đang đăng nhập {u}...";

                _pendingActions.Enqueue(() => ExecuteLoginStepInsideLock(u, p, _activeServerIndex));
            }
        }

        public static void RequestDisconnect()
        {
            lock (_sync)
            {
                _manualDisconnect = true;
                _loginPendingConnect = false;
                _charSelectedSent = false;
                _disconnectTicks = 0;
                _statusText = "Đã ngắt kết nối";
                _pendingActions.Enqueue(() =>
                {
                    try
                    {
                        global::Session_ME.gI().close();
                        if (global::GameCanvas.selectsvScr != null)
                        {
                            global::GameCanvas.selectsvScr.switchToMe();
                        }
                        AppendLog("QLTK", "Đã ngắt kết nối TCP và quay về màn chọn máy chủ.");
                    }
                    catch (Exception ex)
                    {
                        AppendLog("ERR", "Disconnect: " + ex.Message);
                    }
                });
            }
        }

        public static void RequestReturnToServerSelect()
        {
            lock (_sync)
            {
                _manualDisconnect = true;
                _loginPendingConnect = false;
                _charSelectedSent = false;
                _statusText = "Màn chọn máy chủ";
                _pendingActions.Enqueue(() =>
                {
                    try
                    {
                        global::Session_ME.gI().close();
                        global::GameCanvas.selectsvScr?.switchToMe();
                        AppendLog("QLTK", "Chuyển về màn chọn Server gốc.");
                    }
                    catch (Exception ex)
                    {
                        AppendLog("ERR", "ServerSelect: " + ex.Message);
                    }
                });
            }
        }

        public static void RequestChangeZone(int zoneId)
        {
            if (zoneId < 0 || zoneId > 99) return;
            lock (_sync)
            {
                _pendingActions.Enqueue(() =>
                {
                    try
                    {
                        if (!global::Session_ME.gI().isConnected())
                        {
                            AppendLog("QLTK", "Chưa kết nối server để đổi khu.");
                            return;
                        }
                        global::Service.gI().requestChangeZone(zoneId, -1);
                        AppendLog("GAME", $"Đã gửi lệnh chuyển sang Khu {zoneId}.");
                    }
                    catch (Exception ex)
                    {
                        AppendLog("ERR", "ChangeZone: " + ex.Message);
                    }
                });
            }
        }

        public static void RequestChatMap(string text)
        {
            if (string.IsNullOrWhiteSpace(text)) return;
            string msg = text.Trim();
            lock (_sync)
            {
                _pendingActions.Enqueue(() =>
                {
                    try
                    {
                        if (!global::Session_ME.gI().isConnected())
                        {
                            AppendLog("QLTK", "Chưa vào game để gửi chat.");
                            return;
                        }
                        global::Service.gI().chat(msg);
                        AppendLog("CHAT", msg);
                    }
                    catch (Exception ex)
                    {
                        AppendLog("ERR", "Chat: " + ex.Message);
                    }
                });
            }
        }

        public static NsoEngineSnapshot GetSnapshot()
        {
            lock (_sync)
            {
                return _cachedSnapshot;
            }
        }

        private static void ExecuteLoginStepInsideLock(string user, string pass, int svIdx)
        {
            try
            {
                var names = global::GameMidlet.nameServer;
                if (names == null || names.Length == 0)
                {
                    global::GameMidlet.loadLinkRMS();
                    names = global::GameMidlet.nameServer;
                }
                int idx = (names != null && names.Length > 0) ? global::System.Math.Clamp(svIdx, 0, names.Length - 1) : 0;
                string svName = (names != null && idx < names.Length) ? names[idx] : $"SV{idx + 1}";

                if (global::Session_ME.gI().isConnected())
                {
                    global::Session_ME.gI().close();
                }

                // Switch server metadata & start TCP handshake via TeaMobi's official SelectServerScr
                global::SelectServerScr.ipSelect = idx;
                global::SelectServerScr.saveIndexServer(idx);
                if (global::GameMidlet.ipList != null && idx < global::GameMidlet.ipList.Length)
                {
                    global::GameMidlet.IP = global::GameMidlet.ipList[idx];
                    global::GameMidlet.PORT = global::GameMidlet.portList[idx];
                    global::GameMidlet.serverLogin = global::GameMidlet.serverLoginList[idx];
                    global::mResources.loadLanguage(global::GameMidlet.language[idx]);
                }

                global::SelectServerScr.uname = user;
                global::SelectServerScr.pass = pass;
                global::RMS.saveRMSString("acc", user);
                global::RMS.saveRMSString("pass", pass);

                if (global::GameCanvas.loginScr == null)
                {
                    global::GameCanvas.loginScr = new global::LoginScr();
                }
                global::GameCanvas.loginScr.tfUser.setText(user);
                global::GameCanvas.loginScr.tfPass.setText(pass);
                global::GameCanvas.loginScr.isCheck = true;
                global::LoginScr.isAutoLogin = true;
                global::GameCanvas.loginScr.switchToMe();

                global::GameCanvas.startWaitDlg(global::mResources.CONNECTING);
                global::GameCanvas.connect(4);
                global::Service.gI().setClientType();
                global::Service.gI().login(user.ToLowerInvariant(), pass.ToLowerInvariant(), global::GameMidlet.VERSION);
                global::LoginScr.isLoggingIn = true;

                string curIp = global::GameMidlet.IP;
                int curPort = global::GameMidlet.PORT;
                string curVer = global::GameMidlet.VERSION;

                lock (_sync)
                {
                    _loginPendingConnect = true;
                    _charSelectedSent = false;
                    _connectWaitTicks = 0;
                    _statusText = $"Đang vào {svName} ({curIp})...";
                }

                AppendLog("QLTK", $"Đăng nhập [{user}] -> {svName} ({curIp}:{curPort}, v{curVer})");
            }
            catch (Exception ex)
            {
                AppendLog("ERR", "Login: " + ex.Message);
                lock (_sync)
                {
                    _statusText = "Lỗi đăng nhập: " + ex.Message;
                }
            }
        }

        /// <summary>
        /// Invoked at 30Hz strictly inside Main.TickLogic() while holding Main._gameLock.
        /// </summary>
        public static void TickInsideGameLock()
        {
            // 1. Drain queued QLTK commands
            while (true)
            {
                Action act = null;
                lock (_sync)
                {
                    if (_pendingActions.Count > 0)
                    {
                        act = _pendingActions.Dequeue();
                    }
                }
                if (act == null) break;
                try { act(); }
                catch (Exception ex) { AppendLog("ERR", ex.Message); }
            }

            // 2. Track screen transitions & auto-select character on SelectCharScr
            var curScreen = global::GameCanvas.currentScreen;
            string scrName = curScreen?.GetType().Name ?? "Loading";
            bool connected = global::Session_ME.gI().isConnected();

            if (scrName != _lastLoggedScreen)
            {
                _lastLoggedScreen = scrName;
                AppendLog("SCR", $"Chuyển màn hình: {scrName}");
            }

            if (curScreen is global::SelectCharScr sc)
            {
                bool shouldAuto;
                bool alreadySent;
                int slotPref;
                string namePref;
                lock (_sync)
                {
                    shouldAuto = _autoSelectChar && !_manualDisconnect;
                    alreadySent = _charSelectedSent;
                    slotPref = _preferredCharSlot;
                    namePref = _preferredCharName;
                }

                if (shouldAuto && !alreadySent && sc.name != null && sc.name.Length > 0)
                {
                    int chosen = -1;
                    if (!string.IsNullOrEmpty(namePref))
                    {
                        for (int i = 0; i < sc.name.Length; i++)
                        {
                            if (!string.IsNullOrEmpty(sc.name[i]) &&
                                sc.name[i].Equals(namePref, StringComparison.OrdinalIgnoreCase))
                            {
                                chosen = i;
                                break;
                            }
                        }
                    }
                    if (chosen < 0 && slotPref >= 0 && slotPref < sc.name.Length && !string.IsNullOrEmpty(sc.name[slotPref]))
                    {
                        chosen = slotPref;
                    }
                    if (chosen < 0)
                    {
                        for (int i = 0; i < sc.name.Length; i++)
                        {
                            if (!string.IsNullOrEmpty(sc.name[i]))
                            {
                                chosen = i;
                                break;
                            }
                        }
                    }

                    if (chosen >= 0)
                    {
                        sc.indexSelect = chosen;
                        global::Service.gI().selectCharToPlay(sc.name[chosen]);
                        global::GameCanvas.isLoading = true;
                        lock (_sync)
                        {
                            _charSelectedSent = true;
                            _statusText = $"Đang vào nhân vật {sc.name[chosen]}...";
                        }
                        AppendLog("QLTK", $"Tự chọn nhân vật slot {chosen + 1}: {sc.name[chosen]}");
                    }
                }
            }
            else if (curScreen is global::GameScr)
            {
                lock (_sync)
                {
                    _loginPendingConnect = false;
                    _charSelectedSent = false;
                    _disconnectTicks = 0;
                }
                if (global::TileMap.mapID != _lastLoggedMap && global::TileMap.mapID >= 0)
                {
                    _lastLoggedMap = global::TileMap.mapID;
                    string mn = global::TileMap.mapName;
                    int mid = global::TileMap.mapID;
                    int zid = global::TileMap.zoneID;
                    AppendLog("MAP", $"{mn} [{mid}] · Khu {zid}");
                }
            }

            // 3. Auto-reconnect if unexpectedly dropped while active
            bool triggerReconnect = false;
            string rcUser = "", rcPass = "";
            int rcSv = 0;
            lock (_sync)
            {
                if (_loginPendingConnect)
                {
                    _connectWaitTicks++;
                    if (connected) _loginPendingConnect = false;
                    else if (_connectWaitTicks > 300) // 10s timeout
                    {
                        _loginPendingConnect = false;
                    }
                }

                if (!_manualDisconnect && _autoReconnect && !string.IsNullOrEmpty(_activeUser) && !connected && !_loginPendingConnect)
                {
                    _disconnectTicks++;
                    if (_disconnectTicks == 30)
                    {
                        _statusText = "Mất kết nối · Tự vào lại sau 5 giây...";
                    }
                    if (_disconnectTicks >= 180) // ~6s at 30Hz
                    {
                        _disconnectTicks = 0;
                        triggerReconnect = true;
                        rcUser = _activeUser;
                        rcPass = _activePass;
                        rcSv = _activeServerIndex;
                    }
                }
                else if (connected)
                {
                    _disconnectTicks = 0;
                }
            }

            if (triggerReconnect)
            {
                AppendLog("QLTK", $"Auto Reconnect cho [{rcUser}]...");
                ExecuteLoginStepInsideLock(rcUser, rcPass, rcSv);
            }

            // 4. Refresh immutable telemetry snapshot (~6Hz is plenty, cheap every tick too)
            if ((global::GameCanvas.gameTick & 3) == 0)
            {
                var me = global::Char.getMyChar();
                string[] names = global::GameMidlet.nameServer;
                int svIdx = global::SelectServerScr.ipSelect;
                string svName = (names != null && svIdx >= 0 && svIdx < names.Length) ? names[svIdx] : "TeaMobi";
                string epIp = global::GameMidlet.IP;
                int epPort = global::GameMidlet.PORT;
                string endpoint = !string.IsNullOrEmpty(epIp) ? $"{epIp}:{epPort}" : "";

                lock (_sync)
                {
                    string status;
                    if (curScreen is global::GameScr && me != null && !string.IsNullOrEmpty(me.cName))
                    {
                        status = connected ? $"Online · {me.cName} (Lv.{me.clevel})" : "Mất kết nối";
                    }
                    else if (connected)
                    {
                        status = $"Đã nối {svName} · {scrName}";
                    }
                    else
                    {
                        status = _statusText;
                    }

                    _cachedSnapshot = new NsoEngineSnapshot
                    {
                        IsConnected = connected,
                        ScreenName = scrName,
                        ServerName = svName,
                        ServerEndpoint = endpoint,
                        ActiveUsername = _activeUser,
                        CharName = me?.cName ?? "",
                        Level = me?.clevel ?? 0,
                        Hp = me?.cHP ?? 0,
                        MaxHp = me?.cMaxHP ?? 0,
                        Mp = me?.cMP ?? 0,
                        MaxMp = me?.cMaxMP ?? 0,
                        Xu = me?.xu ?? 0,
                        Yen = me?.yen ?? 0,
                        Luong = me?.luong ?? 0,
                        MapId = global::TileMap.mapID,
                        MapName = global::TileMap.mapName ?? "",
                        ZoneId = global::TileMap.zoneID,
                        X = me?.cx ?? 0,
                        Y = me?.cy ?? 0,
                        HideGameUI = global::Main.HideGameUI,
                        AutoSelectChar = _autoSelectChar,
                        AutoReconnect = _autoReconnect,
                        StatusText = status,
                        RecentLogs = _logs.ToArray()
                    };
                }
            }
        }
    }
}
