using System;
using System.Threading;
using UnityEngine;

public class Main : MonoBehaviour
{
	public static Main main;

	public static GameCanvas canvas;

	public static mGraphics g;

	public static GameMidlet midlet;

	public static string res = "res";

	public static string mainThreadName = "Main";

	public static bool started;

	public static bool isIpod;

	public static bool isAppTeam;

	public static bool isPC;

	public static bool isWp;

	public static bool IphoneVersionApp = true;

	public static string IMEI;

	public static int versionIp;

	public static int level;

	public bool isWorldver;

	public static bool HideGameUI;

	private static readonly object _gameLock = new object();

	public static int a = 1;

	public static bool isCompactDevice = true;

	public static void BootNative()
	{
		lock (_gameLock)
		{
			if (started)
			{
				return;
			}
			try
			{
				if (string.IsNullOrEmpty(Thread.CurrentThread.Name))
				{
					Thread.CurrentThread.Name = "Main";
				}
			}
			catch { }
			mainThreadName = Thread.CurrentThread.Name ?? "Main";
			main = new Main();
			started = true;
			isPC = false;
			isWp = false;
			isAppTeam = false;
			IphoneVersionApp = true;
			isIpod = false;
			isCompactDevice = true;
			ScaleGUI.initScaleGUI();
			IMEI = SystemInfo.deviceUniqueIdentifier;
			g = new mGraphics();
			midlet = new GameMidlet();
			GameMidlet.isWorldver = false;
			canvas = new GameCanvas();
			TileMap.loadTileMapArr();
			SplashScr.gI().switchToMe();
			Sound.init();
		}
	}

	/// <summary>
	/// 30Hz game logic & network tick — ALWAYS runs even when HideGameUI == true (0 FPS GPU)!
	/// </summary>
	public static void TickLogic()
	{
		if (!started || canvas == null) return;
		lock (_gameLock)
		{
			try
			{
				Session_ME.update();
				ipKeyboard.update();
				canvas.update();
				RMS.update();
				Image.update();
				DataInputStream.update();
				SMS.update();
				Net.update();
				Sound.update();
				NsoPlatform.NsoQltkBridge.TickInsideGameLock();
			}
			catch (Exception ex)
			{
				Debug.LogError("TickLogic: " + ex);
			}
		}
	}

	/// <summary>
	/// Paint tick — completely skipped when HideGameUI == true (true 0 FPS GPU)!
	/// </summary>
	public static void PaintFrame()
	{
		if (!started || HideGameUI || canvas == null || g == null) return;
		lock (_gameLock)
		{
			try
			{
				canvas.paint(g);
				g.reset();
			}
			catch (Exception ex)
			{
				Debug.LogError("PaintFrame: " + ex);
			}
		}
	}

	public static void OnPointerDown(float pixelX, float pixelY)
	{
		if (!started || HideGameUI || canvas == null) return;
		lock (_gameLock)
		{
			int lx = (int)(pixelX / mGraphics.zoomLevel);
			int ly = (int)(pixelY / mGraphics.zoomLevel);
			canvas.pointerPressed(lx, ly);
		}
	}

	public static void OnPointerMove(float pixelX, float pixelY)
	{
		if (!started || HideGameUI || canvas == null) return;
		lock (_gameLock)
		{
			int lx = (int)(pixelX / mGraphics.zoomLevel);
			int ly = (int)(pixelY / mGraphics.zoomLevel);
			canvas.pointerDragged(lx, ly);
		}
	}

	public static void OnPointerUp(float pixelX, float pixelY)
	{
		if (!started || HideGameUI || canvas == null) return;
		lock (_gameLock)
		{
			int lx = (int)(pixelX / mGraphics.zoomLevel);
			int ly = (int)(pixelY / mGraphics.zoomLevel);
			canvas.pointerReleased(lx, ly);
		}
	}

	public void doClearRMS() { }

	public static void exit()
	{
		GameCanvas.bRun = false;
		Session_ME.gI().close();
	}

	public static bool detectCompactDevice() => true;

	public static bool checkCanSendSMS() => true;
}
