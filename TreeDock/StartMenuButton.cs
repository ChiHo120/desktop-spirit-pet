using System;
using System.Runtime.InteropServices;

internal static class StartMenuButton
{
	[DllImport("user32.dll")]
	private static extern void keybd_event(byte virtualKey, byte scanCode, uint flags, UIntPtr extraInfo);

	private const byte ControlKey = 0x11;
	private const byte EscapeKey = 0x1B;
	private const uint KeyUp = 0x0002;

	[STAThread]
	private static void Main()
	{
		keybd_event(ControlKey, 0, 0, UIntPtr.Zero);
		keybd_event(EscapeKey, 0, 0, UIntPtr.Zero);
		keybd_event(EscapeKey, 0, KeyUp, UIntPtr.Zero);
		keybd_event(ControlKey, 0, KeyUp, UIntPtr.Zero);
	}
}
