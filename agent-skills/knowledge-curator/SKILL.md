---
name: knowledge-curator
description: Extract durable knowledge from completed agent work and consolidate it into the explicit ~/.ai-knowledge archive. Use only when the user asks to learn, preserve, or curate knowledge; do not use for automatic memory.
---

# Knowledge Curator

Turn the useful result of the current work into durable knowledge. Preserve conclusions, evidence, constraints, decisions, and reusable troubleshooting insights. Do not archive the conversation itself.

## Boundaries

- Work only after an explicit request such as `/learn`.
- Never load the knowledge base during ordinary work unless the user explicitly asks.
- Use the `knowledge_base` tool for all archive reads and writes.
- Do not create or modify knowledge files with shell commands or general file tools.
- Do not save secrets, credentials, personal data, transient task state, or unfinished plans.
- A handoff file may be evidence, but it is not knowledge to copy verbatim.

## Workflow

1. Review the current conversation, relevant tool results, and any handoff used during the work.
2. Identify knowledge that will remain useful after the current task ends.
3. Recheck local code, tests, specifications, or documentation when they can verify an important claim.
4. Call `knowledge_base` with `inspect`.
5. Read only entries whose index descriptions suggest overlap.
6. Reconcile the new information with existing knowledge. Update an existing topic instead of duplicating it.
7. Choose `general` scope for broadly reusable knowledge. Choose `project` scope for repository-specific behavior, decisions, or constraints.
8. For project scope, use the normalized Git remote identity `host/owner/repository`. If no remote exists, use `local/<project-name>-<stable-id>`.
9. Call `knowledge_base` with `save`. Its approval prompt is the user's preview and authorization to write.
10. Report the saved entry path and the main information retained. If nothing durable was found, say so and do not write.

## Evidence

Use one of these statuses:

- `verified`: directly supported by authoritative documentation, code, or a successful test.
- `observed`: seen in the current environment but not established as a general rule.
- `provisional`: plausible and useful, but not yet confirmed.
- `mixed`: the entry contains claims with different evidence levels; label provisional parts in the body.

Record useful source anchors such as repository paths, commit identifiers, commands with relevant results, specification versions and sections, or documentation URLs. Never turn an agent assumption into a verified claim.

## Writing Language

Write every entry and every `contains` description in English.

Use plain technical English:

- Prefer short sentences.
- Use common words when they are precise enough.
- Avoid idioms, marketing language, conversational filler, and unnecessary adjectives.
- Explain uncommon abbreviations on first use.
- Keep exact names of APIs, files, commands, symbols, and error messages.
- Do not simplify away technical meaning.

Structure the body for the subject rather than forcing every entry into one template. Use headings and lists when they improve retrieval. Clearly separate established knowledge, limitations, and open questions.

## Index Metadata

- `title`: clear English name for the topic.
- `domain`: stable, broad category such as `build-systems`, `audio`, or `codecompanion`.
- `slug`: short filename that says what the entry contains.
- `tags`: concise search terms, not a second summary.
- `contains`: short descriptions that let an agent decide whether to read the entry without loading it.
- `sources`: evidence anchors that another agent can inspect.

The tool sets `language: en`, timestamps, the entry identifier, and the final archive path.
