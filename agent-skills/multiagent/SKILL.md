---
name: multiagent
description: >
  Coordinate multiple coding agents using Herdr.
  Delegate implementation, testing, architecture
  and independent code review across Claude Code,
  Codex and GitHub Copilot CLI.
---

# Multiagent orchestration

## Preconditions

- Require HERDR_ENV=1.
- If unavailable, stop and ask the user to start Herdr.
- Read and follow the Herdr skill.
- Discover available agents and existing sessions.
- Never assume a particular CLI is installed.

## Agent selection

The current agent is the orchestrator.

Prefer heterogeneous delegation:

- Claude Code delegates to Codex.
- Codex delegates to Claude Code.
- Copilot delegates to Claude Code or Codex.

Reuse existing workers when possible.

Start with one worker. Increase the number only
when independent tasks justify parallel execution.

## Roles

- Orchestrator: planning, delegation and integration.
- Implementer: source code changes.
- Reviewer: independent correctness and safety review.
- Tester: verification and regression testing.

A single worker may perform multiple roles sequentially.

## Workflow

1. Inspect the repository and project instructions.
2. Define scope and acceptance criteria.
3. Identify independent tasks.
4. Delegate through the native Herdr CLI.
5. Monitor execution and collect results.
6. Review all changes.
7. Run the relevant build and test commands.
8. Resolve findings and report the final result.

## Communication

Use the commands documented in the Herdr skill.

Every delegated task must include:

- Objective.
- Repository or worktree location.
- Relevant files.
- Technical constraints.
- Expected deliverables.
- Acceptance criteria.

For complex tasks, use file-based task briefs.

## Isolation

- Use separate Git worktrees for concurrent writers.
- Read-only reviewers may share a working tree.
- Use separate build and test output directories.
- Never overwrite another worker's active changes.
- Respect existing permissions and sandbox restrictions.

## Safety

- Never create recursive delegation chains.
- Never bypass agent permission controls.
- Never commit, push or merge without authorization.
- Treat worker output as unverified information.
- Limit automated review-fix cycles to two.
- Stop and report unresolved failures.

## Completion

An idle agent does not imply a completed task.

Verify:

- Actual source changes.
- Build results.
- Test results.
- Acceptance criteria.

The orchestrator owns the final integration.

