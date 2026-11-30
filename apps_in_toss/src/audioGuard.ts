/**
 * WebAudio AudioContext 감시기.
 * Godot WebAudio 백엔드가 생성하는 모든 AudioContext를 추적해:
 * 1) 앱이 백그라운드/비활성화되면 즉시 suspend() (앱인토스 사운드 검수 필수 요건)
 * 2) 포그라운드 복귀 시 사용자 음소거 상태가 아니면 즉시 resume()
 * 3) 모바일 WebView(iOS Safari 등) 첫 터치 시 AudioContext 자동 잠금 해제
 */

type AnyAudioContext = AudioContext & { _aitTracked?: boolean };

const trackedContexts = new Set<AnyAudioContext>();
let userMuted = false;
let isBackgrounded = false;
let installed = false;

function syncAllContexts(): void {
  const shouldSuspend = userMuted || isBackgrounded;
  for (const ctx of trackedContexts) {
    if (ctx.state === 'closed') {
      trackedContexts.delete(ctx);
      continue;
    }
    try {
      if (shouldSuspend) {
        if (ctx.state === 'running') {
          void ctx.suspend().catch(() => {});
        }
      } else if (ctx.state === 'suspended') {
        void ctx.resume().catch(() => {});
      }
    } catch {
      // ignore AudioContext state errors
    }
  }
}

export function installAudioGuard(): void {
  if (installed) return;
  installed = true;

  const w = window as unknown as {
    AudioContext?: typeof AudioContext;
    webkitAudioContext?: typeof AudioContext;
  };

  const wrapCtor = (OriginalCtor: typeof AudioContext): typeof AudioContext => {
    const Wrapped = function (this: unknown, options?: AudioContextOptions) {
      const instance = new OriginalCtor(options) as AnyAudioContext;
      if (!instance._aitTracked) {
        instance._aitTracked = true;
        trackedContexts.add(instance);
        if (userMuted || isBackgrounded) {
          void instance.suspend().catch(() => {});
        }
      }
      return instance;
    } as unknown as typeof AudioContext;
    Wrapped.prototype = OriginalCtor.prototype;
    Object.setPrototypeOf(Wrapped, OriginalCtor);
    return Wrapped;
  };

  if (typeof w.AudioContext === 'function') {
    w.AudioContext = wrapCtor(w.AudioContext);
  }
  if (typeof w.webkitAudioContext === 'function') {
    w.webkitAudioContext = wrapCtor(w.webkitAudioContext);
  }

  // Unlock AudioContext on first user interaction (iOS WebView policy)
  const unlock = () => {
    if (!userMuted && !isBackgrounded) {
      syncAllContexts();
    }
  };
  window.addEventListener('pointerdown', unlock, { passive: true });
  window.addEventListener('touchstart', unlock, { passive: true });
  window.addEventListener('keydown', unlock, { passive: true });
}

export function setGuardBackgrounded(hidden: boolean): void {
  isBackgrounded = hidden;
  syncAllContexts();
}

export function setGuardUserMuted(muted: boolean): void {
  userMuted = muted;
  syncAllContexts();
}

export function isGuardUserMuted(): boolean {
  return userMuted;
}
