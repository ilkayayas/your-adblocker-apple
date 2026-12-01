// Messages to the native handler (Swift) of the web extension.
import browser from 'webextension-polyfill';

// Safari ignores this value and always talks to the containing app extension.
const APPLICATION_ID = 'application.id';

export function sendNative(message) {
    return browser.runtime.sendNativeMessage(APPLICATION_ID, message);
}
