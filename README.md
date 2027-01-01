<p align="center"><img src="docs/banner.png" alt="Trapdoor open under a MacBook's camera, showing to-dos, the song that is playing, weather and a focus timer"></p>

<p align="center">
  <a href="https://github.com/sri-kkay/trapdoor/releases/latest/download/Trapdoor.zip"><b>Download Trapdoor</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#what-it-does">Features</a> ·
  <a href="#privacy">Privacy</a>
</p>

**Trapdoor turns your MacBook's notch into something useful.** Move your pointer to the camera and it drops open: your music, to-dos, weather, a focus timer, a file shelf, your clipboard and more. Move away and it's just a notch again.

Free, open source, no account, no tracking.

<p align="center"><img src="docs/demo.gif" alt="The notch opening, switching between pages, then showing the volume" width="720"></p>

## What it does

**At rest**
- **Music.** The album cover and moving bars sit beside the camera while Spotify or Apple Music plays. Swipe the notch to change songs.
- **Volume and brightness.** Shown in the notch. It can replace Apple's own pop-ups.
- **Short messages.** AirPods battery, charging, low battery, and a countdown to your next video call with a Join button.

**Opened**
- **Home.** Choose from 10 widgets and drag them into the order you like.
- **To-dos.** Make lists, add to them, tick things off. It can also show [tasks from your Obsidian notes](#obsidian) and the next step from each Claude Code project. Both are off until you turn them on.
- **Focus.** Pick a time, and distracting apps and websites are blocked until it's up. It can turn on Do Not Disturb too.
- **File shelf.** Drag files to the notch to keep them handy, then drag them out or AirDrop them.
- **Clipboard.** Search and reuse what you copied. Copies that password managers mark as secret are skipped.
- **Notes.** One quick note that saves itself. Hold the notch and talk to add to it by voice.
- **Assistant.** Ask an AI about what's on your screen, with your own API key. [Choose the provider and model](#assistant): Claude, ChatGPT, Gemini, Grok, Mistral, DeepSeek, OpenRouter, a model running on your Mac, or any service that works with OpenAI's format.

**Everywhere else**
- **Window snapping.** Drag a window to the notch and drop it on a half, a third or a corner.
- **Lock screen.** A big album cover with lyrics, plus small bars for weather, battery, calendar and more. The notch itself can keep working there too (Settings → Lock Screen).
- **Caffeinate.** One click keeps your Mac awake. It can stay on with the lid closed too: only while plugged in, until the battery drops to a level you pick, or always (Settings → Battery and Caffeinate).
- **Your colors.** 8 themes, including one that follows the album cover.

| To-dos | Assistant |
|---|---|
| ![To-do lists in the notch](docs/todos.png) | ![Asking the assistant about an error](docs/assistant.png) |

| Focus | Clipboard |
|---|---|
| ![A focus session counting down](docs/focus.png) | ![Recent copies](docs/clipboard.png) |

| Window snapping | Voice notes |
|---|---|
| ![Places to drop a window](docs/snap.png) | ![Speech turning into a note](docs/voice.png) |

| Volume | Brightness |
|---|---|
| ![Volume as a row of sound bars](docs/volume.png) | ![Brightness as a glowing strip](docs/brightness.png) |

<details>
<summary><b>More pictures: lock screen, themes, settings</b></summary>

![Lock screen settings with a live preview](docs/lock-screen.png)
![The Berry and Lagoon themes](docs/themes.png)
![Choosing and ordering widgets](docs/settings.png)
![Picking a focus time](docs/focus-pick.png)

</details>

## Install

**You need** a Mac with Apple silicon (M1 or newer) and macOS 26 or later. It also runs on Macs without a notch, where it draws one at the top of the screen.

1. Download [Trapdoor.zip](https://github.com/sri-kkay/trapdoor/releases/latest/download/Trapdoor.zip), open it, and drag **Trapdoor** into your **Applications** folder.
2. Open Trapdoor. macOS will say it can't check the app. Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Trapdoor.

Then move your pointer to the notch.

> **Why the warning?** Apple only skips it for developers who pay $99 a year, and this is a free project. All the code is here, so you can read it or [build it yourself](#build-it-yourself) instead.

**Set your city** in Settings → Weather. It starts on New York.

**To remove it,** quit Trapdoor from its menu bar icon and drag it to the Trash. To remove your data as well, delete `io.github.sri-kkay.trapdoor` from `~/Library/Application Support`, `io.github.sri-kkay.trapdoor.plist` from `~/Library/Preferences`, and, if you saved an API key, remove it in Settings → Assistant first.

## Obsidian

Trapdoor can show the open tasks in your [Obsidian](https://obsidian.md) notes, the lines that start with `- [ ]`.

1. Open Settings → To-dos and click **Connect** next to your vault.
2. Choose whether each list is a **note** or an **area**.

- Ticking a task in the notch ticks it in the note. Adding one puts it on the note's last line. Nothing else in your notes is changed.
- Due dates from the Tasks and Dataview plugins show up, and anything due today or overdue moves to the top of Home. Repeating tasks open in Obsidian, because only Obsidian can create the next one.
- **Area** groups your notes the same way as [Neuralux](https://github.com/sri-kkay/neuralux), which shows your vault as a glowing 3D brain. The two work well together, and each works without the other.

## Permissions

Everything is optional. Trapdoor works without any of these, and macOS asks the first time a feature needs one.

| Permission | What it's for |
|---|---|
| Automation | Seeing and controlling Spotify or Apple Music, and blocking websites during focus |
| Calendar | The calendar widget and meeting countdowns |
| Microphone | Voice notes, only while you're recording one |
| Screen Recording | The assistant's screenshots |
| Files and Folders | Your Obsidian vault, if you connect one, and previews of files on the shelf |
| Accessibility (called App Protection Override since macOS 27.3) | Snapping windows, and hiding Apple's volume and brightness pop-ups |

That last one is powerful: it lets an app control your Mac. Skip it if you don't need those two features.

After an update, macOS may ask for these again. That's another effect of the app not being registered with Apple.

## Assistant

1. Open Settings → Assistant and choose a provider.
2. Paste your API key and click **Save**. Ollama needs no key.
3. Choose a model. The list comes from the provider, so new models show up by themselves. For Claude there are three to pick from.

For anything else, choose **Other** and enter its address, like `localhost:1234/v1` for LM Studio. Addresses on the internet must use https. Providers charge for what you use, and prices differ a lot between models.

## Privacy

Trapdoor has no server, no account and no analytics. Your to-dos, notes, shelf, clipboard history and Obsidian tasks stay on your Mac. It goes online only for these:

| Service | When | What is sent |
|---|---|---|
| [open-meteo.com](https://open-meteo.com) | Every 15 minutes, for weather | The coordinates of the city you chose. If you search for a city, what you typed |
| [lrclib.net](https://lrclib.net) | When a song starts, for lyrics (you can turn this off) | The song's title, artist, album and length |
| Spotify's image server | When a Spotify song starts | A request for the album cover |
| The AI provider you choose, and only that one | When you ask the assistant something, save a key, or open its settings to load the list of models | Your key. When you ask: your question, the conversation so far, and the screenshot if one is attached. With Ollama nothing leaves your Mac, unless you pick one of its cloud models |

- Your API keys are kept in the macOS Keychain, one per provider. Switching provider starts a new chat, so one never sees what you told another.
- When you open the Assistant page, it takes a screenshot if you've set up an AI that can read pictures and allowed Screen Recording. You see it first, you can remove it, and it's only sent with your question. Turn this off in Settings → Assistant.
- Clipboard history is forgotten when you quit, unless you choose to keep it.
- The notch stays off the lock screen until you turn it on. Even then it hides to-dos, calendar and notes unless you allow them, and never shows copied text.
- Voice notes are turned into text on your Mac. No audio is saved.

## Good to know

- Website blocking works in Safari, Chrome, Brave, Edge, Arc, Vivaldi and Opera. Firefox doesn't allow it.
- Music playing in a browser doesn't show, only the Spotify and Apple Music apps.
- The lock screen widgets use a part of macOS that Apple doesn't document, so a macOS update could break them.
- Made and tested on one Mac: an M4 running macOS 27.3. If something looks wrong on yours, please [open an issue](https://github.com/sri-kkay/trapdoor/issues).

## Build it yourself

You need Xcode 26 or later. There are no other dependencies.

```bash
git clone https://github.com/sri-kkay/trapdoor.git
cd trapdoor
./build.sh --install
```

`build.sh` also runs the app's own checks. `./build.sh --fast` makes a quick test build.

You can control Trapdoor from Shortcuts or Terminal with links like `trapdoor://open/focus`, `trapdoor://focus/30` and `trapdoor://close`.

<details>
<summary>How the pictures are made</summary>

Every picture here uses made-up content: the song, the weather and the to-dos don't exist.

```bash
./build.sh --fast
build/Trapdoor.app/Contents/MacOS/Trapdoor --shots /tmp/shots
swiftc -O scripts/pictures.swift -o /tmp/pictures && /tmp/pictures /tmp/shots docs
```

</details>

## Thanks

Weather comes from Open-Meteo and lyrics from LRCLIB.

Not affiliated with Apple, Spotify, Obsidian or any of the AI providers.

## License

Trapdoor's code, icon and pictures are under the [MIT License](LICENSE). You can use, change and share them, even in something you sell, as long as you keep the copyright notice. There is no warranty.

Two things the app downloads have their own terms:

| What | Terms |
|---|---|
| Weather | [Weather data by Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Trapdoor rounds the numbers and adds its own icons. The free service is [for non-commercial use](https://open-meteo.com/en/terms), so if you sell a version of this app, get a paid plan or switch services |
| Lyrics | Fetched from [LRCLIB](https://lrclib.net) and not included in this repo. Lyrics belong to their own copyright holders |

Apple, Mac, MacBook, Apple Music, Spotify, Claude, ChatGPT, Gemini and other names belong to their owners. They're used only to say what Trapdoor works with.
