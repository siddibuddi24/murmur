<img src="docs/images/icon.png" width="96" alt="">

# Murmur

Talk instead of typing, on your Mac and iPhone. Your voice never leaves your devices.

![Murmur's home page on the Mac, with past dictations](docs/images/home.png)

Hold a key, talk, let go, and clean text appears at the cursor. On the iPhone, a keyboard does the same in any app that allows other keyboards. It's a personal project in Swift, SwiftUI, AppKit and UIKit, inspired by Wispr Flow, with no account and no subscription. The people and messages in these pictures are made up.

## What it does

**Cleans up what you said.** "Um" and repeats go away, and a change of mind is followed: "Can we meet Thursday, no, Friday" becomes "Can we meet Friday". It types what you said. It doesn't answer questions or follow orders in it.

**Writes the way you do.** Type one message three ways (casual, work, email) and Murmur learns your habits: capitals, punctuation, short words, greetings. On the Mac it picks the style that fits the app you're in.

![The three styles and what Murmur learned about each](docs/images/style.png)

**Works as an iPhone keyboard.** Tap the mic, talk, tap the check mark. The style is one tap away, and normal keys are there too.

![Listening, the finished text, and the iPhone app](docs/images/iphone.png)

**Knows your words.** Add names and slang to the dictionary, or save a short phrase that types a whole address.

| Dictionary | Snippets |
|---|---|
| ![The dictionary page](docs/images/dictionary.png) | ![The snippets page](docs/images/snippets.png) |

**Changes text by voice (Mac).** Select text, hold right Command and say "make it more polite". Undo is one click away.

![The small pill while listening, writing and after a change](docs/images/pill.png)

**Turns rambling into an AI prompt (Mac).** Talk through what you want, then press Option+2. It becomes a clear request with your context and requirements sorted into lists. It only uses what you said, so it won't add ideas of its own.

**Stays in sync.** Words, snippets and styles go between your Mac and iPhone over your own Wi-Fi, encrypted.

## Build

You need a Mac with Apple silicon and macOS 26, Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and a free Apple ID signed in to Xcode. It was built with Xcode 27.3. The signing team is read from Xcode, so there's nothing to fill in.

### Mac

```bash
Murmur/build.sh
```

It prints where the app is. Copy it to Applications and open it. The first start downloads the speech model (about 465 MB) and asks for the microphone and Accessibility, which it needs to type into other apps.

### iPhone

You need iOS 26 or later and Developer Mode turned on. App names are unique to each Apple account, so give yours its own first. Use your own word instead of `yourword`, with small letters and digits only:

```bash
grep -rl murmurkb27 Murmur/Phone Murmur/renew.command | xargs sed -i '' 's/murmurkb27/yourword/g'
```

Then, with the iPhone unlocked and plugged in:

```bash
Murmur/renew.command
```

This builds, installs and pairs the app with your Mac. Then open Murmur on the iPhone and follow its setup. It downloads about 570 MB.

With a free Apple ID, the app stops opening after 7 days. Run `renew.command` again before then, or let your Mac do it in the background:

```bash
Murmur/renew.command --auto-on
```

## How it works

1. **Speech.** Parakeet turns speech into text on the Neural Engine, through FluidAudio. A second, smaller model listens again for slang and the words you added.
2. **Clean-up.** Plain rules remove fillers and repeats. Only a sentence with a change of mind goes to Apple's on-device model.
3. **The safety check.** Code compares the model's answer with what was said. If it added words, changed a number or lost a question, your own words are typed instead.
4. **Style.** Code, not a model, applies the habits it measured, so it can't make things up.
5. **Typing.** The Mac app puts the text at the cursor and restores the clipboard. The iPhone keyboard records through a hidden web view, because iOS gives keyboards no microphone.

On 80 made-up everyday sentences spoken by computer voices, 76 came out right. The fixes behind that number were made while looking at the same sentences, so expect a little less on new ones. Of the last 30, 24 were right before any fix. A sentence typically took about 0.1 seconds, and the slowest took 1 second.

| Folder | What's in it |
|---|---|
| `Murmur/App` | The Mac app |
| `Murmur/Phone` | The iPhone app and keyboard |
| `Murmur/Core` | Clean-up, styles, dictionary, snippets, voice edits and sync, with their tests |
| `Murmur/Shared`, `Murmur/SharedUI`, `Murmur/Speech` | What both apps use |
| `Murmur/Tests` | Test sentences and scoring scripts |
| `Milestone1` | The first experiments: which model to use, and whether a keyboard can record |

[Murmur/README.md](Murmur/README.md) has the details, and [PLAN.md](PLAN.md) has the plan and test results. To run the logic tests:

```bash
swift test --package-path Murmur/Core
```

## Privacy

- Speech, clean-up and styles run on your device. There's no server, account or tracking.
- The internet is used only to download the speech models from Hugging Face.
- Past dictations stay on the device that made them, for 7 days unless you change it. Ones you mark as wrong stay longer.
- Sync goes straight between your Mac and iPhone, encrypted with a key that `renew.command` makes.
- The iPhone keyboard needs Full Access, for the microphone and to share your words with the app.

## Limits

- English only.
- Fixing a change of mind needs Apple Intelligence. Without it, you still get the other clean-up.
- iOS doesn't tell a keyboard which app it's in, so on the iPhone you pick the style yourself.
- Recording inside an iPhone keyboard isn't something Apple promises to keep working.
- The iPhone keys have no autocorrect.
- Unusual names can come out wrong until you add them to the dictionary.
- The apps aren't notarized or in the App Store. You build them for your own devices.

## License

[MIT](LICENSE). The parts made by others keep their own licenses.

## Credits

- [FluidAudio](https://github.com/FluidInference/FluidAudio) runs the speech models (Apache 2.0).
- Parakeet speech models by NVIDIA, converted by FluidInference. The app downloads them and they aren't in this repository.
- [parakeet-keyboard](https://github.com/tgrozier25/parakeet-keyboard) by Timothy Grozier, which the keyboard's recording is adapted from ([MIT](Murmur/Phone/LICENSE-parakeet-keyboard)).
- [Outfit](https://github.com/Outfitio/Outfit-Fonts), the font ([SIL Open Font License](Murmur/App/Resources/Fonts/Outfit-LICENSE.txt)).
- [Claude Amber](https://21st.dev/@serafimcloud/themes/claude-amber) by @serafimcloud, the color theme.

Built with Claude Code. Not affiliated with Apple or Wispr.
