'use strict';
const videoId = new URLSearchParams(location.search).get('id');
let player, error, last, ready = false, blocked = false;
let changedAt = 0;
let previous;

function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    videoId,
    width: '100%', height: '100%',
    playerVars: {controls: 1, playsinline: 1, origin: location.origin, fs: 0},
    events: {
      onReady: () => { ready = true; },
      onError: event => { error = `YT_${event.data}`; },
      onAutoplayBlocked: () => { blocked = true; },
      onStateChange: event => {
        if (event.data === 1) blocked = false;
      }
    }
  });
}

function sample(control) {
  if (error || !ready) return {ready: false, error};
  const rates = player.getAvailablePlaybackRates();
  if (control) {
    if (control.volume !== last?.volume) player.setVolume(Math.round(100 * control.volume));
    if (control.seek != null) player.seekTo(control.seek / 1000, true);
    if (control.playing !== last?.playing || control.seek != null) {
      if (control.playing) player.playVideo(); else player.pauseVideo();
      changedAt = performance.now();
    }
    last = control;
  }
  if (last && rates.includes(last.rate) && player.getPlaybackRate() !== last.rate) {
    player.setPlaybackRate(last.rate);
  }
  const state = player.getPlayerState();
  const duration = Math.round(player.getDuration() * 1000);
  const position = Math.round(player.getCurrentTime() * 1000);
  const now = performance.now();
  const jump = previous != null && !control &&
    Math.abs(position - previous.position) > 1000 + (now - previous.at) * 2.1;
  previous = {position, at: now};
  const buffering = !blocked && (state === 3 || (last?.playing && state === -1));
  return {
    ready, rates, position, duration, blocked, jump, playing: state === 1, ended: state === 0,
    buffered: Math.round(duration * player.getVideoLoadedFraction()),
    percent: buffering ? 0 : 100,
    interactive: !blocked && performance.now() - changedAt > 1200 && (state === 1 || state === 2)
  };
}
