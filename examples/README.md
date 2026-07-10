# Examples — self-contained companions to the docs

Each directory is a complete project: its own README, its own runner, its own build system where C++ is involved. They pair 1:1 with the documentation (docs/ + the website): copy one out, gut it, and keep the plumbing.

| example | pairs with | teaches |
|---|---|---|
| `01-hello-panel/` | Tutorial 1 | model/view/update, buttons, confirm, ticks |
| `02-live-dashboard/` | Tutorial 2 | rings in the model, sortable tables, live widgets |
| `03-forms-and-config/` | Tutorial 3 | forms, apply+persist, edit-survives-re-render |
| `04-embed-cpp-host/` | Tutorial 4 (shape A) | embedding libmene::Panel, own CMake build |
| `05-vm-relay-host/` | Tutorial 4 (shape B) | frame relay to a sandboxed VM, change-detect push |
| `06-patterns/` | Patterns section | the wrong-way/right-way pairs, runnable |

All of them use the repo's built binaries — run `./build.sh` at the repo root once first. (The repo's `demo/` directory is separate: internal demos for the test/visual harnesses, not documentation material.)
