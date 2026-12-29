# SWARM

Your projects, on your Mac's notch.

SWARM is a small macOS app that wraps the notch with a Dynamic Island–style pill. It watches the projects on your disk and on GitHub and keeps one question answered: **what am I working on, and what is slipping?**

- **Closed:** how many Claude Code sessions are working right now, and how many of your main projects are going cold.
- **Hover:** a Liquid Glass panel drops out of the notch with your projects. Each row shows the next step or last status, and either *Live* or how long it has been. Hover a row for details and loose ends; click it to open the project.
- **External displays** get the same pill at the top of their menu bar, with today's mission in the middle.

## What it tracks

- **Activity:** git commits (yours, not bots'), Claude Code sessions (attributed by each session's working directory, so sessions started in `~` still count) and file changes.
- **Live:** a project is live while a Claude Code session is writing inside it.
- **Loose ends:** uncommitted or unpushed work, repos with no remote, your open PRs, reviews waiting on you and assigned issues.
- **Today's mission:** up to three projects worth moving today, with the reason.

## Tiers and categories

Settings (System Settings–style) gives every project a **tier** and a **category**. SWARM guesses both from how many days *you* worked on it in the last 30; anything you set overrides the guess.

| Tier | Behaviour |
|---|---|
| Main | On the island, can be today's mission, warns when it goes cold |
| Side | On the island, can be a mission, no cold warnings |
| Background | Only appears while it's live or has a loose end |
| Hidden | Never shown |

Categories (Build, Content, School, Career, Life, Work) can be switched off to focus the island.

## Requirements

- macOS 15 or later (Liquid Glass on macOS 26; a material fallback before it)
- Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Optional: the GitHub CLI or a token, for PRs, reviews and issues
- Optional: [Claude Code](https://claude.com/claude-code), for live status

## Build

```sh
xcodegen generate
xcodebuild -project SWARM.xcodeproj -scheme SWARM -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/SWARM.app /Applications/
```

## Set up

On first launch SWARM opens a welcome window (also in **Settings → Folders / Connections**):

- **Folders:** it watches `~/Documents/GitHub` by default. Add a folder of projects (every git repo inside), a single project, or a media folder (each subfolder is a project, dated by its newest file; no git needed).
- **GitHub:** used automatically if the [GitHub CLI](https://cli.github.com) is logged in (every account it knows). Otherwise paste a personal access token; it's kept in your Keychain.
- **Claude Code:** detected automatically. It powers the *Live* status and sharper usage guesses. Without it SWARM works from git activity alone.
- **Open at login:** on by default, switch it off any time.

### Optional integrations

- **Status notes.** If `~/.claude/os/registry.json` exists (`{"projects": {"name": {"status": "...", "next": "...", "pinned": true}}}`), SWARM shows each project's status and next step from it. Handy for letting Claude Code leave a one-line note when it finishes work.
- **Open in Rex.** If an executable `~/.local/bin/proj` exists, clicking a project runs `proj <name>` and brings Rex forward, so a helper script can open or reuse a terminal session for that project. Without it, clicking shows the folder in Finder.

## Headless checks

```sh
SWARM.app/Contents/MacOS/SWARM --snapshot out.png
```

renders the window, Settings (dark and light) and the island to PNGs without showing anything. `--island-preview` shows the open island in a real window for 5 seconds (glass only renders in a real window).

## License

MIT
