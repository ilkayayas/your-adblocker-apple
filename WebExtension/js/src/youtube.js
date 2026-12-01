// YouTube in-stream ads.
//
// YouTube serves video ads inside its own player, so list rules do not catch
// all of them. While the player shows an ad (it carries the "ad-showing"
// class) the ad is played fast and muted and the skip button is pressed as soon
// as it appears. When the ad ends the user's own speed and sound are restored.

const PLAYER_SELECTORS = ['#movie_player', '.html5-video-player'];
const AD_CLASS = 'ad-showing';
const SKIP_SELECTORS = [
    '.ytp-skip-ad-button',
    '.ytp-ad-skip-button',
    '.ytp-ad-skip-button-modern',
    'button.ytp-ad-skip-button-container',
];

export function startYouTube(config) {
    let player = null;
    let playerObserver = null;
    // Values before we touched the video, while an ad is being handled.
    let session = null;

    const getVideo = () => player?.querySelector('video') ?? null;

    const findSkipButton = () => {
        for (const selector of SKIP_SELECTORS) {
            const button = player?.querySelector(selector);
            if (button && button.offsetParent !== null) {
                return button;
            }
        }
        return null;
    };

    // Speeds up and mutes the ad. Called again whenever the player changes,
    // because YouTube resets the playback rate between ads.
    const applyToAd = () => {
        const video = getVideo();
        if (!video || !session) {
            return;
        }
        if (config.speed > 1 && video.playbackRate !== config.speed) {
            video.playbackRate = config.speed;
        }
        if (config.mute && !video.muted) {
            video.muted = true;
        }
        if (config.autoSkip && !session.skipped) {
            const button = findSkipButton();
            if (button) {
                session.skipped = true;
                button.click();
            }
        }
    };

    const onAdStart = () => {
        const video = getVideo();
        if (!video) {
            return;
        }
        session = { userRate: video.playbackRate, userMuted: video.muted, skipped: false };
        applyToAd();
    };

    const onAdEnd = () => {
        const video = getVideo();
        if (video && session) {
            video.playbackRate = session.userRate;
            video.muted = session.userMuted;
        }
        session = null;
    };

    const checkPlayer = () => {
        const showingAd = player?.classList.contains(AD_CLASS) ?? false;
        if (showingAd && !session) {
            onAdStart();
        } else if (showingAd && session) {
            applyToAd();
        } else if (!showingAd && session) {
            onAdEnd();
        }
    };

    const attach = (element) => {
        if (player === element) {
            return;
        }
        playerObserver?.disconnect();
        player = element;
        playerObserver = new MutationObserver(checkPlayer);
        playerObserver.observe(player, {
            attributes: true,
            attributeFilter: ['class'],
            childList: true,
            subtree: true,
        });
        // Ads can also switch the video source without touching classes.
        player.addEventListener('loadedmetadata', checkPlayer, true);
        checkPlayer();
    };

    const findPlayer = () => {
        for (const selector of PLAYER_SELECTORS) {
            const element = document.querySelector(selector);
            if (element) {
                attach(element);
                return;
            }
        }
    };

    // YouTube is a single-page app: the player can be created or replaced later.
    const pageObserver = new MutationObserver(() => {
        if (!player || !player.isConnected) {
            findPlayer();
        }
    });
    pageObserver.observe(document.documentElement, { childList: true, subtree: true });
    findPlayer();
}
