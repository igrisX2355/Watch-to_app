const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const origin = 'https://app.watchto.watchto';
let config, playing = false, seconds = 0, rate = 1, volume = 0;
const context = vm.createContext({
  URLSearchParams, location: {origin, search: '?id=abcdefghijk'}, performance,
  YT: {Player: function (target, options) {
    config = options;
    return {
      getAvailablePlaybackRates: () => [1, 1.5],
      getPlaybackRate: () => rate,
      setPlaybackRate: value => rate = value,
      setVolume: value => volume = value,
      seekTo: value => seconds = value,
      playVideo: () => playing = true,
      pauseVideo: () => playing = false,
      getPlayerState: () => playing ? 1 : 2,
      getDuration: () => 90,
      getCurrentTime: () => seconds,
      getVideoLoadedFraction: () => 0.5,
    };
  }}
});
vm.runInContext(fs.readFileSync(path.resolve(__dirname, '../windows/player/player.js'), 'utf8'), context);
context.onYouTubeIframeAPIReady();
assert.equal(config.playerVars.origin, origin);
assert.equal(config.playerVars.controls, 1);
assert.equal(config.videoId, 'abcdefghijk');
assert.equal(context.sample(null).ready, false);
config.events.onReady();
const state = context.sample({playing: true, seek: 12050, rate: 1.5, volume: 0.8});
assert.equal(state.position, 12050);
assert.equal(state.playing, true);
assert.equal(state.buffered, 45000);
assert.equal(volume, 80);
assert.equal(rate, 1.5);
assert.equal(context.sample({playing: false, rate: 1.75, volume: 0.8}).playing, false);
assert.equal(rate, 1.5);
config.events.onAutoplayBlocked();
assert.equal(context.sample(null).blocked, true);
config.events.onError({data: 153});
assert.equal(context.sample(null).error, 'YT_153');
