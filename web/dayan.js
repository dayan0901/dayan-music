/* What the app needs from the browser: a player, a place for the video, the
   microphone, a voice and pictures. Part of Dayan, GPL-3.0. */
(() => {
  'use strict';
  const standing = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  let listener = () => {};
  const tell = (event) => { try { listener(JSON.stringify(event)); } catch (e) { console.error(e); } };

  // ---- Player -------------------------------------------------------------
  // One of two sources plays: YouTube's own player, or a plain audio address.
  let source = null; // {kind: 'video' | 'audio', id | url, start}
  let wantsPlay = false, rate = 1, volume = 1, generation = 0;
  let state = 'idle', lastSent = 0, blockedTimer = 0, resumeOnReturn = false;

  const report = (extra) => {
    lastSent = Date.now();
    tell({ type: 'state', state, playing: wantsPlay, position: position(), duration: duration(), buffered: buffered(), ...extra });
  };
  const setState = (next) => { state = next; report(); };

  // -- video
  const stage = document.createElement('div');
  stage.id = 'dayan-stage';
  stage.innerHTML = '<div id="dayan-video"></div>';
  let video = null, videoReady = false, startedId = null, cueTimer = 0;
  // Whether this song was heard already. A pause before that is an old one.
  let wasHeard = false;

  const makeVideo = () => {
    if (video || !window.YT || !YT.Player || !document.getElementById('dayan-video')) return;
    video = new YT.Player('dayan-video', {
      width: '100%', height: '100%',
      playerVars: { playsinline: 1, rel: 0, iv_load_policy: 3, controls: 1, enablejsapi: 1, origin: location.origin },
      events: { onReady: () => { videoReady = true; loadVideo(); }, onStateChange: onVideoState, onError: onVideoError },
    });
  };
  window.onYouTubeIframeAPIReady = makeVideo;
  const loadApi = () => {
    const script = document.createElement('script');
    script.src = 'https://www.youtube.com/iframe_api';
    script.onerror = () => { script.remove(); setTimeout(loadApi, 5000); };
    document.head.appendChild(script);
  };

  // Loads what is wanted. Before the player is ready this does nothing, and is
  // called again when it is.
  const loadVideo = () => {
    clearTimeout(cueTimer);
    if (source?.kind !== 'video' || !videoReady) return;
    const what = { videoId: source.id, startSeconds: source.start || 0 };
    if (wantsPlay) {
      if (startedId === source.id) video.playVideo();
      else { startedId = source.id; video.loadVideoById(what); }
      watchForBlock();
    } else if (startedId !== source.id) {
      // Playing usually follows at once, and then this is not needed.
      cueTimer = setTimeout(() => {
        if (!wantsPlay && source?.id === what.videoId) { startedId = what.videoId; video.cueVideoById(what); }
      }, 350);
    }
  };

  // Phones only start sound after a touch, sometimes a touch on the video.
  const watchForBlock = () => {
    clearTimeout(blockedTimer);
    tell({ type: 'blocked', value: false });
    const mine = generation, before = video.getCurrentTime?.() || 0;
    const check = () => {
      if (mine !== generation || !wantsPlay || source?.kind !== 'video') return;
      const now = video.getPlayerState?.();
      // While an advertisement runs, only the time tells that it does.
      const isMoving = Math.abs((video.getCurrentTime?.() || 0) - before) > 0.3;
      const isBlocked = !isMoving && now !== 1 && now !== 3;
      tell({ type: 'blocked', value: isBlocked });
      if (now !== 1) blockedTimer = setTimeout(check, 1000);
    };
    blockedTimer = setTimeout(check, 3000);
  };

  const onVideoState = ({ data }) => {
    if (source?.kind !== 'video' || startedId !== source.id) return;
    if (data === 1) {
      clearTimeout(blockedTimer);
      tell({ type: 'blocked', value: false });
      wantsPlay = true; wasHeard = true;
      if (video.getPlaybackRate() !== rate) video.setPlaybackRate(rate);
      setState('ready');
    } else if (data === 2 && wasHeard) {
      // Paused on the video itself, or because the app is out of sight.
      if (document.hidden && wantsPlay) resumeOnReturn = true;
      if (wantsPlay) { wantsPlay = false; report(); }
    } else if (data === 3) {
      setState('buffering');
    } else if (data === 0) {
      setState('completed');
    }
  };
  const onVideoError = ({ data }) => {
    if (source?.kind !== 'video') return;
    clearTimeout(blockedTimer);
    tell({ type: 'error', code: data, id: source.id });
  };

  // -- audio
  const audio = new Audio();
  audio.preload = 'auto';
  audio.setAttribute('playsinline', '');
  const silence = 'data:audio/wav;base64,UklGRjQAAABXQVZFZm10IBAAAAABAAEAQB8AAIA+AAACABAAZGF0YRAAAAAAAAAAAAAAAAAAAAAAAAAA';
  const isAudio = () => source?.kind === 'audio';
  audio.addEventListener('playing', () => { if (isAudio()) setState('ready'); });
  audio.addEventListener('waiting', () => { if (isAudio()) setState('buffering'); });
  audio.addEventListener('loadedmetadata', () => { if (isAudio()) setState('ready'); });
  audio.addEventListener('ended', () => { if (isAudio()) setState('completed'); });
  audio.addEventListener('pause', () => {
    if (isAudio() && wantsPlay && !audio.ended && audio.readyState > 2) { wantsPlay = false; report(); }
  });
  audio.addEventListener('error', () => {
    if (isAudio()) tell({ type: 'error', code: -1, id: source.url });
  });
  const playAudio = () => {
    const mine = generation;
    audio.play()?.catch((error) => {
      if (mine !== generation || error.name !== 'NotAllowedError') return;
      wantsPlay = false; report();
    });
  };

  // The first touch anywhere allows sound for the rest of the visit.
  const unlock = () => {
    if (!audio.src) { audio.src = silence; audio.play()?.catch(() => {}); }
    removeEventListener('touchend', unlock, true);
    removeEventListener('pointerup', unlock, true);
  };
  addEventListener('touchend', unlock, true);
  addEventListener('pointerup', unlock, true);

  const finite = (value) => Number.isFinite(value) && value > 0 ? value : 0;
  const isVideoLoaded = () => videoReady && startedId === source?.id;
  function position() {
    if (isAudio()) return audio.currentTime || 0;
    // Before the song itself runs, the time is that of an advertisement.
    return source && isVideoLoaded() && wasHeard ? finite(video.getCurrentTime?.()) || source.start || 0 : source?.start || 0;
  }
  function duration() {
    if (isAudio()) return finite(audio.duration);
    return source && isVideoLoaded() && wasHeard ? finite(video.getDuration?.()) : 0;
  }
  function buffered() {
    if (isAudio()) return audio.buffered.length ? audio.buffered.end(audio.buffered.length - 1) : 0;
    return source && isVideoLoaded() ? (video.getVideoLoadedFraction?.() || 0) * duration() : 0;
  }

  const player = {
    load(kind, address, start) {
      generation++;
      clearTimeout(blockedTimer); clearTimeout(cueTimer);
      tell({ type: 'blocked', value: false });
      resumeOnReturn = false;
      if (kind === 'video') {
        if (!audio.paused) audio.pause();
        const isSame = source?.kind === 'video' && source.id === address;
        source = { kind, id: address, start };
        if (isSame && isVideoLoaded()) video.seekTo(start || 0, true);
        if (!isSame) {
          if (videoReady && startedId) video.pauseVideo?.();
          startedId = null; wasHeard = false;
        }
        loadVideo();
      } else {
        if (videoReady && startedId) { video.stopVideo?.(); startedId = null; }
        source = { kind, url: address, start };
        audio.src = address;
        if (start) audio.currentTime = start;
        audio.playbackRate = rate; audio.volume = volume;
        audio.load();
        if (wantsPlay) playAudio();
      }
      setState('ready');
    },
    play() {
      wantsPlay = true;
      if (isAudio()) playAudio(); else loadVideo();
      report();
    },
    pause() {
      wantsPlay = false; resumeOnReturn = false;
      clearTimeout(blockedTimer);
      tell({ type: 'blocked', value: false });
      if (isAudio()) audio.pause(); else if (isVideoLoaded()) video.pauseVideo();
      report();
    },
    seek(seconds) {
      if (isAudio()) audio.currentTime = seconds;
      else if (isVideoLoaded()) video.seekTo(seconds, true);
      else if (source) source.start = seconds;
      if (state === 'completed') state = 'ready';
      report({ position: seconds });
    },
    stop() {
      generation++; wantsPlay = false; resumeOnReturn = false;
      clearTimeout(blockedTimer); clearTimeout(cueTimer);
      if (isAudio()) { audio.pause(); audio.removeAttribute('src'); audio.load(); }
      else if (videoReady && startedId) video.stopVideo();
      startedId = null; source = null; state = 'idle';
      tell({ type: 'blocked', value: false });
      place(0, 0, 0, 0, 0);
    },
    setRate(value) { rate = value; audio.playbackRate = value; if (isVideoLoaded()) video.setPlaybackRate(value); },
    setVolume(value) { volume = value; audio.volume = value; if (videoReady) video.setVolume(Math.round(value * 100)); },
  };

  setInterval(() => {
    if (!wantsPlay || !source || document.hidden && !isAudio()) return;
    if (Date.now() - lastSent > 900) report();
  }, 500);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden || !resumeOnReturn) return;
    resumeOnReturn = false;
    if (source?.kind === 'video') { wantsPlay = true; loadVideo(); report(); }
  });

  // Puts the video where the page left room for it.
  function place(x, y, width, height, radius) {
    if (width < 1) { stage.style.visibility = 'hidden'; stage.style.transform = 'translate(-3000px,0)'; return; }
    stage.style.visibility = 'visible';
    stage.style.transform = `translate(${x}px,${y}px)`;
    stage.style.width = width + 'px';
    stage.style.height = height + 'px';
    stage.style.borderRadius = radius + 'px';
  }

  // ---- Microphone ---------------------------------------------------------
  let recorder = null, chunks = [], recordedAt = 0;
  const closeMicrophone = () => { recorder?.stream.getTracks().forEach((track) => track.stop()); recorder = null; };
  const startRecording = async () => {
    let stream;
    try { stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } }); }
    catch (_) { return false; }
    const type = ['audio/mp4;codecs=mp4a.40.2', 'audio/mp4', 'audio/webm;codecs=opus'].find((t) => MediaRecorder.isTypeSupported(t));
    chunks = [];
    recorder = new MediaRecorder(stream, { mimeType: type, audioBitsPerSecond: 48000 });
    recorder.ondataavailable = (event) => chunks.push(event.data);
    recorder.start();
    recordedAt = performance.now();
    return true;
  };
  const stopRecording = async () => {
    if (!recorder) return null;
    const length = performance.now() - recordedAt;
    const done = new Promise((resolve) => { recorder.onstop = resolve; });
    recorder.stop();
    await done;
    const type = recorder.mimeType;
    closeMicrophone();
    return { bytes: new Uint8Array(await new Blob(chunks, { type }).arrayBuffer()), milliseconds: Math.round(length) };
  };
  const cancelRecording = () => { try { recorder?.stop(); } catch (_) {} closeMicrophone(); };

  // ---- Voice --------------------------------------------------------------
  const Recognition = window.SpeechRecognition || window.webkitSpeechRecognition;
  const listen = (language) => new Promise((resolve, reject) => {
    if (!Recognition) return reject(new Error('unsupported'));
    const recognition = new Recognition();
    let text = '';
    recognition.lang = language || navigator.language;
    recognition.interimResults = true;
    recognition.onresult = (event) => { text = [...event.results].map((r) => r[0].transcript).join(' '); };
    recognition.onerror = (event) => { if (event.error === 'no-speech' || event.error === 'aborted') resolve(''); else reject(new Error(event.error)); };
    recognition.onend = () => resolve(text);
    recognition.start();
    setTimeout(() => { try { recognition.stop(); } catch (_) {} }, 9000);
  });
  const speak = (text, language) => new Promise((resolve) => {
    if (!window.speechSynthesis) return resolve(false);
    const words = new SpeechSynthesisUtterance(text);
    words.lang = language;
    words.onend = () => resolve(true);
    words.onerror = () => resolve(false);
    speechSynthesis.cancel();
    speechSynthesis.speak(words);
    setTimeout(() => resolve(false), 15000);
  });

  // ---- Pictures -----------------------------------------------------------
  // Drawing it again makes it small and leaves out where it was taken.
  const shrink = async (bytes, side) => {
    const address = URL.createObjectURL(new Blob([bytes]));
    try {
      const image = new Image();
      image.src = address;
      await image.decode();
      const scale = Math.min(1, side / Math.max(image.naturalWidth, image.naturalHeight));
      const canvas = document.createElement('canvas');
      canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
      canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
      canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
      const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.82));
      return { bytes: new Uint8Array(await blob.arrayBuffer()), width: canvas.width, height: canvas.height };
    } finally { URL.revokeObjectURL(address); }
  };

  window.dayanWeb = {
    ...player, place, startRecording, stopRecording, cancelRecording, listen, speak, shrink,
    canListen: () => !!Recognition,
    isInstalled: () => standing,
    isApple: () => /iPhone|iPad|iPod/.test(navigator.userAgent) || navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1,
    safeArea: () => {
      const probe = document.createElement('div');
      probe.style.cssText = 'position:fixed;visibility:hidden;padding:env(safe-area-inset-top) 0 env(safe-area-inset-bottom) 0';
      document.body.appendChild(probe);
      const style = getComputedStyle(probe);
      const result = [parseFloat(style.paddingTop) || 0, parseFloat(style.paddingBottom) || 0];
      probe.remove();
      return result;
    },
    onEvent: (callback) => { listener = callback; },
    fileAddress: (bytes, type) => URL.createObjectURL(new Blob([bytes], { type })),
    ready: () => {
      // Back in the address, so that an icon on the Home Screen keeps the code.
      if (/^DAYAN-/i.test(window.dayanStartHash)) history.replaceState(history.state, '', '#' + window.dayanStartHash);
      document.getElementById('dayan-loading')?.classList.add('done'); setTimeout(() => document.getElementById('dayan-loading')?.remove(), 500); },
  };

  document.body.appendChild(stage);
  makeVideo();
  if (!window.YT) loadApi();
  // Keeps what the user saved from being cleared when space runs low.
  navigator.storage?.persist?.().catch(() => {});
})();
