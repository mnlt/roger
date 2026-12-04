<p align="center"><img src="web/icon.png" width="112" alt="Roger's icon"></p>

<h1 align="center">Roger</h1>

<p align="center"><sub>FOR PEOPLE WITH SOMETHING TO SAY AND NO TIME</sub><br><b>Don't edit. Just ask.</b><br>Talk to the camera, tell Roger what you want, and your video is ready to post.</p>

<p align="center"><a href="https://rogerflow.com/download?utm_source=github"><b>Download for Mac</b></a> · <a href="https://rogerflow.com">Website</a> · <a href="CHANGELOG.md">What's new</a> · <a href="https://github.com/mnlt/roger/discussions">Ideas and bugs</a><br><sub>50 free credits · no account · no card · iOS soon</sub></p>

<p align="center"><img src="web/img/app.jpg" width="280" alt="You hold Space and say: “put a title that says my first day in Tokyo”">&nbsp;&nbsp;<img src="web/img/app-title.jpg" width="280" alt="Roger puts the title: “My first day in Tokyo”"><br><sub>You ask · Roger does it</sub></p>

## Nothing to learn. There's no interface.

You know what to say; editing is what stops you. With Roger you talk to it the way you'd talk to a friend who edits. The only word you need to learn: **Roger**.

| Instead of | You say |
|---|---|
| ~~Timeline~~ | *“Roger, move my last sentence to the start”* |
| ~~Keyframes~~ | *“Hey Roger, zoom in when I say Madrid”* |
| ~~Layers~~ | *“Roger, put my sales chart next to me”* |
| ~~Export settings~~ | *“Roger, this one’s for TikTok”* |
| ~~Tutorials~~ | *“Hey Roger, what can I ask?”* |

## How it works

1. **Talk.** About anything. Roger cuts the silences, the ums and the takes that went wrong.
2. **Ask.** Hold Space and say what you want, while you record or after. In any language.
3. **Post.** Ready for TikTok, Reels, Shorts or LinkedIn.

What you can ask, in your own words and **in any language**:

| | You say |
|---|---|
| **While you record** | *“here comes the best part, zoom in on my face”* · *“let me say that again”* · *“cut what I just said”* |
| **Cuts** | *“cut the last sentence”* · *“put back what you cut at the start”* · *“keep the silences”* · *“add a pause after “ready””* |
| **Order** | *“move my last sentence to the start”* · *“hook: open with my best line”* |
| **Zoom** | *“zoom in when I say ramen”* · *“a slow push-in on this sentence”* · *“a punch-in here”* · *“shake when I say boom”* · *“zoom x3 here”* · *“zoom every time I say Tokyo”* |
| **You on screen** | *“put me small in the bottom right”* · *“half screen, me on top”* · *“hide me while I explain the chart”* · *“back to full screen”* |
| **Background** | *“a beach behind me”* · *“dark blue background”* · *“a photo of Tokyo behind me”* |
| **Images and emoji** | *“a photo of a sunset in a corner”* · *“my logo top right”* · *“🔥 when I say amazing”* · *“🕶️ on my face”* |
| **Text** | *“add a title: My day”* · *“a note at the bottom: link in bio”* · *“list my three tips”* · *“the title in yellow”* |
| **Captions** | *“captions at the top”* · *“bigger captions”* · *“yellow captions on black”* · *“no captions”* · *“it’s “Roger”, not “Rojer””* |
| **Color** | *“black and white”* · *“warmer”* · *“a cinema look from here”* · *“sepia”* · *“vintage”* |
| **Transitions** | *“fade between parts”* · *“start from black”* · *“end fading to white”* |
| **Your videos** | *“put my intro video at the start”* · *“add my outro at the end”* |
| **Format and export** | *“make it for LinkedIn”* · *“make it for TikTok”* · *“export the video”* |
| **Before you record** | *“next video: keep the fillers”* · *“I’ll talk about three tips”* |
| **Every video** | *“always put my captions at the top”* · *“new shortcut: my logo bottom right”* · *“edit hook: make it 5 seconds”* |
| **Roger itself** | *“undo that”* · *“show me the original”* · *“open my videos”* · *“new video”* · *“use the other microphone”* · *“I’ll speak French”* |


## What it does

- Cuts silences, fillers, false starts and repetitions, and adds captions.
- Only what you say holding Space is for Roger: it does it and cuts it from the video. Everything else is your video.
- Titles, lists, images (yours or from the internet), emoji, zooms, filters, transitions, camera layouts and backgrounds.
- Formats for TikTok, Reels, Shorts, LinkedIn and more.
- Shortcuts: edits you teach it once and reuse in every video.
- A making-of: how your video was made, with what you asked in your own voice, to share.
- Any language your Mac can transcribe. Roger finds yours on your first video.

## Requirements

macOS 26 or later, Apple silicon.

## Install

Download [Roger.dmg](https://rogerflow.com/download?utm_source=github), open it and drag Roger to Applications. It's signed and notarized by Apple, and it updates itself.

## What it costs

Roger edits with Claude, by Anthropic. Three ways to use it:

| | |
|---|---|
| **Free** | 50 credits (about 10 minutes of video), for 3 days from when you first open Roger. No account, no card. About 50 free trials each month. |
| **Starter** · $7.99/month | 100 credits a month through Roger's server. A video takes a few credits; a change, less than one. Cancel anytime. |
| **Your own Claude key** | Bring an Anthropic API key and use Roger without limits. |

## Privacy

- Your videos stay on your Mac.
- Claude gets the text of what you say, a few frames and what you ask. Never the video or your voice.
- Roger counts anonymous usage and errors to get better. Never your video, your voice or your words. You can turn it off in Usage.

## Building from source

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). In short: `./build.sh` (needs Xcode and `xcodegen`). Without Roger's server, use your own Claude key.

## License

The code is free software under the [GNU GPL v3](LICENSE). The name and icon aren't: see [TRADEMARK.md](TRADEMARK.md). Ideas and bugs are welcome; code contributions aren't open yet: see [CONTRIBUTING.md](CONTRIBUTING.md).
