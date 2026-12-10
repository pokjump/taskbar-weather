# TaskbarWeather

A weather icon and temperature **on the Windows taskbar**, next to the system tray -
where the built-in Windows weather widget used to be. No installation, no API keys,
no dependencies: PowerShell 5.1 + WinForms + GDI+.

![preview](preview-taskbar.png)

- **Data:** [Open-Meteo](https://open-meteo.com) - free, no registration
- **Location:** searchable picker (city, region/state/province, country) or automatic by IP
- **Languages:** Polish and English, switchable from the context menu
- **Icons:** drawn as vectors, so they stay sharp at any DPI

![icons](icons-preview.png)

## Running it

Run `build-exe.ps1` once (right-click → *Run with PowerShell*). It compiles
`TaskbarWeather.exe`, a tiny launcher that hosts PowerShell in-process and runs the
script, so the widget shows up in Task Manager as **TaskbarWeather** under background
processes instead of as a PowerShell app.

Then double-click `TaskbarWeather.exe` - no console window, no visible process window.
`start-weather.vbs` does the same and falls back to plain `powershell.exe` when the
exe has not been built.

To stop it: right-click the widget → *Close widget*, or run `stop-weather.cmd`.

To start it with Windows: right-click the widget → *Start with Windows*. This adds a
`TaskbarWeather` value under `HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Run`
pointing at `TaskbarWeather.exe` (or at `start-weather.vbs` when the exe is not
there); clicking again removes it.

## Usage

| Action | Result |
|---|---|
| Hover | Tooltip: place, conditions, feels-like, humidity, wind, last update |
| Left click | Refresh immediately |
| Right click | Menu: refresh, change location, automatic location, °C/°F, language, show only with the taskbar, autostart, quit |

Weather refreshes every 15 minutes, and also right after the computer wakes up.

### Choosing a location

*Change location...* opens a search box. Type any place name, press Enter, and pick
from the results. Each entry shows the city, its administrative unit and the country -
`Springfield, Illinois, United States` vs `Springfield, Massachusetts, United States` -
so ambiguous names are easy to tell apart. Works worldwide: Polish voivodeships,
US states, Canadian provinces, Japanese prefectures and so on, whatever the country uses.

The chosen location is **saved** in `config.json` and survives restarts and reboots.

## How it works

The widget is a **layered window with per-pixel alpha** (`UpdateLayeredWindow` with
`AC_SRC_ALPHA`): only the icon and the text are painted, the entire background has
alpha 0. That way the taskbar's acrylic background - including its 1 px highlight
line along the top edge - **shows through the widget** instead of being covered by
an opaque rectangle.

Two earlier approaches failed and were abandoned:

1. `SetParent` into `Shell_TrayWnd` - Windows 11 paints the taskbar with a XAML layer
   that covers child windows. The window was "visible" to the API and invisible on screen.
2. A topmost window with a solid background - it stood out against the acrylic, and a
   hand-painted highlight line never quite matched the real taskbar.

The window is a tool window (`WS_EX_TOOLWINDOW`), so it stays out of Alt+Tab and out
of the *Apps* list in Task Manager, like any other tray helper.

Staying above the taskbar is not a race the widget has to keep winning. The taskbar is
made the **owner** of the widget window (`GWLP_HWNDPARENT`), and Windows keeps an owned
window above its owner by itself, so raising the taskbar can no longer cover the widget
for a frame or two. Re-asserting `HWND_TOPMOST` from a `SetWinEventHook` on window
show, hide, reorder and foreground changes is kept as a fallback for other topmost
windows. Cross-process ownership was checked against the obvious risk: when the owner
process dies, the owned window survives, so an Explorer restart does not take the
widget down with it - and the owner is re-attached as soon as the new taskbar appears. Without it, closing the overflow icon flyout raises the taskbar
above the widget and it disappears until the next tick - measured at 810 ms, which is
exactly the blink you can see. The hook is throttled to one call per 30 ms.

A new horizontal position has to be measured twice in a row before the widget moves,
so a tray that briefly reports a different width while a flyout animates does not make
the widget jump and jump back.

Position (just left of `TrayNotifyWnd`) and theme are checked once per second, but the
window is only redrawn when something actually changes, so there is no flicker and
no idle cost. The widget survives Explorer restarts, resolution and DPI changes, and
light/dark theme switches. Content colour follows `SystemUsesLightTheme`, like the
rest of the taskbar.

Because it is a topmost window, it would otherwise float over fullscreen video and
games. So it behaves like the taskbar's own icons: it is **on screen only while the
taskbar itself is on screen.** Every second it checks whether the taskbar window is
visible, still inside the monitor (an auto-hidden taskbar slides out of it) and not
covered by anything - the hit test asks Windows which window owns a point inside the
taskbar. Only a window that covers the whole monitor and belongs to a process other
than the shell counts as covering it, and the widget hides only after two consecutive
checks agree. Taskbar flyouts - the overflow icon popup above all - are hosted by
explorer in windows that span the whole screen with most of it transparent, so
without the process check the widget would quietly hide about two seconds after you
open one and pop back when you close it. Fullscreen
video, games and an auto-hidden taskbar hide the widget; a merely maximized window
leaves the taskbar alone, so the widget stays. You can turn this off in the menu.

## Resilience

- A failed fetch does not wipe the last reading - the previous value stays on screen
  and the tooltip adds *(last fetch attempt failed)*.
- After a failure it retries at 30 s, 1, 2, 4 and 5 minutes instead of waiting a full cycle.
- Readings older than 3 hours are dimmed.
- Errors are written to `%APPDATA%\TaskbarWeather\error.log` (last 50 lines).
  Each time the widget hides, the log also records which window covered the taskbar,
  so an unwanted disappearance can be traced to the window that caused it.

## Configuration

`%APPDATA%\TaskbarWeather\config.json`:

| Key | Meaning |
|---|---|
| `lat`, `lon`, `place` | Location (empty = detect by IP on first run) |
| `unit` | `C` or `F` |
| `lang` | `auto`, `pl` or `en` |
| `refreshMinutes` | Fetch interval, default 15 |
| `offsetX` | Gap in pixels from the tray area, default 8 |
| `width` | Forced widget width in px; `0` = size to content |
| `iconScale` | Icon size multiplier, default 1.0 |
| `followTaskbar` | Show only while the taskbar is visible, default true |

Restart the widget after editing the file by hand.

## Notes

- IP-based location sends a request to an external service, which therefore sees your
  IP address. Pick a city manually instead and no such request is made.
- `TaskbarWeather.ps1` **must stay UTF-8 with BOM.** PowerShell 5.1 reads a BOM-less
  file as ANSI and mangles every non-ASCII character.
- The weather state variable is named `$Wx`, not `$W`. PowerShell identifiers are
  case-insensitive, so `$W` collided with the local `$w` (width) and the widget always
  rendered `--`. Do not rename it back.
