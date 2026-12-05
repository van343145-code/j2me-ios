using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using NsoPlatform;

namespace NsoIosApp
{
    public sealed class QltkAccount
    {
        public string Id { get; set; } = Guid.NewGuid().ToString("N");
        public string Username { get; set; } = "";
        public string Password { get; set; } = "";
        public int ServerIndex { get; set; } = 0; // 0..11
        public int CharSlot { get; set; } = 0;    // 0..2
        public string CharName { get; set; } = "";
        public string Note { get; set; } = "";
        public int LastLevel { get; set; } = 0;
        public string LastMap { get; set; } = "";
    }

    /// <summary>
    /// 100% reflection-free AOT-safe persistent account store saved inside Documents/nso_qltk_accounts.dat.
    /// </summary>
    public sealed class QltkAccountStore
    {
        private readonly string _filePath;
        public List<QltkAccount> Accounts { get; } = new List<QltkAccount>();

        public QltkAccountStore()
        {
            string docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            Directory.CreateDirectory(docs);
            _filePath = Path.Combine(docs, "nso_qltk_accounts.dat");
            Load();
        }

        private static string Esc(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return Convert.ToBase64String(Encoding.UTF8.GetBytes(s));
        }

        private static string Unesc(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            try
            {
                return Encoding.UTF8.GetString(Convert.FromBase64String(s));
            }
            catch
            {
                return "";
            }
        }

        public void Load()
        {
            Accounts.Clear();
            try
            {
                if (!File.Exists(_filePath)) return;
                foreach (var rawLine in File.ReadAllLines(_filePath, Encoding.UTF8))
                {
                    if (string.IsNullOrWhiteSpace(rawLine)) continue;
                    var parts = rawLine.Split('\t');
                    if (parts.Length < 5) continue;
                    var acc = new QltkAccount
                    {
                        Id = Unesc(parts[0]),
                        Username = Unesc(parts[1]),
                        Password = Unesc(parts[2]),
                        ServerIndex = int.TryParse(parts[3], out int sv) ? sv : 0,
                        CharSlot = int.TryParse(parts[4], out int slot) ? global::System.Math.Clamp(slot, 0, 2) : 0,
                        CharName = parts.Length > 5 ? Unesc(parts[5]) : "",
                        Note = parts.Length > 6 ? Unesc(parts[6]) : "",
                        LastLevel = parts.Length > 7 && int.TryParse(parts[7], out int lv) ? lv : 0,
                        LastMap = parts.Length > 8 ? Unesc(parts[8]) : ""
                    };
                    if (!string.IsNullOrWhiteSpace(acc.Username))
                    {
                        if (string.IsNullOrEmpty(acc.Id)) acc.Id = Guid.NewGuid().ToString("N");
                        Accounts.Add(acc);
                    }
                }
            }
            catch
            {
            }
        }

        public void Save()
        {
            try
            {
                var sb = new StringBuilder();
                foreach (var a in Accounts)
                {
                    sb.Append(Esc(a.Id)).Append('\t')
                      .Append(Esc(a.Username)).Append('\t')
                      .Append(Esc(a.Password)).Append('\t')
                      .Append(a.ServerIndex).Append('\t')
                      .Append(a.CharSlot).Append('\t')
                      .Append(Esc(a.CharName)).Append('\t')
                      .Append(Esc(a.Note)).Append('\t')
                      .Append(a.LastLevel).Append('\t')
                      .Append(Esc(a.LastMap)).Append('\n');
                }
                File.WriteAllText(_filePath, sb.ToString(), Encoding.UTF8);
            }
            catch
            {
            }
        }

        public QltkAccount AddOrUpdate(string username, string password, int serverIndex, int charSlot, string note = "", string editId = null)
        {
            string u = (username ?? "").Trim();
            string p = (password ?? "").Trim();
            if (string.IsNullOrEmpty(u)) return null;

            QltkAccount existing = null;
            if (!string.IsNullOrEmpty(editId))
            {
                existing = Accounts.Find(a => a.Id == editId);
            }
            if (existing == null)
            {
                existing = Accounts.Find(a => a.Username.Equals(u, StringComparison.OrdinalIgnoreCase) && a.ServerIndex == serverIndex);
            }

            if (existing != null)
            {
                existing.Username = u;
                existing.Password = p;
                existing.ServerIndex = global::System.Math.Max(0, serverIndex);
                existing.CharSlot = global::System.Math.Clamp(charSlot, 0, 2);
                existing.Note = (note ?? "").Trim();
                Save();
                return existing;
            }

            var created = new QltkAccount
            {
                Username = u,
                Password = p,
                ServerIndex = global::System.Math.Max(0, serverIndex),
                CharSlot = global::System.Math.Clamp(charSlot, 0, 2),
                Note = (note ?? "").Trim()
            };
            Accounts.Add(created);
            Save();
            return created;
        }

        public void Remove(string id)
        {
            int removed = Accounts.RemoveAll(a => a.Id == id);
            if (removed > 0) Save();
        }

        /// <summary>
        /// Bulk imports lines in format: user|pass|server|slot|note (server can be Kunai, SV1, or 1..12; slot 1..3).
        /// </summary>
        public int BulkImport(string text)
        {
            if (string.IsNullOrWhiteSpace(text)) return 0;
            int added = 0;
            var lines = text.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            foreach (var raw in lines)
            {
                string line = raw.Trim();
                if (string.IsNullOrEmpty(line) || line.StartsWith("#")) continue;
                var sep = line.Contains('|') ? '|' : (line.Contains(':') ? ':' : ' ');
                var cols = line.Split(sep);
                if (cols.Length < 2) continue;
                string u = cols[0].Trim();
                string p = cols[1].Trim();
                if (string.IsNullOrEmpty(u)) continue;

                int svIdx = cols.Length >= 3 ? NsoQltkBridge.ResolveServerIndex(cols[2]) : 0;
                int slot = 0;
                if (cols.Length >= 4 && int.TryParse(cols[3].Trim(), out int sNum))
                {
                    slot = global::System.Math.Clamp(sNum - 1, 0, 2);
                }
                string note = cols.Length >= 5 ? cols[4].Trim() : "";
                AddOrUpdate(u, p, svIdx, slot, note);
                added++;
            }
            return added;
        }

        public void UpdateLiveTelemetry(string username, string charName, int level, string mapName)
        {
            if (string.IsNullOrEmpty(username)) return;
            var acc = Accounts.Find(a => a.Username.Equals(username, StringComparison.OrdinalIgnoreCase));
            if (acc == null) return;
            bool changed = false;
            if (!string.IsNullOrEmpty(charName) && acc.CharName != charName)
            {
                acc.CharName = charName;
                changed = true;
            }
            if (level > 0 && acc.LastLevel != level)
            {
                acc.LastLevel = level;
                changed = true;
            }
            if (!string.IsNullOrEmpty(mapName) && acc.LastMap != mapName)
            {
                acc.LastMap = mapName;
                changed = true;
            }
            if (changed) Save();
        }
    }
}
