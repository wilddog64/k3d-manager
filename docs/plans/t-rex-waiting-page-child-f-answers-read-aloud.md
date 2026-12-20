# t-rex page, child F (stub): answers read aloud, approvals only by tapping

**Status:** STUB — not specced, not dispatchable
**Parent:** [`t-rex-waiting-page.md`](t-rex-waiting-page.md), section "Voice input: the Hex keyboard"
**Operator words (2026-12-20):** "a question for t-rex, are we able to design a voice interact between you and me?"; then "yes", to the question "Should I write a short plan for this in t-rex, 'answers read aloud, approvals only by tapping', with January 20 as the target date?"
**Target:** landed by 2027-01-20, after the input box and the decision cards with buttons (January)
**Repos:** t-rex (the page), k3d-manager (the spoken text in the data)
**Intent approved:** pending

## What the operator gets

1. Speak with the Hex keyboard into the normal input box, read the text, tap Send. Already decided; nothing is built for it.
2. While Claude works, nothing is read.
3. When the answer is there, the device reads a short spoken version: the result and the next step. The full answer stays on the screen.
4. A decision card is read with its choices. The operator taps the answer.

## Rules

- **An approval is a tap, never a voice.** A misheard word, a TV or another person in the room must not approve anything. Spoken text that says "approve" is
  only text in the input box.
- The sound is off until it is turned on, on each device by itself. One tap stops it.
- Read aloud only: the spoken version and the cards. Never commands, file names, hashes, addresses, log lines or anything that looks like a secret.
  Without a spoken version the page says "answer is ready" and reads nothing else.
- The spoken version comes from source data, so the page treats it as untrusted: plain text, a length limit, the same secret filter as the exchange texts (child B3b).
- The voice that is built into the device does the reading. No speech service and no new network connection.

## The spoken version

Two or three plain sentences written with each answer: no table, no list, no symbols. It says when there is something to do, and where ("on m5").
One language for each sentence, so that the page can choose the voice (English or Chinese).

## To prove before a spec (on the operator's iPhone, iPad and m5)

- The browser's built-in speech (`speechSynthesis`) reads after a delay of minutes, not only right after a tap; what happens with a locked screen, in the background and
  when the page is started from the Home Screen.
- The voice used works on the device and sends no text to a server.
- A sentence in Chinese after one in English is read with the right voice.
- Reading stops when Hex starts to record, so that it does not hear t-rex.

## Not in this plan

Our own speech recognition, a wake word, listening all the time, interrupting by voice, approvals by voice, phone calls.

## Open questions (operator, one at a time, before the spec)

1. Read every answer aloud, or only when something waits for the operator?
2. The terminal version of t-rex on the Macs: read aloud there too, or only on the page?
