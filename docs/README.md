# mene documentation (source tree)

You are looking at the SOURCE of the mene documentation site. Every `.md`/`.mdx` file here is a page; the folders are the sidebar sections and each `_category_.json` names and orders one section. The pages are plain markdown — perfectly readable right here in an editor — but the intended experience is the rendered site, where the widget examples run LIVE through mene's real renderer.

## Viewing the rendered site

From this directory (Node.js 20+; `nvm use 20` if your system node is older):

```bash
../docs.sh          # dev server at http://localhost:3000, hot-reloads this tree
../docs.sh build    # deployable static site -> ../website/build/
../docs.sh serve    # preview that build locally
```

(The script wraps the Docusaurus project in `../website` — npm install on first run, then npm start/build/serve.)

Both commands first sync `web/core.js`, `web/renderer.js`, and `web/mene.css` into the site, so the live examples always match the renderer in your checkout.

## Editing

- Add a page: drop a `.md` file in the right folder; `sidebar_position` in its front matter orders it. New sections need a `_category_.json`.
- Live examples: `import MeneExample from '@site/src/components/MeneExample'` and pass a widget tree — see any page under `reference/widgets/`.
- Internal links are checked at build time (`npm run build` fails on a broken link), so build before committing doc changes.
- This file is excluded from the site (see `website/docusaurus.config.js`).

Companion projects referenced by the tutorials live in `../examples/` — each is self-contained with its own README and runner.
