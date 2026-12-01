// Toolbar popup: shows whether the current site is protected, lets the user
// allow or block ads on it, and prepares an ad report. Nothing is sent
// anywhere automatically.
import browser from 'webextension-polyfill';

const text = (key, ...args) => browser.i18n.getMessage(key, args) || key;
const element = (id) => document.getElementById(id);

for (const node of document.querySelectorAll('[data-i18n]')) {
    node.textContent = text(node.dataset.i18n);
}

let tab = null;
let state = null;

function render() {
    const stateNode = element('state');
    const toggle = element('toggle');
    element('host').textContent = state?.host ?? '';
    stateNode.className = 'state';

    if (!state?.host) {
        stateNode.textContent = text('state_unsupported');
        toggle.hidden = true;
        element('report').hidden = true;
        return;
    }
    if (state.entitled === false) {
        stateNode.textContent = text('state_unlicensed');
        stateNode.classList.add('off');
        toggle.hidden = true;
        element('report').hidden = true;
        return;
    }
    if (!state.protectionEnabled) {
        stateNode.textContent = text('state_off');
        stateNode.classList.add('off');
        toggle.hidden = true;
        element('report').hidden = true;
        return;
    }
    stateNode.textContent = text(state.allowed ? 'state_allowed' : 'state_protected');
    stateNode.classList.add(state.allowed ? 'allowed' : 'protected');
    toggle.textContent = text(state.allowed ? 'block_site' : 'allow_site');
    toggle.hidden = false;
    element('report').hidden = state.allowed;
}

async function load() {
    [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    state = await browser.runtime.sendMessage({ type: 'siteState', url: tab?.url ?? '' });
    render();
}

async function toggleSite() {
    const toggle = element('toggle');
    const hint = element('hint');
    toggle.disabled = true;
    toggle.textContent = text('applying');
    hint.hidden = true;
    const result = await browser.runtime
        .sendMessage({ type: 'setSiteAllowed', url: tab.url, allowed: !state.allowed })
        .catch(() => null);
    toggle.disabled = false;
    if (!result?.ok) {
        hint.textContent = text('failed');
        hint.hidden = false;
        render();
        return;
    }
    state.allowed = result.allowed;
    render();
    if (result.reloaded) {
        await browser.tabs.reload(tab.id);
        window.close();
    } else {
        // The choice is saved, but Safari could not be asked to load the rules
        // from here; the app does it the next time it is opened.
        hint.textContent = text('open_app_hint');
        hint.hidden = false;
    }
}

// Opens a prefilled e-mail. The page address is sent without query string and
// fragment, which can contain personal data.
function reportAd() {
    let page = tab?.url ?? '';
    try {
        const url = new URL(page);
        page = `${url.origin}${url.pathname}`;
    } catch {
        page = '';
    }
    const body = [
        text('report_intro'),
        '',
        '',
        `${text('report_page')}: ${page}`,
        `${text('report_version')}: ${state?.appVersion ?? ''}`,
        `${text('report_system')}: ${navigator.userAgent}`,
        `${text('report_lists')}: ${(state?.lists ?? []).join(', ')}`,
    ].join('\n');
    const recipient = state?.reportEmail ?? '';
    const subject = text('report_subject', state?.host ?? '');
    const link = `mailto:${recipient}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(body)}`;
    browser.tabs.create({ url: link });
}

element('toggle').addEventListener('click', toggleSite);
element('report').addEventListener('click', reportAd);
load().catch(() => {
    state = null;
    render();
});
