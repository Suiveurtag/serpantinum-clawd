# Clawd

A small pixel creature that lives on your desktop, for [Serpantinum](https://github.com/ilyamiro/serpantinum) 2.8 or newer. He walks on your windows, naps, cooks, dances to your music, and works along with your coding agents: he types while they type, and tells you when they are done or need you.

Clawd was first developed for my [Serpantinum addons](https://github.com/Suiveurtag/serpantinum-addons). This is his standalone version, made for the marketplace.

![Clawd](preview.png)

## Install

```sh
serpantinum plugin install suiveurtag.clawd
```

He appears at the bottom of your screen. Everything is in **Settings → Plugins → Clawd**.

- **Drag** him, and throw him
- **Middle click** to pet him
- **Right click** for his menu
- **Double click** to talk, once the chat is on

He walks on windows under Hyprland. On other compositors he stays at the bottom of the screen.

## Coding agents

Claude Code, Codex, OpenCode and Hermes. None is connected until you switch it on in the settings, and Clawd then needs `node` and `python3`.

Connecting an agent adds hooks to its own settings, after a backup, next to the hooks you already have. The hooks write to a local socket: which tool runs, the name of the file, program or site it works on, the model, the effort and the usage. Not your prompts, the answers, the search words or the full commands. All of it stays on your computer, unless you switch the chat on.

**Disconnect your agents in the settings before you remove the plugin.** If you forget, the leftover commands for Claude Code and Codex check that their script exists, and do nothing once the plugin's data is gone. The OpenCode and Hermes plugins Clawd installed stay behind: delete `~/.config/opencode/plugins/serpantinum-clawd.js` and `~/.hermes/plugins/serpantinum-clawd` yourself.

## Chat

Off by default. When you switch it on, you choose who answers:

- **ChatGPT**, through the `codex` command and the account it is signed in to
- **an OpenAI-compatible API**, with your key, kept in a file only you can read in the plugin's data folder
- **a server of yours**, such as Ollama on this computer

Each message is sent with the last lines of the talk and a short summary of what he and your agents are doing. A picture of your screen is sent only when you click `[look]` or type `/look`. For Codex it goes through a private temporary file, deleted after the answer.

Throw him off the screen hard enough and the desktop shakes: for that effect the screen is captured in memory for a moment. That picture is never saved or sent.

**Reduce motion**, in the settings, calms all his animations.

## Permissions

| Permission | Why |
| --- | --- |
| `compositor` | Where your windows are, so that he can sit on them, and focusing the terminal of an agent when you ask for it |
| `media` | Dancing, and the title of the song |
| `audio` | He goes quiet when you mute the sound |
| `system` | The battery: he is tired when it is low |
| `weather` | He opens an umbrella when it rains |
| `notifications` | He looks up when one arrives, and shows the name of the app |
| `network` | The chat, and nothing else: without it the chat stays off |
| `exec` | Connecting an agent, the chat, and reading the limits Codex saved on your computer while it runs |

## From scripts and keybinds

```sh
serpantinum plugin ipc suiveurtag.clawd toggle
serpantinum plugin ipc suiveurtag.clawd summon
serpantinum plugin ipc suiveurtag.clawd play cook
```

`toggle` hides him or brings him back, `summon` brings him to the screen you are on, `play` starts something: `cook`, `petpet`, `sleepwalk`, `toss`.

## Credits

A fan project, not made or endorsed by Anthropic. Clawd is the mascot of Claude Code and belongs to Anthropic.

The boat, bike, broom, book and camping clips (32 of 312) were redrawn from reference videos of him. The others were drawn for this project.

The code is under the MIT license. It does not cover the character.
