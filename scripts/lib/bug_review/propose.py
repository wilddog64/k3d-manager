def propose(commit, land, reviews, unavailable=False):
    if unavailable:
        return "unknown", "ledger unavailable"
    if not commit:
        return "unknown", land
    if not land:
        return "unknown", "no ledger land event for commit"
    before = [row for row in reviews if row["before"]]
    after = [row for row in reviews if not row["before"]]
    if before:
        names = sorted({row["reviewer"] for row in before})
        value = "yes (" + "+".join(names) + ")"
        slugs = ", ".join(row["slug"] for row in before)
        basis = f"ledger: review {slugs} before land" if len(before) == 1 else f"ledger: reviews {slugs} before land"
        return value, basis
    if after:
        return "no", "ledger: review only after land (" + ", ".join(r["slug"] for r in after) + ")"
    return "no", f"ledger: no review child for {land['slug']}"
