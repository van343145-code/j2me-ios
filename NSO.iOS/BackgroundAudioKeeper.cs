using System;
using System.IO;
using AVFoundation;
using Foundation;

namespace NsoIosApp
{
    /// <summary>
    /// Plays an inaudible silent PCM WAV loop under Playback+MixWithOthers so iOS keeps the TCP socket
    /// and 30Hz game logic alive when UI is hidden (0 FPS) or the screen is locked.
    /// </summary>
    public sealed class BackgroundAudioKeeper
    {
        public static readonly BackgroundAudioKeeper Shared = new();
        private AVAudioPlayer _player;
        public bool IsActive { get; private set; }

        public void SetEnabled(bool enabled)
        {
            if (enabled == IsActive) return;
            if (!enabled)
            {
                _player?.Stop();
                _player?.Dispose();
                _player = null;
                IsActive = false;
                return;
            }
            try
            {
                var session = AVAudioSession.SharedInstance();
                session.SetCategory(AVAudioSessionCategory.Playback, AVAudioSessionCategoryOptions.MixWithOthers);
                session.SetActive(true);

                byte[] wav = BuildSilentWav(sampleRate: 8000, seconds: 1);
                using var data = NSData.FromArray(wav);
                _player = AVAudioPlayer.FromData(data, out var err);
                if (_player != null && err == null)
                {
                    _player.NumberOfLoops = -1;
                    _player.Volume = 0.0f;
                    _player.PrepareToPlay();
                    _player.Play();
                    IsActive = true;
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine("[NSO/AUDIO] " + ex.Message);
            }
        }

        private static byte[] BuildSilentWav(int sampleRate, int seconds)
        {
            int numSamples = sampleRate * seconds;
            int dataBytes = numSamples * 2;
            using var ms = new MemoryStream(44 + dataBytes);
            using var bw = new BinaryWriter(ms);
            bw.Write(new[] { (byte)'R', (byte)'I', (byte)'F', (byte)'F' });
            bw.Write(36 + dataBytes);
            bw.Write(new[] { (byte)'W', (byte)'A', (byte)'V', (byte)'E' });
            bw.Write(new[] { (byte)'f', (byte)'m', (byte)'t', (byte)' ' });
            bw.Write(16);
            bw.Write((short)1); // PCM
            bw.Write((short)1); // Mono
            bw.Write(sampleRate);
            bw.Write(sampleRate * 2);
            bw.Write((short)2);
            bw.Write((short)16);
            bw.Write(new[] { (byte)'d', (byte)'a', (byte)'t', (byte)'a' });
            bw.Write(dataBytes);
            bw.Write(new byte[dataBytes]);
            return ms.ToArray();
        }
    }
}
