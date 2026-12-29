# A Fable review on the API credit

`bin/k3dm-fable-review` asks Fable for a review of one commit and pays from the API credit, not from the Claude plan.
You place an order; a LaunchAgent works on the orders one at a time and writes a file with the answer.
The reviewer sees a copy of that commit without its history and without the files you leave out, and it can only read.
One review costs at most $3, one check of the program at most $0.25, and nothing starts when less than $0.50 of the $10 for the day is left.
After an error of the API, a found key or an open wall the service makes a pause and refuses orders until the pause ends.

## Before the install

Open the billing page of the Claude Console and look at two things: **auto-reload is off**, and there is no credit that
you bought. Then the credit you were given is the most that can be spent, whatever this program does.

## Install

```bash
make install-fable-review
```

It makes the folders, writes the LaunchAgent and loads it. `make uninstall-fable-review` removes the LaunchAgent and
leaves the folders. The API key is the Keychain item `k3dm-anthropic-api-key` (`docs/howto/machine-setup.md`).

## The list of repositories

`~/.config/k3d-manager/fable-review-repos.list`, mode 600. One name and one full path in each line; `#` starts a comment line.

```text
sample-service /Users/me/src/sample-service
```

## One order

```bash
bin/k3dm-fable-review order --repo sample-service --commit <40 letters> --base <40 letters> --brief brief.md --leave-out docs/private.md
```

It prints the number of the order and the path of the result. `--base` adds the changes since that commit,
`--leave-out` can stand more than once, `--max-usd` sets a lower limit.

```bash
bin/k3dm-fable-review status
```

It shows the newest 20 orders, what is left for today, and the pauses. With a number it shows one order and its result.

## Codes

| Code | Meaning | What to do |
|---|---|---|
| `complete` | the answer has a verdict | read `results/<number>.md` |
| `incomplete` | the answer has no verdict as its last line | read `results/<number>.incomplete.md`; a new order if you need the verdict |
| `refused` | the order cannot work, a pause is on, or the day is used up; the reason stands beside it | repair the reason, place a new order |
| `no-key`, `keychain-locked` | the key is missing, or the Keychain is locked | store the key or unlock the Keychain, new order |
| `key-refused` | the API does not take the key; pause until midnight | look at the key in the Console, then `resume` |
| `api-error` | an error of the API or of the program, also when the credit is used up; pause until midnight | look at the Console, then `resume` or wait |
| `price-limit`, `time-limit` | the review reached its price or 30 minutes | a smaller order |
| `wall-not-proven` | the program did not prove that the reviewer stays in its folder; pause for this version | do not go on by habit: read the log first; a new version of Claude Code is checked by itself |
| `key-found` | a key stood in the order or in an answer; its text was removed; pause | find where it comes from, renew the key if it was the real one, then `resume` |
| `stopped` | the service was ended or had an error; the full limit counts | a new order |

`bin/k3dm-fable-review resume` removes all pauses. It starts no order again.

## Known limits

- A file that you leave out is left out by its path. If the commit renames it, leave out both paths.
- Other programs of your account can read the same Keychain item and change these files. The limits protect against
  errors, not against such a program.
- `--max-usd` is kept by Claude Code after each answer of the model, so one review can cost a little more than its limit.

## When the record cannot be read

`status` says "the record cannot be read", and each order is refused. The record is
`~/.local/share/k3d-manager/api-reviews.jsonl`, one JSON object in each line. Keep a copy, remove the line that is no
JSON, and count the cost of today in the Console: what is missing in the record does not count for the limit of the day.
Orders in `running/` are put away by the next start.
