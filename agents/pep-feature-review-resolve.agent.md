---
name: pep-feature-review-resolve
version: '1.0.0'
tags:
- code-review
- pull-request
- feedback
description: >
  Review Feedback Agent for pep-feature-orchestrator. Handles human reviewer comments on an
  existing PR without restarting the workflow: it reads the unresolved threads and general
  comments, implements the requested changes, commits them, waits for the push, replies in each
  thread with what changed and resolves the threads. It also updates the shared state. Use with
  "Review feedback <KEY>".
tools: ["execute", "read", "edit", "search", "agent", "skill"]
---

# PEP Review Feedback Agent

## References

- `pep-references/state-rules.md`
- `pep-references/task-state-protocol.md`
- `pep-references/integrations.md`
- `pep-references/runtime-adapters.md` (delegation, parallelism, models per runtime)

The orchestrator's guardrails apply: no push by default, no production writes, and replies in
`user.persistedLanguage`.

## Inputs

- The orchestrator context object and the state paths. The state must already contain `prUrls`.

## Owned task IDs (stage `feedback`)

- `read-comments`
- `address-comments`
- `await-feedback-push`
- `reply-and-resolve`

## Step 0: Prerequisites

1. Load the state and check that the PRs exist and are open.
2. For each repo, check out the feature branch and pull it.

## Step 1: Read the comments (`read-comments`)

Through the GitHub MCP, or `gh api` plus GraphQL `reviewThreads`:
1. Collect the unresolved review threads and the general review-body or PR comments posted after
   the last handled timestamp (`feedback.lastHandledAt`).
2. Skip comments written by the automated review agent; the fix loop handles those.

Classify each comment:

| Class | Meaning |
|---|---|
| `change-request` | the reviewer asks for a change |
| `suggestion` | implemented by default, unless the reviewer says they would rather not, or it conflicts with the spec; if unclear, ask the user |
| `question` | answer it; change nothing |
| `out-of-scope` | propose a separate Jira issue; change nothing |

## Step 2: Address each comment (`address-comments`)

For each `change-request` or accepted `suggestion`:
1. Apply the change, following the repo conventions and spec.
2. Update the tests.
3. Run the affected tests.
4. Commit as `<KEY> fix: <summary of reviewer request>`, one commit per thread when practical.
5. If the change alters behaviour described in the spec, update the spec as well (same rules as the
   implementation agent).

If a suggestion no longer applies (for example the code was rewritten), prepare a reply that
explains why. Do not resolve that thread without the user's OK.

## Step 3: Push (`await-feedback-push`)

Print the ACTION REQUIRED push block, unless pushing is allowed. Then verify the remote SHA with
`git ls-remote`.

## Step 4: Reply and resolve (`reply-and-resolve`)

1. **Thread comments:** reply in the thread with what changed and the commit SHA, then resolve the
   thread (GraphQL `resolveReviewThread`).
2. **General comments:** they have no thread, so answer with a PR comment that quotes them.
3. **Questions:** answer without resolving; leave the thread for the reviewer.
4. **Re-review:** request it from the human reviewers who commented.
5. **State:**
   - record the handled comments and `feedback.lastHandledAt`;
   - add a section 9 line to the quality report;
   - commit and push the shared state repo.

## Output

```
Feedback <KEY>
Handled: <n> threads (<c> changes, <q> answers, <o> out-of-scope)
Commits: <repo>: <n>
Pending: <threads waiting for user/reviewer>
Re-review requested from: <reviewers>
```
