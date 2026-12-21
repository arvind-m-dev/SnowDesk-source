---
name: snowdesk-coord
description: >-
  Coordinate SnowDesk work when Claude Desktop, Codex Desktop, and Cursor (Grok)
  share the same folders. Use on every SnowDesk task, before editing files, and
  whenever the user mentions Claude, Codex, pets, the scheduler, pet-photo, or
  shared folders.
---

# SnowDesk coordination

Claude Desktop, Codex Desktop, and Cursor share one repo in two checkouts. Read both files before any edit, then follow them:

- `docs/AGENT-COORD.md` — lanes, project map, shared rules
- `docs/AGENT-BOARD.md` — who currently holds which paths

## Steps

1. Read the board and `git status --short` in the checkout you are in (`SnowDesk` is `main`, `SnowDesk-petphoto` is `pet-photo`).
2. Leave any path that is claimed, dirty from someone else, or modified in the last few minutes by a write you did not make.
3. Add your claim (agent name `Cursor (Grok)`, time, paths, task). Then edit only those paths.
4. Remove the claim when you stop. One line in the log.

## This agent's lane

- Docs, this skill, `CLAUDE.md`, `AGENTS.md`, the board.
- `Assets/Pets/pets.json` and `Assets/schedule-presets.json` when the user asks for personalities or scheduler presets.
- Photo-to-pet only inside `/Users/arvind/Documents/Work_projects/REA/SnowDesk-petphoto`, and only the files named in `docs/PETS-PLAN.md` prompt 3.

Swift on `main` is Claude's pet engine or Codex's other features. Do not edit those files while they are claimed or dirty. Do not commit, reset, stash, or reformat another agent's work.
