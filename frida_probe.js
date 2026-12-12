/*
 * frida_probe.js — on-device verification of the DLNA tweak's hook assumptions.
 * Usage: frida -U -f com.dsxys.app -l frida_probe.js
 *
 * 1) Logs every AVPlayer media URL the app loads -> confirms the URL capture point.
 * 2) Confirms AVRoutePickerView exists (the app's AirPlay-only picker).
 * This script does not modify the app; it is a diagnostic aid.
 */
'use strict';

function logURL(u) {
    if (!u) return;
    try { console.log('[DLNA probe] media URL -> ' + u.toString()); } catch (e) {}
}

function hookAVPlayer() {
    const AVPlayer = ObjC.classes.AVPlayer;
    if (!AVPlayer) { console.log('[DLNA probe] AVPlayer class missing'); return; }

    // +[AVPlayer playerWithURL:]
    const orig1 = AVPlayer['+ playerWithURL:'];
    AVPlayer['+ playerWithURL:'] = ObjC.implement(AVPlayer['+ playerWithURL:'], function(handle, sel, url) {
        logURL(url);
        return orig1.call(this, url);
    });

    // -[AVPlayer replaceCurrentItemWithPlayerItem:]
    const orig2 = AVPlayer['- replaceCurrentItemWithPlayerItem:'];
    AVPlayer['- replaceCurrentItemWithPlayerItem:'] = ObjC.implement(
        AVPlayer['- replaceCurrentItemWithPlayerItem:'], function(handle, sel, item) {
        if (item && item.asset) {
            try { logURL(item.asset.URL()); } catch (e) {}
        }
        return orig2.call(this, item);
    });
    console.log('[DLNA probe] AVPlayer hooks installed');
}

function hookPlayerItem() {
    const AVPlayerItem = ObjC.classes.AVPlayerItem;
    if (!AVPlayerItem) return;
    const orig = AVPlayerItem['+ playerItemWithURL:'];
    AVPlayerItem['+ playerItemWithURL:'] = ObjC.implement(
        AVPlayerItem['+ playerItemWithURL:'], function(handle, sel, url) {
        logURL(url);
        return orig.call(this, url);
    });
}

setImmediate(function () {
    console.log('[DLNA probe] attached to ' + Process.id);
    if (ObjC.classes.AVRoutePickerView) {
        console.log('[DLNA probe] AVRoutePickerView present (AirPlay route picker)');
    }
    hookAVPlayer();
    hookPlayerItem();
});
