# Process-size reports

Run `make process-size [MONTH=YYYY-MM]` to write `docs/process/size/YYYY-MM.md`. The report compares the requested month with the month before. `make process-size-post` also sends its short summary to Slack. Install or remove the monthly job with `make install-process-size` and `make uninstall-process-size`.

Approvals count dated operator approval headers in plans and bugs committed by that month's end. Rules lines and headings come from the rules file at the last commit of the month. Landed tasks are distinct non-review dispatches with a land event. Corrections are resume events after the previous land and through the month's last land; the report shows their median and mean per landed task. Review dispatches count review or verify tasks started in the month. PR rows summarize merged pull requests, elapsed hours, commits since opening and qualifying reviews.

“Process grows faster than output” means landed tasks did not increase while approvals, rules lines or mean corrections rose by more than 20%. The comparison names the measures that triggered it. “Not compared” names measures with missing or zero prior data. “Not computed” means the ledger could not be read.

These numbers have limits: a rebase gives old commits a new date; a force-push hides dropped commits; a reopened PR counts its closed time; an approval dated on the last day of a month but committed after it is in no month; a merge of `main` into a PR branch counts the commits of `main` since the PR was opened; each reply of another reviewer counts as a review; approvals of documents moved to a private repository before month end are missing (tw-stock-demo, 2026-12-20); undated older approvals are not counted.

The tool does not commit the report. Claude commits it with the next docs batch.
