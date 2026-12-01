// Content script: runs in every frame at document start. It asks the background
// page for the advanced rules of this frame and starts the YouTube module where
// it applies.
import browser from 'webextension-polyfill';
import { ContentScript, setupDelayedEventDispatcher } from '@adguard/safari-extension';

import { startYouTube } from './youtube.js';

// The background page reaches the content script through this object when it
// injects extended CSS and scripts.
window.adguard = { contentScript: new ContentScript() };

// Scriptlets must run before the page's own scripts react to these events, so
// DOMContentLoaded and load are held back until the rules arrived (1 s at most).
const releaseEvents = setupDelayedEventDispatcher(1000);

async function main() {
    const response = await browser.runtime.sendMessage({ type: 'lookup' });
    if (response?.payload) {
        window.adguard.contentScript.applyConfiguration(response.payload);
    }
    if (response?.youtube?.enabled && window.top === window) {
        startYouTube(response.youtube);
    }
}

main()
    .catch(() => {})
    .finally(releaseEvents);
