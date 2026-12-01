// Background page: answers the content scripts and the popup. It asks the
// native handler for the advanced rules of each frame and applies them with
// the scripting API, which is not subject to the page's Content Security Policy.
import browser from 'webextension-polyfill';
import { BackgroundScript } from '@adguard/safari-extension';

import { sendNative } from './native.js';

const backgroundScript = new BackgroundScript();

// Lookups are cached while the background page lives. The cache is dropped when
// the app has rebuilt the rules (new engine timestamp) or the user changed an
// allowed site.
const cache = new Map();
let engineTimestamp = 0;

async function nativeLookup(url, topUrl) {
    const response = (await sendNative({ type: 'lookup', url, topUrl })) ?? {};
    const timestamp = response.payload?.engineTimestamp ?? 0;
    if (timestamp !== engineTimestamp) {
        cache.clear();
        engineTimestamp = timestamp;
    }
    cache.set(`${url}#${topUrl ?? ''}`, response);
    return response;
}

async function lookup(url, topUrl) {
    const cached = cache.get(`${url}#${topUrl ?? ''}`);
    const fresh = nativeLookup(url, topUrl).catch(() => ({}));
    // Answer from the cache at once and refresh it for the next page load.
    return cached ?? fresh;
}

async function handleLookup(sender) {
    const tabId = sender.tab?.id ?? 0;
    const frameId = sender.frameId ?? 0;
    let url = sender.url || '';
    const topUrl = frameId === 0 ? undefined : sender.tab?.url;

    // Frames created by scripts (about:blank, about:srcdoc, data:) take the
    // rules of the page that contains them.
    let blankFrame = false;
    if (!url.startsWith('http') && topUrl) {
        url = topUrl;
        blankFrame = true;
    }
    if (!url.startsWith('http')) {
        return {};
    }

    const response = await lookup(url, topUrl);
    const reply = { youtube: response.youtube };
    if (response.payload) {
        if (blankFrame) {
            // Safari cannot run scripts in blank frames from the background
            // (https://bugs.webkit.org/show_bug.cgi?id=296702): the content
            // script applies the rules itself.
            reply.payload = response.payload;
        } else {
            await backgroundScript.applyConfiguration(tabId, frameId, response.payload);
        }
    }
    return reply;
}

// Registered at the top level so that Safari wakes the background page for it.
browser.runtime.onMessage.addListener((message, sender) => {
    switch (message?.type) {
        case 'lookup':
            return handleLookup(sender).catch(() => ({}));
        case 'siteState':
            return sendNative({ type: 'siteState', url: message.url });
        case 'setSiteAllowed':
            cache.clear();
            return sendNative({ type: 'setSiteAllowed', url: message.url, allowed: message.allowed });
        default:
            return undefined;
    }
});
