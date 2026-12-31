# Murmur: build plan

A private, free, on-device dictation app for Mac and iPhone.
Status (2026-12-28): all eight milestones are built. What is left is daily use and fixing what it turns up.

AI prompts, added on 2026-12-31 in 1.1.0, Mac only (see Murmur/README.md):
- ⌥2 turns selected text, or the last dictation, into a clear prompt. Wispr Flow calls this Prompt Engineer. It was missing from this plan and from the list of what was left out.
- Three sets of 20 typed requests, each new when it was first run: 17, 17 and 19 came out with nothing important lost or changed. What went wrong in each set was fixed before the next. Nothing was made up in any of them. About 1 second each.
- Remaining: a detail can still get lost, a line is sometimes said twice, and languages other than English are mostly left alone.

Polish and face-off, as built (see Murmur/README.md):
- The side-by-side with Wispr Flow was skipped, so there is no claim about which is better.
- Instead, 80 new everyday sentences in computer voices through speech and clean-up (not the microphone). The first 50 went from 39 right to 47. The last 30 were unseen: 24 right at first, 29 after fixes that came from them. (Recounted on 2026-12-28: the first count let 6.30 pass for 6:30, which 1.0.1 fixes.) Typical time about 0.1 s, slowest 1.0 s.
- Fixed: a word doubled around "um", "645" for 6:45 and "seven-thirty" for 7:30, spoken web and email addresses, "deadass" after "dead as", and changes of mind inside long sentences or split over two sentences.
- The older 206 written sentences: 205 right, 1 left as spoken, 0 wrong edits.
- Remaining misses: "nah" heard as "not", and unusual surnames (the dictionary is for those).
- A dictation can be marked as wrong on both devices, with the right text on the Mac. Marked ones are kept past 7 days. `Tests/faceoff/week.py` sums up the week.

Sync and renewal, as built (see Murmur/README.md):
- Words, snippets and styles sync both ways over the home Wi-Fi. Past dictations and settings stay on each device. The newest change wins and deleted things stay deleted.
- The iPhone asks and the Mac answers while Murmur is open. The app asks every few seconds while it is in front; the keyboard asks each time it opens, so the app rarely needs opening.
- Pairing needs no code: the renew command makes a random key and copies it to the iPhone. The link is encrypted with it, and a wrong key or junk is refused.
- Snippets now work on the iPhone too, with their own page. This was added because the plan promised snippets would sync.
- `Murmur/renew.command` renews, installs and pairs. Reinstalling alone keeps the old end date, so it asks Apple for a new signature. Run twice for real: 82 s the first time, and the end date moved from January 2 to January 3, 7 days from the run.
- Since 2026-12-27 it also renews by itself: a background job on the Mac tries from 3 days before the end date. Tested once for real from the background; not tested with a locked iPhone.
- Both apps show the end date. The Mac menu warns from 2 days before, the keyboard from 1 day before.
- Tested: 60 rounds of random changes always ended the same on both sides; app and keyboard in the simulator against a test copy of the Mac app; finding each other by name between two test programs on this Mac.
- Still to confirm: real Mac to real iPhone. Wi-Fi that keeps devices apart (some schools and hotels) will block it.

iPhone keyboard, as built (Murmur/Phone, see Murmur/README.md):
- Replaces the milestone 1 test app and keeps its place on the phone, so permissions, downloads and dictionary carried over.
- Same clean-up and styles as the Mac. The style chip offers As spoken, Casual, Work and Email, and can be changed while talking. Search and address boxes get no style and no final period.
- Also: cancel while talking, and an Insert button if the user left the app before the text was ready. The app has setup, a place to try it, style training, Dictionary and Recent (kept 7 days by default).
- Clean-up on the real iPhone, 8 made-up typed sentences: all 8 sensible. The 6 with a change of mind took 0.32 to 0.65 s, the other 2 under 0.05 s. It was 2.2 to 3.1 s in milestone 1. This excludes speech.
- Simulator with computer voices, not the microphone: Messages and Safari's address box correct for As spoken, Casual and Email, cancel, Insert, half-second clips and dark mode. Apple's model does not run there, so changes of mind were only tested on the phone, as typed text.
- No mockups were shown first, although section 7 asks for them: the keyboard already existed.
- Voice edits are not on the iPhone.
- Apps left open during an install can lose the keyboard until they are closed and reopened.
- Still to confirm on the iPhone: the microphone, load time, memory, speed from stop to text, and the four apps.

Slang and dictionary, as built:
- A second model (Parakeet CTC 110M, about 100 MB) listens for a short list of slang and the user's own words. Plain spelling rules handle swaps such as "hold on" to "holon". The code is shared by both apps (Murmur/Shared, Murmur/Core).
- Computer voices, slang words right: 30 to 59 of 80 on the newest set (54 before one rule that came from that set), 19 to 32 of 80 on a harder set. Ordinary clips changed: 0 of 256 across both.
- Mac: select a word, then Control-Command-A or right-click, Services. iPhone: select a word, then the button on the keyboard.
- iPhone keys have no autocorrect or suggestions.
- Still to confirm: slang in the user's real voice, Control-Command-A in other apps, memory and load time of the slang model on the real iPhone.

Clean-up on the Mac, as built (see Murmur/README.md):
- Rules handle fillers, stutters and numbered lists. Only changes of mind go to Apple's model, and the safety check may refuse its edit.
- Apple's model was chosen over Gemma on the same 80 unseen sentences: 77 against 74 right, about half the time, no extra memory.
- A second unseen set of 50 scored 46 right, 1 left as spoken and 3 wrong edits (6%). The causes were fixed, so all three sets now show no wrong edits, but they are no longer unseen.
- 24 new sentences spoken by computer voices, through speech and clean-up (not the microphone or typing into apps): 0 wrong edits, 1 correction left as spoken, 1 misheard word.
- Still to confirm: the user's real voice.

Styles on the Mac, as built:
- Habits are applied by code, not by the model. Given the samples, Apple's model invented recipients ("Dear Alex"), wrote "[Your Name]" and answered one message.
- Six made-up writers, 18 messages kept out of training: 14 came out exactly as written, and the writer's own style was the closest of all in 18 of 18. The samples and the answers were both written by Claude, so the user's blind test is the real measure.
- 2,884 rewrites of the clean-up sentences: no number, question or name-greeting changed; the 8 flagged were "Nah" becoming "No" in email. 1,728 greeting rewrites: none broken.
- A style takes under 1 ms for most messages, about 40 ms on first use.
- A greeting or sign-off is added only when a greeting was spoken, so replies stay plain.
- Not done: emoji are not copied.

Snippets, voice edits, history and style by app, as built (see Murmur/README.md):
- Snippets: a saved phrase becomes its full text, alone or inside a sentence. The saved text is never cleaned up or restyled.
- Voice edits ("command mode"): select text, hold right Command, say the change. The key can be changed or turned off. Apple's model does the edit and a check in code may refuse it; the text then stays as it was.
- Voice edits, first look at 20 new typed requests (before the last fixes): 17 right, 1 lost its main point ("less desperate" dropped "text me back"), 2 left alone. Median 0.6 s, slowest 1.8 s, before speech. One of the two came from a misspelled "Wednesday" and is fixed.
- Weak spot: "make this shorter" sometimes changes nothing, mostly when the text itself quotes an order or a question.
- Style by app: Messages, WhatsApp, Discord and similar are casual; Slack, Teams, Zoom work; Mail, Outlook and similar email. Known sites (Gmail, Slack, WhatsApp) count in a browser. All can be changed per app. A style not taught yet writes as spoken.
- History is the Home page, not a page of its own: search, copy, what was said, edits with the original, style used, delete one or all.
- Real app, TextEdit, computer-voice clips instead of the microphone: snippet alone, snippet in a sentence, casual style by app, four voice edits, Undo, nothing selected and clipboard restore all correct. Edits took 0.1 to 1.5 s in total.
- "Make this shorter" did nothing on ordinary messages at first. Small talk is now cut by code before the model runs; 8 of 8 ordinary messages get shorter, some only a little.
- A name from the model's own examples once leaked into an edit ("Leo and I"). Such names are now refused.
- Still to confirm: the user's voice, voice edits and style in Messages, Slack and browsers, reading the page address in each browser.

## 1. Starting point (checked 2026-12-26)

| Item | Found |
|---|---|
| Mac | M3 Pro, 18 GB memory, macOS 26.6.2, 419 GB free |
| iPhone | iPhone 16 Pro, iOS 27.2.1, paired with this Mac |
| Tools | Xcode 27.3, xcodegen, Homebrew |
| Apple account | Free personal team: iPhone installs expire after 7 days; no iCloud or push |

## 2. Requirements

Must have
- R1. Dictate into any text field on Mac by holding a key, or hands-free.
- R2. Dictate into any app on iPhone from a custom keyboard, without leaving the app.
- R3. All speech and text processing on the user's own devices. No subscription, no word cap.
- R4. Clean-up: fillers, self-corrections, punctuation, lists.
- R5. Three writing styles (casual, semi-casual, professional) learned from the user's own samples.
- R6. Never answer, obey or add to what was dictated. Never change a name or number.
- R7. If clean-up fails or is slow, still insert the plain transcript. Never lose a dictation.

Should have
- R8. Personal dictionary, snippets, command mode, history, paste-last, whisper support.
- R9. Style chosen automatically by app on Mac.
- R10. Style, dictionary and snippets sync between Mac and iPhone.

Speed targets (to be measured)
- Mac: under 1 s from key release to text for a 10 s dictation.
- iPhone: plain text under 1 s after stop; cleaned text under 2 s.

## 3. Architecture

Swift and SwiftUI throughout. One shared package, two apps, one keyboard extension.

    MurmurCore (shared)   rules, styles, dictionary, snippets, validator, history, sync format
    Murmur Mac            menu bar app, hotkeys, floating pill, text insertion
    Murmur iPhone         setup, style training, history, settings, sync
    Murmur Keyboard       mic, style chip, basic editing keys

Pipeline, the same on both devices:

    mic -> speech model -> rules -> rewrite model -> validator -> insert
                             |                          |
                             +---- used if the rewrite fails, stalls or is rejected

- Speech: Parakeet 0.6B through FluidAudio (Apache 2.0), on the Neural Engine.
  v2 for English; v3 if other European languages are wanted.
- Rules (plain code, no AI): fillers, dictionary, snippets, spoken punctuation, numbered lists.
- Rewrite: a small local model prompted with the user's style samples.
  Mac: Apple's model, with Gemma 4 E2B as the backup. Chosen by test in milestone 1 (both 41 of 46;
  Qwen3.5 2B got 32). Compared again in milestones 3 and 4.
- Validator (plain code): rejects output that adds content, changes a number or name,
  answers the speaker, or changes length too much.

### Apple's built-in model (retested in milestone 1)
The first tests used weak prompts and made it look unusable. With the examples given as earlier
conversation turns, it scored 35 of 40, up from 20. It is now the leading choice for the iPhone,
always behind the validator. See Milestone1/RESULTS.md.

### iPhone constraints
- Keyboards cannot open the microphone directly. Recording works through a hidden web view
  inside the keyboard. It uses public APIs, but Apple does not promise it will keep working.
- Others measured a keyboard memory cap of about 177 MB. Parakeet fits because the Neural
  Engine holds its weights outside that cap. Gemma and Qwen on the GPU do not fit.
- iPhone rewrite options, in test order: Apple's model behind the validator; the Mac's model
  over home Wi-Fi when reachable; rules only.
- Since iOS 26.4 a keyboard cannot tell which app it is in, so style is a tap, not automatic.
- Fallback if in-keyboard recording breaks: open the app, record, swipe back.

## 4. Style training

1. The app shows one everyday situation. The user writes it three ways: casual text,
   workplace message, professional email. Same content, so only the style differs.
2. Optional: two or three short extras per style, or pasted real messages.
3. The app measures habits per style: capitals, end punctuation, abbreviations, emoji,
   greeting and sign-off, sentence length.
4. Code applies the measured habits. No model is used (changed 2026-12-27, see below).
5. Short words ("shld", "js") come from the sample. In casual each one has its own switch.

This is example-based, not model training. Three paragraphs are too few to fine-tune well.

## 5. Milestones

Each ends with something to try and a pass mark. Work stops there for approval.

| # | Milestone | Done when |
|---|---|---|
| 1 | Prove the risky parts | A bare test keyboard records and transcribes on the real iPhone with the free account; the Mac rewrite model is chosen from a scored test |
| 2 | Mac dictation | Hold a key, speak, and text lands in Notes, Messages, a browser and Slack or similar |
| 3 | Clean-up | Passes the test set: no answered dictations, no changed names or numbers |
| 4 | Your three styles | Training screen works; the user picks their own style in a blind test at least 8 times in 10 |
| 5 | Rest of the Mac features | Dictionary, snippets, command mode, history and per-app style all work |
| 6 | iPhone keyboard | Dictation with clean-up and style chip in Messages, Mail, Notes and WhatsApp |
| 7 | Sync and weekly renewal | A dictionary word added on Mac appears on iPhone; one command renews the iPhone install |
| 8 | Polish and face-off | Side-by-side against Wispr Flow; a week of daily use; fix what is found |

If milestone 1 fails on the iPhone, the fallback route is designed before anything else is built.

## 6. Testing

- Fixed set of about 60 phrases: self-corrections, lists, names, numbers, slang, questions,
  and instructions that must be typed, not obeyed. Run after every change.
- About 20 real voice clips from the user, including whispering and background noise.
- Unit tests for rules, validator, dictionary and snippets.
- Insertion check across the user's real apps, including that the clipboard is restored.
- Speed and memory logged per dictation, on device only.

## 7. Design

- Mac: menu bar icon plus a small floating pill at the bottom of the screen that shows
  listening, thinking and done. One window: Home, Style, Dictionary, Snippets, History, Settings.
- iPhone keyboard: a bar with status, mic and "Add to dictionary" above normal typing keys; with a style chip and a cancel button. It shows "listening" only once the mic is truly live.
- Native look, light and dark, no account and no sign-in.
- Theme: Claude Amber by @serafimcloud, light and dark, Outfit font, 16 px corners.
  Layout: compact text, thin lines, rows grouped in rounded boxes, one accent colour. The pill springs in.
- Mockups are approved before the UI in milestones 2 and 6 is built.

## 8. Not included

Blocked by Apple or by the free account
- Automatic style by app on iPhone.
- iCloud sync. Replaced by Wi-Fi sync at home.
- Permanent iPhone install. Weekly renewal, or the paid program at 99 USD a year.
- Guaranteed in-keyboard recording across future iOS versions, or in Lockdown Mode.
- The larger rewrite models inside the iPhone keyboard.

Left out by choice
- Meeting notetaker (possible later).
- 100+ languages. English first; v3 covers 25 European languages.
- Autocorrect and word suggestions on the iPhone keyboard (the typing keys themselves were added on 2026-12-27).
- Automatic file tagging in Cursor and Windsurf.
- Team features, admin, calendar and Slack connections, Windows, Linux, Android.

## 9. Downloads needed in milestone 1

| What | From | Approximate size |
|---|---|---|
| FluidAudio | GitHub, FluidInference | small source package |
| Parakeet 0.6B v2 | Hugging Face, FluidInference | 443 MB |
| Gemma 4 E2B, 4-bit | Hugging Face, MLX build | 3.6 GB (memory figure; download similar) |
| Qwen3.5 2B, 4-bit | Hugging Face, MLX build | 1.5 GB |
| MLX Swift, plus its Hugging Face tokenizer packages | GitHub | small source packages |
| Metal Toolchain (approved, installed) | Apple, through Xcode | 839 MB |

## 10. Sources

- Wispr features: https://wisprflow.ai/features
- Wispr plans: https://docs.wisprflow.ai/articles/9559327591-flow-plans-and-what-s-included
- Wispr hands-free: https://docs.wisprflow.ai/articles/6391241694-use-flow-hands-free
- Wispr on iOS 26.4: https://docs.wisprflow.ai/articles/6269634092-adapting-to-ios-26-4
- In-keyboard recording and speech on iPhone 16 Pro, iOS 27.2.1: https://github.com/lucharo/voice2text/issues/243
- Parakeet in a keyboard, memory and speed (MIT): https://github.com/tgrozier25/parakeet-keyboard
- Hidden web view technique (MIT): https://github.com/stephancill/ios-keyboard-dictation
- Memory cap and mic delay: https://github.com/nervouna/InkFlow/issues/355
- Apple staff on keyboard microphone access: https://developer.apple.com/forums/thread/854736
- Return-to-app change: https://superwhisper.com/docs/common-issues/ios-26-keyboard-changes
- Free account limits: https://developer.apple.com/support/compare-memberships
- FluidAudio: https://github.com/FluidInference/FluidAudio
- Rewrite model guidance: https://www.typewhisper.com/en/addons/local-llm-mlx/
- Clean-up design advice: https://github.com/kenodressel/sabbel/issues/4
