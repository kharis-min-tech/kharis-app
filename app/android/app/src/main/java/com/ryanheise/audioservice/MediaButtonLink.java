package com.ryanheise.audioservice;

/**
 * Puts back audio_service's link from the phone's media buttons to the app.
 *
 * <p>AudioService.onDestroy clears its listener. When the app is closed and
 * opened again before Android has destroyed the service, the Flutter engine
 * is kept, so a new service starts but nothing sets the listener again
 * (audio_service 0.18.18). The message still shows on the media card, but
 * every button, the seek bar and headset keys do nothing, and a card swiped
 * away does not come back.
 *
 * <p>In the plugin's package because the listener is not public.
 */
public final class MediaButtonLink {
    private MediaButtonLink() {}

    /** Safe to call at any time; false when the app has no handler yet. */
    public static boolean restore() {
        try {
            AudioService.init(AudioServicePlugin.audioHandlerInterface());
            return true;
        } catch (Exception e) {
            return false;
        }
    }
}
