<p align="center"><img src="docs/icon.png" width="128" alt="Red Pen icon"></p>

# Red Pen

Talk and draw on your Mac screen at the same time. When you finish, Red Pen pastes your words and the marked-up screenshot into Claude Code, ChatGPT, the Claude app or any other app.

I built it because screenshots broke the flow of voice mode. To show Claude a problem, I had to take a screenshot, open Markup, draw a circle, save, drag the file in, and then explain it. With Red Pen I hold one key, say "this button is too close to the edge", circle the button, and let go.

## How it works

1. Hold **left Control**. A red frame shows on the screen and Red Pen starts to listen.
2. Talk, and draw on anything with the mouse.
3. Let go. Red Pen pastes your words and the screenshot into your Claude Code window in Terminal, or into the app you were using.

You can also tap **left Control** to start, and tap it again to send.

In a terminal, Red Pen pastes the screenshot's path, so Claude Code can open it. In any other app, such as ChatGPT, the Claude app or Slack, Red Pen pastes the image itself, then your words.

If you do not draw, Red Pen sends only your words. **⌘Z** removes the last mark. **Esc** cancels. **⌃⌥D** also starts and sends.

Speech recognition runs on your Mac with Apple's Speech framework. Screenshots are saved in `~/RedPen`.

## Settings

<img src="docs/settings.png" width="420" alt="Red Pen settings window">

Click the pen icon in the menu bar and choose **Settings…** to change:

- **Start and send:** left Control, right Control or right Command
- **Pen:** colour and size
- **Paste into:** Terminal, or the app you were using
- **Send straight away:** press Return after the paste
- **Open at login**

## Install

You need macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/hichrissy/red-pen.git
cd red-pen
./build.sh
```

`build.sh` builds `~/Applications/Red Pen.app` and starts it. On the first start, macOS asks for five permissions. Red Pen needs all of them:

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Speech Recognition | To turn your voice into text |
| Screen Recording | To take the screenshot |
| Input Monitoring | To see when you tap the Control key |
| Accessibility | To paste your words and the screenshot |

If you rebuild, macOS can forget these permissions. To stop this, sign the app with your own certificate: create a code-signing certificate called `Red Pen Local Signing` in Keychain Access, and `build.sh` uses it automatically.

## Files

| File | What it does |
|---|---|
| `main.swift` | Drawing layer, speech, screenshot and paste |
| `Settings.swift` | Settings window and saved choices |
| `brand/` | Wordmark and app icon sources |
| `build.sh` | Builds, signs and starts the app |

## Licence

MIT
