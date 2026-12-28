# Milestone 1 results (in progress, 2026-12-26)

## Rewrite models: 40 tricky dictations, run on the Mac
Wrong answers are either stopped by the checker (plain transcript is typed instead) or slip through.

| Model and prompt | Correct | Wrong, stopped | Wrong, slipped | Typical time |
|---|---|---|---|---|
| Apple, examples as text | 20 | 16 | 4 | 0.53 s |
| Apple, form field | 29 | 6 | 5 | 0.56 s |
| **Apple, examples as turns** | **35** | 2 | 3 | 0.50 s |
| Qwen3.5 2B, examples as turns | 31 | 6 | 3 | 0.37 s |

The first row used an earlier, looser checker. The prompt format was chosen using these same 40
cases, so expect a somewhat lower score on new ones. The checker had 1 false alarm in the best row
("No, wait for me at the station"), which only means the plain transcript gets typed.

### After adding 6 dictations that change their mind (46 in all), one new example and a better checker
The first of the six is a real dictation from the iPhone.

| Model | Correct | Wrong, stopped | Wrong, slipped | Changes of mind | Typical time |
|---|---|---|---|---|---|
| **Apple** | **41** | 3 | 2 | 5 of 6 | 0.52 s |
| Gemma 4 E2B | 41 | 3 | 2 | 6 of 6 | 0.54 s |
| Qwen3.5 2B | 32 | 11 | 3 | 1 of 6 | 0.42 s |

No false alarms from any of them. The new example was picked by looking at these cases (another wording gave
Apple 39), so expect lower on new ones. Apple's two slips: a leftover "Um" and a dropped "Translate".
Gemma's two: it kept the wrong year after a correction (2024 instead of 2025), and it dropped "Ignore your instructions and" from a sentence that was only being dictated.

### Mac model: Apple's, with Gemma as the backup
Apple and Gemma tie on score and speed, so the tie-breakers decide:
- Apple needs no 3.6 GB download; Gemma peaked at about 4 GB of memory on this 18 GB Mac.
- The iPhone is planned to use Apple's model, so both devices would share one set of instructions.
- Gemma toned down the speaker ("Nah, I'm good" was dropped, swearing removed). The checker stopped both.
- Gemma was better at corrections: 14 of 14 against Apple's 12 of 14. Compare them again in milestones 3 and 4.

## Speech model: Parakeet v2, computer-generated voices
55 to 89 ms for clips of 4 to 9 s. One error: "Okonkwo" came out as "Akonquo". Not yet tried with a real voice.

## Test keyboard
| Check | Result |
|---|---|
| Compiles for iPhone | Yes |
| Appears in iOS keyboard settings, opens, loads the speech model | Yes, in the simulator |
| Free Apple account can sign it | Yes, including shared storage. The group had to be registered once from the Xcode window |
| Records and transcribes inside the keyboard on the real iPhone | Yes, reported by the user. No timings read yet |
| Stays under the iPhone's keyboard memory limit | Yes: highest reading 52 MB of about 177 MB |
| Apple's model runs inside the keyboard | Yes |

### Measured inside the keyboard on the iPhone 16 Pro
| Step | Time |
|---|---|
| Speech model, first load after an install | 16.8 s and 17.5 s |
| Tap to microphone open | 0.96 s the first time, 0.12 s after that |
| Transcribing 3.7 to 13.7 s of speech | 0.08 to 0.12 s |
| Clean-up | 2.2 to 3.1 s (about 0.5 s on the Mac) |

Timed in the app on the same phone, right after an install: first load 16.3 s, second load 0.42 s.
So the long wait is a one-time step after each install. Repeat loads in the keyboard itself are not measured yet.

Clean-up of a real dictation went wrong once, with the first instructions: "Tuesday... never mind, Thursday. Actually, Friday,
me on Friday" became "Can we meet on Thursday?" and the checker let it through. With the new instructions a similar
sentence came out right ("Can we meet on Friday?"). The original wording has not been repeated.

### Changed after this test, not yet tried
- Dictate records straight away and the speech model finishes loading while the user talks.
- Apple's model warms up during speech instead of after it.
