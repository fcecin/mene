// Docusaurus config for the mene documentation site.
//
// Docs-only mode: content lives in ../docs (the repo's canonical markdown
// tree) and is served at the site root. The live widget examples load the
// REAL shipped renderer (web/core.js + web/renderer.js + web/mene.css),
// synced into static/mene/ by `npm run sync-assets` (a prestart/prebuild
// hook) — the docs render with the same code users ship.

import {themes as prismThemes} from 'prism-react-renderer';

// Dracula's token colors over mene's own inset background, so code blocks sit
// in the same navy family as the rest of the page (dracula stock is purple).
const menePrism = {
  ...prismThemes.dracula,
  plain: {...prismThemes.dracula.plain, backgroundColor: '#090b0e'},
};

/** @type {import('@docusaurus/types').Config} */
const config = {
  title: 'Mene',
  tagline:
    'Declarative server-driven UI for C++/Lua',
  favicon: 'img/favicon.png',

  future: {
    v4: true,
  },

  // Placeholder until the repo has a public home.
  url: 'https://mene.example.invalid',
  baseUrl: '/',
  organizationName: 'mene',
  projectName: 'mene',

  onBrokenLinks: 'throw',

  i18n: {
    defaultLocale: 'en',
    locales: ['en'],
  },

  presets: [
    [
      'classic',
      /** @type {import('@docusaurus/preset-classic').Options} */
      ({
        docs: {
          path: '../docs',
          routeBasePath: '/',
          sidebarPath: './sidebars.js',
          // docs/README.md orients people browsing the source tree; it is
          // not a site page.
          exclude: ['README.md'],
        },
        blog: false,
        theme: {
          customCss: './src/css/custom.css',
        },
      }),
    ],
  ],

  themeConfig:
    /** @type {import('@docusaurus/preset-classic').ThemeConfig} */
    ({
      // Dark-only, deliberately: the live widget examples render with mene's
      // stylesheet, which is a dark dashboard design — one coherent identity
      // beats light chrome around dark panels.
      colorMode: {
        defaultMode: 'dark',
        disableSwitch: true,
        respectPrefersColorScheme: false,
      },
      navbar: {
        title: 'Mene',
        logo: {
          alt: 'mene',
          src: 'img/mene-mark.png',
        },
        items: [
          {
            type: 'docSidebar',
            sidebarId: 'docs',
            position: 'left',
            label: 'Docs',
          },
        ],
      },
      footer: {
        style: 'dark',
        copyright: 'Mene — released into the public domain (Unlicense).',
      },
      prism: {
        theme: menePrism,
        darkTheme: menePrism,
        additionalLanguages: ['lua', 'cmake', 'bash', 'json'],
      },
    }),
};

export default config;
