'use strict';

const STORAGE_KEY = 'nkc_token';
const RELEASES = 'https://api.github.com/repos/alexchep47-gif/NKC-VPN/releases/latest';
const STATUS = {
  active: ['Actif', 'ok'],
  throttled: ['Ralenti', 'slow'],
  quota_exhausted: ['Données épuisées', 'off'],
  expired: ['Expiré', 'off'],
  revoked: ['Révoqué', 'off'],
  unactivated: ['Non activé', ''],
  inactive: ['Inactif', ''],
};

const $ = (id) => document.getElementById(id);

function formatGb(gb) {
  if (gb >= 500) return 'Illimité';
  if (gb <= 0) return '0 Go';
  if (gb < 1) return `${Math.round(gb * 1024)} Mo`;
  return `${String(Number(gb.toFixed(2))).replace('.', ',')} Go`;
}

function formatMbps(mbps) {
  return `${String(Number(mbps.toFixed(1))).replace('.', ',')} Mb/s`;
}

function normalizeToken(raw) {
  const compact = raw.toUpperCase().replace(/[^A-Z0-9]/g, '');
  if (!/^NKC[A-Z0-9]{24}$/.test(compact)) return null;
  const groups = compact.slice(3).match(/.{4}/g);
  return `NKC-${groups.join('-')}`;
}

function showError(message) {
  $('account-error').textContent = message;
  $('account-error').hidden = !message;
}

function render(e) {
  const [label, tone] = STATUS[e.status] || ['Inconnu', ''];
  $('plan-name').textContent = e.planName || 'Aucun forfait';
  $('status').textContent = label;
  $('status').className = `badge ${tone}`;
  const total = Number(e.totalGb) || 0;
  const used = Number(e.usedGb) || 0;
  const unlimited = Boolean(e.unlimited);
  const left = unlimited ? null : Math.max(total - used, 0);
  $('bar-fill').style.width = unlimited ? '100%' : `${total > 0 ? Math.min(100, (left / total) * 100) : 0}%`;
  $('usage').textContent = unlimited ? `${formatGb(used)} utilisés` : `${formatGb(used)} utilisés sur ${formatGb(total)}`;
  $('remaining').textContent = unlimited ? 'Données illimitées' : `Il reste ${formatGb(left)}`;
  const speed = e.currentMbps ?? e.bandwidthMbps;
  $('speed').textContent = speed ? `Débit max : ${formatMbps(Number(speed))}` : '';
  $('slowed').hidden = e.status !== 'throttled';
  $('slowed').textContent = `Données épuisées : vitesse réduite à ${formatMbps(Number(e.currentMbps || e.throttleMbps || 1))} jusqu’au renouvellement du forfait.`;
  const expires = e.expiresAt ? new Date(e.expiresAt) : null;
  $('expiry').textContent = expires && !Number.isNaN(expires.getTime())
    ? `Expire le ${expires.toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit', year: 'numeric' })}`
    : '';
  $('account').hidden = false;
  $('token-form').hidden = true;
}

async function loadAccount(token) {
  showError('');
  const button = $('token-form').querySelector('button');
  button.disabled = true;
  $('refresh').disabled = true;
  try {
    const response = await fetch('/v1/status', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ token }),
      cache: 'no-store',
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
      const detail = typeof data.detail === 'string' ? data.detail : 'La vérification a échoué. Réessaie.';
      throw new Error(response.status === 429 ? 'Trop d’essais : patiente une minute.' : detail);
    }
    render(data.entitlement || {});
    return true;
  } catch (error) {
    showError(navigator.onLine === false
      ? 'Pas de connexion Internet : active tes données mobiles ou le Wi-Fi.'
      : (error instanceof TypeError ? 'Serveur indisponible. Réessaie dans un instant.' : error.message));
    return false;
  } finally {
    button.disabled = false;
    $('refresh').disabled = false;
  }
}

let currentToken = localStorage.getItem(STORAGE_KEY);

$('token-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const token = normalizeToken($('token').value);
  if (!token) {
    showError('Format attendu : NKC- suivi de 6 groupes de 4 lettres ou chiffres.');
    return;
  }
  if (await loadAccount(token)) {
    currentToken = token;
    if ($('remember').checked) localStorage.setItem(STORAGE_KEY, token);
  }
});

$('refresh').addEventListener('click', () => currentToken && loadAccount(currentToken));

$('forget').addEventListener('click', () => {
  localStorage.removeItem(STORAGE_KEY);
  currentToken = null;
  $('token').value = '';
  $('account').hidden = true;
  $('token-form').hidden = false;
  showError('');
});

async function loadPlans() {
  const list = $('plans');
  try {
    const response = await fetch('/v1/plans', { headers: { Accept: 'application/json' } });
    if (!response.ok) throw new Error();
    const { plans } = await response.json();
    list.replaceChildren(...plans.map((plan) => {
      const item = document.createElement('li');
      const name = document.createElement('span');
      const days = plan.days === 1 ? '1 jour' : `${plan.days} jours`;
      name.textContent = `${plan.name} · ${plan.unlimited ? 'Illimité' : `${plan.gb} Go`} · ${days}`;
      const price = document.createElement('span');
      price.className = 'price';
      price.textContent = plan.price_fcfa ? `${plan.price_fcfa.toLocaleString('fr-FR')} FCFA` : 'Gratuit';
      item.append(name, price);
      return item;
    }));
  } catch {
    list.innerHTML = '<li class="muted">Forfaits indisponibles pour le moment.</li>';
  }
}

async function loadLatestApk() {
  try {
    const response = await fetch(RELEASES, { headers: { Accept: 'application/vnd.github+json' } });
    if (!response.ok) return;
    const release = await response.json();
    const apk = (release.assets || []).find((asset) => asset.name.endsWith('.apk'));
    if (apk) $('apk').href = apk.browser_download_url;
    if (release.tag_name) $('apk-version').textContent = `Dernière version : ${release.tag_name}`;
  } catch {
    // The link to the releases page stays.
  }
}

function watchConnection() {
  const update = () => { $('offline').hidden = navigator.onLine !== false; };
  window.addEventListener('online', update);
  window.addEventListener('offline', update);
  update();
}

let installPrompt = null;
window.addEventListener('beforeinstallprompt', (event) => {
  event.preventDefault();
  installPrompt = event;
  $('install').hidden = false;
});
$('install').addEventListener('click', async () => {
  if (!installPrompt) return;
  installPrompt.prompt();
  await installPrompt.userChoice;
  installPrompt = null;
  $('install').hidden = true;
});

if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('sw.js', { scope: './' }).catch(() => {});
}

watchConnection();
loadPlans();
loadLatestApk();
if (currentToken) {
  $('remember').checked = true;
  loadAccount(currentToken);
}
