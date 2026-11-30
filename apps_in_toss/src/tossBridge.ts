import {
  Device,
  Environment,
  Game,
  SafeArea,
  Screen,
  Storage,
  User,
  graniteEvent,
  type HapticFeedbackType,
  type SafeAreaInsets,
} from '@apps-in-toss/web-framework';
import { APP_CONFIG } from './config';
import { setGuardBackgrounded, setGuardUserMuted } from './audioGuard';

type GodotCallback = (...args: unknown[]) => void;

export interface AitGodotBridge {
  isTossEnv: () => boolean;
  hasLeaderboard: () => boolean;
  getAgeRating: () => string;
  getAgeRatingCode: () => string;
  getSafeAreaJson: () => string;
  getInitialStorageJson: () => string;
  registerGodotCallbacks: (
    onVisibility: GodotCallback,
    onSafeArea: GodotCallback,
    onBack: GodotCallback,
    onMute: GodotCallback,
  ) => void;
  setUserMuted: (muted: boolean) => void;
  haptic: (kind: string) => void;
  submitClearTime: (seconds: number) => void;
  openLeaderboard: () => void;
  closeApp: () => void;
  setStorageItem: (key: string, value: string) => void;
  removeStorageItem: (key: string) => void;
  notifyGameReady: () => void;
}

declare global {
  interface Window {
    __AIT_BRIDGE__?: AitGodotBridge;
    ReactNativeWebView?: unknown;
  }
}

const VALID_HAPTICS = new Set<HapticFeedbackType>([
  'tickWeak',
  'tap',
  'tickMedium',
  'softMedium',
  'basicWeak',
  'basicMedium',
  'success',
  'error',
  'wiggle',
  'confetti',
]);

function detectTossEnvironment(): boolean {
  try {
    if (typeof window.ReactNativeWebView !== 'undefined') return true;
    const envName = Environment.environment;
    return envName === 'toss' || envName === 'sandbox';
  } catch {
    return false;
  }
}

function readCssSafeArea(): SafeAreaInsets {
  const probe = document.createElement('div');
  probe.style.cssText = [
    'position:fixed',
    'top:0',
    'left:0',
    'width:0',
    'height:0',
    'visibility:hidden',
    'pointer-events:none',
    'padding-top:env(safe-area-inset-top, 0px)',
    'padding-right:env(safe-area-inset-right, 0px)',
    'padding-bottom:env(safe-area-inset-bottom, 0px)',
    'padding-left:env(safe-area-inset-left, 0px)',
  ].join(';');
  document.body.appendChild(probe);
  const style = getComputedStyle(probe);
  const insets: SafeAreaInsets = {
    top: parseFloat(style.paddingTop) || 0,
    right: parseFloat(style.paddingRight) || 0,
    bottom: parseFloat(style.paddingBottom) || 0,
    left: parseFloat(style.paddingLeft) || 0,
  };
  probe.remove();
  return insets;
}

export async function initTossBridge(): Promise<{
  isToss: boolean;
  storageNamespace: string;
  onGameReady: (cb: () => void) => void;
}> {
  const isToss = detectTossEnvironment();
  let userHash = 'local';
  let currentSafeArea: SafeAreaInsets = { top: 0, right: 0, bottom: 0, left: 0 };
  const initialStorage: Record<string, string> = {};

  let godotOnVisibility: GodotCallback | null = null;
  let godotOnSafeArea: GodotCallback | null = null;
  let godotOnBack: GodotCallback | null = null;
  let godotOnMute: GodotCallback | null = null;
  let readyListener: (() => void) | null = null;
  let hiddenState = document.hidden;

  const updateSafeArea = (insets?: SafeAreaInsets) => {
    const css = readCssSafeArea();
    const next = insets ?? css;
    currentSafeArea = {
      top: Math.max(next.top || 0, css.top || 0),
      right: Math.max(next.right || 0, css.right || 0),
      bottom: Math.max(next.bottom || 0, css.bottom || 0),
      left: Math.max(next.left || 0, css.left || 0),
    };
    const root = document.documentElement;
    root.style.setProperty('--ait-safe-top', `${currentSafeArea.top}px`);
    root.style.setProperty('--ait-safe-right', `${currentSafeArea.right}px`);
    root.style.setProperty('--ait-safe-bottom', `${currentSafeArea.bottom}px`);
    root.style.setProperty('--ait-safe-left', `${currentSafeArea.left}px`);
    try {
      godotOnSafeArea?.();
    } catch {
      // ignore callback error before Godot ready
    }
  };

  // 1. Safe Area initialization & subscription
  if (isToss) {
    try {
      updateSafeArea(SafeArea.get());
    } catch {
      updateSafeArea();
    }
    try {
      SafeArea.subscribe({
        onEvent: (insets) => updateSafeArea(insets),
      });
    } catch {
      // fallback to resize listener below
    }
  } else {
    updateSafeArea();
  }
  window.addEventListener('resize', () => updateSafeArea(), { passive: true });
  window.addEventListener('orientationchange', () => setTimeout(() => updateSafeArea(), 150), {
    passive: true,
  });

  // 2. Toss Game WebView UX setup (no login popup, no forced bottom sheet)
  if (isToss) {
    try {
      await Screen.setIosSwipeBack({ isEnabled: false });
    } catch {
      // ignore if unsupported
    }
    try {
      await Screen.setAwakeMode({ enabled: true });
    } catch {
      // ignore if unsupported
    }
    try {
      if (Screen.setOrientation.isSupported()) {
        await Screen.setOrientation({ type: APP_CONFIG.preferredOrientation });
      }
    } catch {
      // ignore if unsupported
    }
    // Anonymous user key (no login modal)
    try {
      if (User.getAnonymousKey.isSupported()) {
        const res = await User.getAnonymousKey();
        if (res?.hash) {
          userHash = res.hash.slice(0, 16);
        }
      }
    } catch {
      // silently fall back to default namespace
    }
  }

  const storagePrefix = `${APP_CONFIG.appName}:${userHash}:`;

  const readStorage = async (key: string): Promise<string | null> => {
    const fullKey = storagePrefix + key;
    if (isToss) {
      try {
        const val = await Storage.getItem(fullKey);
        if (val !== null) return val;
      } catch {
        // fall back to localStorage
      }
    }
    try {
      return window.localStorage.getItem(fullKey);
    } catch {
      return null;
    }
  };

  const writeStorage = (key: string, value: string): void => {
    const fullKey = storagePrefix + key;
    try {
      window.localStorage.setItem(fullKey, value);
    } catch {
      // ignore quota error
    }
    if (isToss) {
      void Storage.setItem(fullKey, value).catch(() => {});
    }
  };

  const deleteStorage = (key: string): void => {
    const fullKey = storagePrefix + key;
    try {
      window.localStorage.removeItem(fullKey);
    } catch {
      // ignore
    }
    if (isToss) {
      void Storage.removeItem(fullKey).catch(() => {});
    }
  };

  // Preload synced keys so Godot can hydrate synchronously on startup
  await Promise.all(
    APP_CONFIG.syncStorageKeys.map(async (key) => {
      const value = await readStorage(key);
      if (value !== null) {
        initialStorage[key] = value;
      }
    }),
  );

  // 3. Background / Foreground lifecycle -> immediate sound stop & clean resume
  const notifyHidden = (hidden: boolean) => {
    if (hiddenState === hidden) return;
    hiddenState = hidden;
    setGuardBackgrounded(hidden);
    if (isToss) {
      void Screen.setAwakeMode({ enabled: !hidden }).catch(() => {});
    }
    try {
      godotOnVisibility?.(hidden);
    } catch {
      // ignore
    }
  };

  document.addEventListener('visibilitychange', () => {
    notifyHidden(document.hidden);
  });
  window.addEventListener('pagehide', () => {
    notifyHidden(true);
    if (isToss) {
      void Screen.setIosSwipeBack({ isEnabled: true }).catch(() => {});
      void Screen.setAwakeMode({ enabled: false }).catch(() => {});
      if (Screen.setOrientation.isSupported()) {
        void Screen.setOrientation({ type: 'portrait' }).catch(() => {});
      }
    }
  });
  window.addEventListener('pageshow', () => {
    notifyHidden(false);
    if (isToss) {
      void Screen.setIosSwipeBack({ isEnabled: false }).catch(() => {});
      if (Screen.setOrientation.isSupported()) {
        void Screen.setOrientation({ type: APP_CONFIG.preferredOrientation }).catch(() => {});
      }
    }
  });
  window.addEventListener('blur', () => {
    if (isToss) notifyHidden(true);
  });
  window.addEventListener('focus', () => {
    if (!document.hidden) notifyHidden(false);
  });

  // 4. Hardware Back Button & Home Event
  if (isToss) {
    try {
      graniteEvent.addEventListener('backEvent', {
        onEvent: () => {
          if (godotOnBack) {
            godotOnBack();
          } else {
            void closeMiniApp();
          }
        },
        onError: () => {},
      });
      graniteEvent.addEventListener('homeEvent', {
        onEvent: () => {
          notifyHidden(true);
        },
        onError: () => {},
      });
    } catch {
      // ignore outside Toss
    }
  }

  const hasLeaderboard = (() => {
    if (!isToss) return false;
    try {
      return Game.openLeaderboard.isSupported() && Game.setLeaderboardScore.isSupported();
    } catch {
      return false;
    }
  })();

  const closeMiniApp = async () => {
    notifyHidden(true);
    if (isToss) {
      try {
        await Screen.setIosSwipeBack({ isEnabled: true });
      } catch {
        // ignore
      }
      try {
        await Screen.setAwakeMode({ enabled: false });
      } catch {
        // ignore
      }
      try {
        if (Screen.setOrientation.isSupported()) {
          await Screen.setOrientation({ type: 'portrait' });
        }
      } catch {
        // ignore
      }
      try {
        await Screen.close();
      } catch {
        // ignore
      }
    }
  };

  const bridge: AitGodotBridge = {
    isTossEnv: () => isToss,
    hasLeaderboard: () => hasLeaderboard,
    getAgeRating: () => APP_CONFIG.ageRating,
    getAgeRatingCode: () => APP_CONFIG.ageRatingCode,
    getSafeAreaJson: () =>
      JSON.stringify({
        top: currentSafeArea.top,
        right: currentSafeArea.right,
        bottom: currentSafeArea.bottom,
        left: currentSafeArea.left,
        viewportWidth: window.innerWidth || 1,
        viewportHeight: window.innerHeight || 1,
      }),
    getInitialStorageJson: () => JSON.stringify(initialStorage),
    registerGodotCallbacks: (onVisibility, onSafeArea, onBack, onMute) => {
      godotOnVisibility = onVisibility;
      godotOnSafeArea = onSafeArea;
      godotOnBack = onBack;
      godotOnMute = onMute;
      if (hiddenState) {
        try {
          godotOnVisibility(true);
        } catch {
          // ignore
        }
      }
    },
    setUserMuted: (muted: boolean) => {
      setGuardUserMuted(Boolean(muted));
    },
    haptic: (kind: string) => {
      if (!isToss) return;
      const type: HapticFeedbackType = VALID_HAPTICS.has(kind as HapticFeedbackType)
        ? (kind as HapticFeedbackType)
        : 'tap';
      void Device.triggerHaptic({ type }).catch(() => {});
    },
    submitClearTime: (seconds: number) => {
      if (!hasLeaderboard || !Number.isFinite(seconds) || seconds <= 0) return;
      const scoreValue =
        APP_CONFIG.leaderboardMode === 'seconds'
          ? seconds.toFixed(1)
          : String(Math.max(100, Math.round(3600 - seconds)));
      void Game.setLeaderboardScore({ score: scoreValue }).catch(() => {});
    },
    openLeaderboard: () => {
      if (!hasLeaderboard) return;
      void Game.openLeaderboard().catch(() => {});
    },
    closeApp: () => {
      void closeMiniApp();
    },
    setStorageItem: (key: string, value: string) => {
      writeStorage(key, value);
    },
    removeStorageItem: (key: string) => {
      deleteStorage(key);
    },
    notifyGameReady: () => {
      readyListener?.();
    },
  };

  window.__AIT_BRIDGE__ = bridge;
  void godotOnMute;

  return {
    isToss,
    storageNamespace: storagePrefix,
    onGameReady: (cb: () => void) => {
      readyListener = cb;
    },
  };
}
