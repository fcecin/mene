// <MeneExample tree={...}/> — render a widget tree LIVE inside the docs with
// the real shipped renderer (static/mene/* is synced verbatim from web/ at
// build time). Optional per-example event stream and an editable JSON source
// so reference pages double as micro-playgrounds.
//
// The renderer is a browser global (window.Mene) by design — it is embedded
// into host dashboards as plain script tags — so the docs load it exactly the
// same way, once, shared by every example on a page.

import React, {useEffect, useRef, useState} from 'react';
import BrowserOnly from '@docusaurus/BrowserOnly';

let loaderPromise = null;

function loadRenderer() {
  if (loaderPromise) return loaderPromise;
  loaderPromise = new Promise((resolve, reject) => {
    const css = document.createElement('link');
    css.rel = 'stylesheet';
    css.href = '/mene/mene.css';
    document.head.appendChild(css);
    const load = (src) =>
      new Promise((res, rej) => {
        const s = document.createElement('script');
        s.src = src;
        s.onload = res;
        s.onerror = () => rej(new Error('failed to load ' + src));
        document.head.appendChild(s);
      });
    // core.js first: renderer.js reads the MeneCore global.
    load('/mene/core.js')
      .then(() => load('/mene/renderer.js'))
      .then(() => resolve(window.Mene))
      .catch(reject);
  });
  return loaderPromise;
}

function Example({tree, height, events, editable}) {
  const hostRef = useRef(null);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState(null);
  const [source, setSource] = useState(() => JSON.stringify(tree, null, 2));
  const [eventLog, setEventLog] = useState([]);

  useEffect(() => {
    loadRenderer().then(() => setReady(true), (e) => setError(String(e)));
  }, []);

  useEffect(() => {
    if (!ready || !hostRef.current) return;
    let parsed;
    try {
      parsed = JSON.parse(source);
      setError(null);
    } catch (e) {
      setError('tree JSON: ' + e.message);
      return;
    }
    window.Mene.mountPanel(hostRef.current, parsed, (ev) => {
      setEventLog((log) => [...log.slice(-19), JSON.stringify(ev)]);
    });
  }, [ready, source]);

  return (
    <div className="mene-example">
      <div
        className="mene-example-host"
        ref={hostRef}
        style={height ? {minHeight: height} : undefined}
      />
      {error && <pre className="mene-example-error">{error}</pre>}
      {editable && (
        <details className="mene-example-source">
          <summary>tree JSON (edit me — it re-renders live)</summary>
          <textarea
            value={source}
            spellCheck={false}
            onChange={(e) => setSource(e.target.value)}
          />
        </details>
      )}
      {events && (
        <div className="mene-example-events">
          <div className="mene-example-events-title">
            event stream (interact with the widgets above)
          </div>
          <pre>
            {eventLog.length ? eventLog.join('\n') : '(no events yet)'}
          </pre>
        </div>
      )}
    </div>
  );
}

export default function MeneExample(props) {
  return (
    <BrowserOnly fallback={<div className="mene-example">loading…</div>}>
      {() => <Example {...props} />}
    </BrowserOnly>
  );
}
