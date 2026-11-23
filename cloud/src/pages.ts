const shell = (title: string, body: string) => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${title}</title>
<style>
  :root { --sand: #f7f5ed; --ink: #1f3845; --ocean: #1f5c6e; --muted: #5c6e73; --pale: #e3eded; }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--sand); color: var(--ink); font: 17px/1.5 -apple-system, system-ui, sans-serif;
         -webkit-tap-highlight-color: transparent; }
  main { max-width: 520px; margin: 0 auto; padding: 32px 20px calc(32px + env(safe-area-inset-bottom)); }
  h1 { font: 400 32px/1.15 ui-serif, "New York", Georgia, serif; margin: 0 0 12px; }
  h2 { font: 400 22px/1.2 ui-serif, "New York", Georgia, serif; margin: 28px 0 8px; }
  p { margin: 0 0 16px; }
  .muted, footer { color: var(--muted); }
  .button { display: flex; align-items: center; justify-content: center; width: 100%; min-height: 52px; padding: 12px 20px;
            border: 0; border-radius: 26px; background: var(--ocean); color: #fff; font: 600 17px/1.2 inherit;
            font-family: inherit; cursor: pointer; touch-action: manipulation; }
  .button.secondary { background: var(--pale); color: var(--ocean); }
  .button[disabled] { opacity: 0.5; }
  .button:focus-visible, a:focus-visible { outline: 3px solid var(--ocean); outline-offset: 3px; }
  input[type=file] { position: absolute; width: 1px; height: 1px; opacity: 0; }
  input[type=file]:focus-visible + label { outline: 3px solid var(--ocean); outline-offset: 3px; }
  img { display: block; width: 100%; max-height: 60vh; object-fit: contain; border-radius: 16px; margin: 0 0 16px; }
  .stack > * + * { margin-top: 12px; }
  #status { min-height: 1.5em; margin-top: 16px; }
  footer { margin-top: 40px; font-size: 14px; }
  a { color: var(--ocean); }
  [hidden] { display: none !important; }
</style>
</head>
<body><main>${body}</main></body>
</html>`;

const footer = `<footer><a href="/privacy">How your photo is handled</a></footer>`;

export const uploadPage = (live: boolean) =>
  live
    ? shell(
        "Add your photo",
        `<h1>Add your photo</h1>
<p id="intro">Choose one photo for your guestbook memory at Bright Oceanfront Villa. It appears on the iPad once it’s sent.</p>
<img id="preview" alt="Your chosen photo" hidden>
<div class="stack">
  <div><input id="file" type="file" accept="image/*"><label id="choose" for="file" class="button">Choose a photo</label></div>
  <button id="send" class="button" hidden>Send to the iPad</button>
</div>
<p id="status" role="status" aria-live="polite"></p>
${footer}
<script>
(() => {
  const file = document.getElementById('file'), choose = document.getElementById('choose');
  const send = document.getElementById('send'), preview = document.getElementById('preview');
  const status = document.getElementById('status');
  let photo = null;

  // Shrink on the phone: smaller upload, and redrawing drops location and other metadata.
  const shrink = (source) => new Promise((resolve, reject) => {
    const image = new Image(), url = URL.createObjectURL(source);
    image.onload = () => {
      const scale = Math.min(1, 2048 / Math.max(image.naturalWidth, image.naturalHeight));
      const canvas = document.createElement('canvas');
      canvas.width = Math.round(image.naturalWidth * scale);
      canvas.height = Math.round(image.naturalHeight * scale);
      canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
      URL.revokeObjectURL(url);
      canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error('encode')), 'image/jpeg', 0.85);
    };
    image.onerror = () => { URL.revokeObjectURL(url); reject(new Error('decode')); };
    image.src = url;
  });

  file.addEventListener('change', async () => {
    const chosen = file.files && file.files[0];
    if (!chosen) return;
    status.textContent = '';
    try {
      photo = await shrink(chosen);
      if (preview.src) URL.revokeObjectURL(preview.src);
      preview.src = URL.createObjectURL(photo);
      preview.hidden = false; send.hidden = false;
      choose.textContent = 'Choose a different photo'; choose.classList.add('secondary');
    } catch {
      status.textContent = 'That file couldn’t be opened as a photo. Please choose another.';
    }
  });

  send.addEventListener('click', async () => {
    if (!photo || send.disabled) return;
    send.disabled = true; send.textContent = 'Sending…'; status.textContent = '';
    let message = 'Couldn’t send. Check your connection and try again.';
    try {
      const response = await fetch(location.pathname + '/photo', { method: 'PUT', headers: { 'Content-Type': 'image/jpeg' }, body: photo });
      if (response.ok) {
        send.hidden = true; choose.parentElement.hidden = true; preview.hidden = true;
        document.getElementById('intro').hidden = true;
        document.querySelector('h1').textContent = 'Sent';
        status.textContent = 'Your photo is on the iPad. You can close this page.';
        return;
      }
      if (response.status === 404) message = 'This link has expired. Tap “Add a photo” on the iPad for a new one.';
      else if (response.status === 422 || response.status === 415) message = 'This photo can’t be added. Please choose another.';
      else if (response.status === 429) message = 'Too many tries. Tap “Add a photo” on the iPad for a new link.';
    } catch {}
    status.textContent = message;
    send.disabled = false; send.textContent = 'Send to the iPad';
  });
})();
</script>`,
      )
    : shell(
        "Link expired",
        `<h1>This link has expired</h1>
<p>Tap “Add a photo” on the iPad for a new one.</p>
${footer}`,
      );

// PLACEHOLDER: the operator's name and contact details must be added before real guests use this.
export const privacyPage = shell(
  "How your photo is handled",
  `<h1>How your photo is handled</h1>
<p class="muted">Prototype notice. The operator’s name and contact details will be added here before this service is used by guests.</p>
<h2>What is sent</h2>
<p>One photo you choose. Your phone resizes it first, which also removes location and other details stored in the original file.</p>
<h2>Where it goes</h2>
<p>The photo is held by this upload service only until the iPad in the home collects it, then deleted from the service. Links stop working after 10 minutes, and anything not collected by then is deleted.</p>
<h2>Where it stays</h2>
<p>The photo is kept on the iPad as part of the shared guestbook, where later guests can see it. The host can remove it.</p>`,
);
