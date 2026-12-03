# TAIChromeCDP

**Unit:** `aichromecdp.pas`  
**Package:** `openai_input.lpk`  
**Palette:** `AI Input`  
**Status:** Beta  
**Platforms:** Windows, Linux

## Overview

`TAIChromeCDP` connects Lazarus/Free Pascal applications to an external Google Chrome (or Chromium) instance using the **Chrome DevTools Protocol (CDP)** over HTTP + WebSocket (RFC 6455) on top of `TAISocketTCP`.

It requires no browser extensions and no external WebSocket DLLs.

## Starting Chrome with CDP

Chrome must be launched with `--remote-debugging-port` and a dedicated `--user-data-dir` (required on Chrome 136+):

- **Windows:** `runtime/chrome/start_chrome_cdp.bat [port] [user-data-dir]`
- **Linux:** `runtime/chrome/start_chrome_cdp.sh [port] [user-data-dir]`

See [runtime/chrome/README.md](../../../runtime/chrome/README.md) for manual commands (32-bit/64-bit) and protocol details.

## Published Properties

| Property | Type | Default | Description |
|---|---|---|---|
| `Host` | `string` | `'127.0.0.1'` | Chrome CDP host |
| `Port` | `Integer` | `9222` | Chrome CDP TCP port |
| `TargetIndex` | `Integer` | `0` | Page tab index to attach when calling `Connect` |
| `ConnectTimeoutMs` | `Integer` | `3000` | TCP/HTTP/handshake timeout in ms |
| `CommandTimeoutMs` | `Integer` | `5000` | Timeout waiting for CDP command response in ms |

## Runtime Properties (Read-Only)

| Property | Type | Description |
|---|---|---|
| `Connected` | `Boolean` | True when WebSocket CDP session is active |
| `ActiveTargetID` | `string` | Attached Chrome target ID |
| `ActiveURL` | `string` | Last known URL of the attached tab |
| `ActiveTitle` | `string` | Last known page title |
| `WebSocketURL` | `string` | Active `ws://...` debugger endpoint |
| `LastError` | `string` | Last error message |

## Main Methods

### Connection & Discovery
- `ListTargets(out ATargets: TJSONArray): Boolean` — queries `GET http://Host:Port/json`.
- `NewTab(const AURL: string = 'about:blank'): Boolean` — opens a new tab via `/json/new` and attaches to it.
- `Connect(ATargetIndex: Integer = -1): Boolean` — attaches to the specified `page` target.
- `ConnectToWebSocketURL(const AWSUrl: string): Boolean` — connects directly to a `ws://...` debugger URL.
- `Disconnect` — closes the WebSocket/TCP connection.

### Low-Level CDP & Events
- `SendCommand(const AMethod: string; AParams: TJSONObject = nil; ATimeoutMs: Integer = -1): TJSONObject`
- `ExecuteCommand(const AMethod: string; AParams: TJSONObject = nil): Boolean`
- `PollEvents(ATimeoutMs: Integer = 10): Integer`

### Navigation & State
- `Navigate(const AURL: string): Boolean`
- `Reload(AIgnoreCache: Boolean = False): Boolean`
- `GoBack: Boolean` / `GoForward: Boolean`
- `GetCurrentURL(out AURL: string): Boolean`
- `GetPageTitle(out ATitle: string): Boolean`
- `GetPageHTML(out AHTML: string): Boolean`
- `CaptureScreenshot(AStream: TStream; const AFormat: string = 'png'; AQuality: Integer = 85): Boolean`

### Mouse, Keyboard & DOM
- `MouseMove(X, Y: Double): Boolean`
- `ClickAt(X, Y: Double; const AButton: string = 'left'; AClickCount: Integer = 1): Boolean`
- `MouseWheel(X, Y, DeltaX, DeltaY: Double): Boolean`
- `InsertText(const AText: string): Boolean`
- `SendKey(const AKey, ACode: string; AVirtualKeyCode: Integer): Boolean`
- `EvaluateJS(const AExpression: string; out AResultValue: string; AAwaitPromise: Boolean = True): Boolean`
- `ClickSelector(const ACSSSelector: string): Boolean`
- `SetValueSelector(const ACSSSelector, AValue: string): Boolean`

## Events

- `OnLog: TAIChromeCDPLogEvent`
- `OnConnected: TNotifyEvent`
- `OnDisconnected: TNotifyEvent`
- `OnEvent: TAIChromeCDPEvent` — asynchronous CDP events (e.g. `Page.frameNavigated`)

## Sample

- `pacote/samples/AI Input/chrome_cdp_sync_demo/` — bidirectional sync demo mirroring Google Chrome inside `TChromiumWindow` and forwarding clicks, text input, `Enter`, navigation, and screenshots back to Chrome via `TAIChromeCDP`.
