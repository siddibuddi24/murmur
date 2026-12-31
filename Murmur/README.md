# Murmur

The Mac app, and the iPhone keyboard in `Phone`.

## Mac

Hold right Option, talk, let go. The text appears at the cursor. Everything runs on this Mac.

- `./build.sh` builds the app and prints where it is. Copy it to Applications to install.
- `cd Core && swift test` runs the logic tests.
- `Murmur.app/Contents/MacOS/Murmur --check <folder> [clip.wav ...]` draws every screen and times the speech model.
- `Murmur --check --clean <list of clips> <out.json>` runs speech and clean-up together. `Tests/cleanup/score.py` scores the written test sentences.
- `open Murmur.app --args --rehearse <folder>` runs the real app on recorded clips instead of the microphone, with its own data (see `App/SelfCheck.swift`).
- Past dictations: `~/Library/Application Support/Murmur/history.json`. Speech model: the `Models` folder beside it.

| Folder | What it does |
|---|---|
| Core | Key timing, spacing, clipboard restore, history, dictionary, snippets, styles, style by app, voice edits, clean-up rules and the safety check. No screen or microphone |
| Shared | Slang listening and Apple's on-device model, for clean-up and for voice edits |
| App/Engine | Key listener, microphone, speech model, typing into other apps |
| SharedUI | Theme and style-training helpers, used by both apps |
| Phone | The iPhone app and keyboard |
| App/UI | Pill, Home, Style, Dictionary, Snippets, Settings, setup |

Speech uses FluidAudio (Apache 2.0) and Parakeet. The Outfit font is under the SIL Open Font License.

## iPhone

- `Phone/build.sh sim` or `Phone/build.sh phone` builds it and prints where it is. Run one at a time. To put it on the iPhone, use `renew.command`.
- The keyboard records through a hidden web view, because iOS gives keyboards no microphone of their own.
- App and keyboard share one folder: `styles.json`, `history.json`, the dictionary and the models. `timings.jsonl` holds speeds and memory, never what was said.
- Launching with `-bench` times the clean-up on made-up sentences; add `-case 3` for only one, which is enough on a locked phone.
- In the simulator, a `test.wav` in the shared folder stands in for the microphone. After reinstalling, close and reopen the app you type in.

## Sync

`SyncState.merge` (Core) decides what both devices end up with. `SyncLink` (Shared) carries it: the Mac listens under a made-up Bonjour name, and the iPhone sends its state and gets the merged one back, over TLS with the shared key in `sync.key`. What was deleted is kept beside each list in `*.deleted.json`. `Murmur --check --sync <folder>` runs only the Mac's half, on its own data.

## Renewing the iPhone app

Double-click `renew.command` or run it in Terminal, at least once every 7 days, with the iPhone unlocked and on the same Wi-Fi or plugged in. `--check` says how long is left. It builds in `~/Library/Caches/Murmur`.

It also renews by itself (`--auto-on`, `--auto-off`). A background job (`~/Library/LaunchAgents/app.murmur.renew.plist`) looks every hour and renews once under 3 days are left, trying again about every 3 hours if the iPhone can't be reached, with a notification in the last 30 hours. It runs from a copy in `~/Library/Application Support/Murmur/Renewal`, so **after changing the iPhone app, run `renew.command` by hand once**, or the job will put the old version back. The last background run is in `renewal.log` beside it.

## Styles

`Style.learn` measures habits from what the user typed; `Style.apply` writes a dictation that way, after clean-up. `StyleBook` keeps samples and the last blind test in `styles.json`. `Tests/style-writers.json` holds six made-up writers with messages kept out of training.

## Style by app

`AppStyles` maps apps and websites to a style; the user's own picks win, except that a known site beats its browser. A style that isn't taught yet counts as none. The page address is read from the browser through Accessibility, used once and never stored.

## Snippets

Saved in `snippets.json`. A phrase is swapped after clean-up and around the style, so the saved text is always typed exactly.

## Voice edits

Hold right Command over selected text and say what to change.

1. "All caps", "lowercase" and "in my casual style" are plain code.
2. The rest goes to Apple's on-device model. `Edits.spelledOut` says what a short request means.
3. `Edits.problem` refuses an answer that is unchanged, adds names or numbers, drops numbers or a question, or swaps who did what. It asks once more in other words, then leaves the text alone.
4. The result is typed only if the same text is still selected. Otherwise it is copied.

`Tests/commands*.json` hold the test requests.

## AI prompts

⌥2 turns selected text into a prompt for an AI assistant. With nothing selected it takes the last dictation, if that is under 5 minutes old, and replaces it when it still sits right before the cursor.

1. Apple's on-device model sorts the request into the ask, `Context` and `Requirements` (`App/Engine/ApplePrompter.swift`).
2. `Prompts` in Core checks every line. Made-up names, numbers and ideas go. Each thing that was said is looked for in the result and put back in the user's words if it is missing. "Don't", doubt ("I think") and file names have to survive.
3. An answer instead of a prompt is refused, and the text stays as it was. Code between ``` marks is passed on untouched.
4. In terminals and on pages that can't be changed, the prompt is copied. Pasted lines could run as commands there.

`Murmur --check --prompts Tests/prompts/<file>.txt` runs the test requests.

## Marked as wrong

The flag beside a dictation (Mac) or "Mark as wrong" in its menu (iPhone) sets `wrong` in `history.json`: what it should have said, or empty. `python3 Tests/faceoff/week.py <history.json> [<iPhone history.json>]` counts the last 7 days and lists the marked ones. `Tests/faceoff/*.tsv` are everyday sentences to speak; `score.py` there compares by meaning.

## Clean-up

0. `Spoken` writes times and web addresses the usual way, only where the words around them leave no doubt. The speech model often hears "six thirty" as 6.30, so a dot becomes a colon after words like "at" and "by", but not in a sentence about a rate, a price or a version. In plans ("how about 730?", "make it 645") a number with no dot counts too, if it ends in 15, 30 or 45 and nothing nearby is about money, weight, a room or an address.
1. Plain rules remove "um", "uh", "you know" and stutters, and put "One, ... Two, ..." on numbered lines.
2. Only sentences where the speaker changes their mind go to Apple's on-device model.
   If the edit is refused, only the clause with the correction is asked about once more.
3. `Safety` accepts an edit only if it takes words away around the correction. Added words, changed numbers, lost questions or lost sentences are refused, and the spoken words are typed instead.
