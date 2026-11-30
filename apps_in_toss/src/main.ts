import './styles.css';
import { installAudioGuard } from './audioGuard';
import { APP_CONFIG } from './config';
import { initTossBridge } from './tossBridge';

interface GodotManifest {
  executable: string;
  fileSizes: Record<string, number>;
  threads: boolean;
}

interface GodotEngineInstance {
  startGame: (overrides?: {
    canvas?: HTMLCanvasElement;
    onProgress?: (current: number, total: number) => void;
  }) => Promise<void>;
}

interface GodotEngineConstructor {
  new (config: Record<string, unknown>): GodotEngineInstance;
  getMissingFeatures: (opts?: { threads?: boolean }) => string[];
}

declare global {
  interface Window {
    Engine?: GodotEngineConstructor;
  }
}

// Install WebAudio interceptor BEFORE Godot engine script initializes
installAudioGuard();

const splashEl = document.getElementById('splash') as HTMLDivElement;
const progressFillEl = document.getElementById('progress-fill') as HTMLDivElement;
const progressTextEl = document.getElementById('progress-text') as HTMLParagraphElement;
const errorBoxEl = document.getElementById('error-box') as HTMLDivElement;
const errorMsgEl = document.getElementById('error-msg') as HTMLParagraphElement;
const retryBtnEl = document.getElementById('retry-btn') as HTMLButtonElement;
const ratingBadgeEl = document.getElementById('rating-badge') as HTMLDivElement;
const canvasEl = document.getElementById('canvas') as HTMLCanvasElement;

if (ratingBadgeEl) {
  ratingBadgeEl.textContent = APP_CONFIG.ageRatingCode
    ? `${APP_CONFIG.ageRating} · ${APP_CONFIG.ageRatingCode}`
    : APP_CONFIG.ageRating;
}

retryBtnEl?.addEventListener('click', () => {
  window.location.reload();
});

function setProgress(ratio: number, label?: string): void {
  const pct = Math.max(0, Math.min(100, Math.round(ratio * 100)));
  if (progressFillEl) {
    progressFillEl.style.width = `${pct}%`;
  }
  if (progressTextEl) {
    progressTextEl.textContent = label ?? `얼음섬 불러오는 중... ${pct}%`;
  }
}

function showError(message: string): void {
  console.error('[FrostCamp AIT]', message);
  if (progressTextEl) progressTextEl.style.display = 'none';
  if (errorMsgEl) errorMsgEl.textContent = message;
  if (errorBoxEl) errorBoxEl.hidden = false;
}

function hideSplash(): void {
  if (!splashEl || splashEl.dataset.hidden === '1') return;
  splashEl.dataset.hidden = '1';
  splashEl.classList.add('splash--fade');
  setTimeout(() => {
    splashEl.remove();
  }, 320);
}

function loadScript(src: string): Promise<void> {
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = src;
    script.async = true;
    script.onload = () => resolve();
    script.onerror = () => reject(new Error(`엔진 스크립트를 불러오지 못했습니다: ${src}`));
    document.head.appendChild(script);
  });
}

async function boot(): Promise<void> {
  try {
    setProgress(0.04, '토스 환경 연결 중...');
    const bridge = await initTossBridge();
    bridge.onGameReady(() => hideSplash());

    setProgress(0.08, '게임 리소스 확인 중...');
    const manifestResp = await fetch('./game/godot-manifest.json', { cache: 'no-cache' });
    if (!manifestResp.ok) {
      throw new Error('게임 빌드 매니페스트를 찾을 수 없습니다.');
    }
    const manifest = (await manifestResp.json()) as GodotManifest;

    await loadScript(`${manifest.executable}.js`);
    const EngineCtor = window.Engine;
    if (!EngineCtor) {
      throw new Error('Godot WebGL 엔진 초기화에 실패했습니다.');
    }

    const missing = EngineCtor.getMissingFeatures({ threads: Boolean(manifest.threads) });
    if (missing.length > 0) {
      throw new Error(`현재 기기에서 지원하지 않는 웹 기능이 있습니다: ${missing.join(', ')}`);
    }

    const engine = new EngineCtor({
      args: [],
      canvas: canvasEl,
      canvasResizePolicy: 2,
      emscriptenPoolSize: 8,
      ensureCrossOriginIsolationHeaders: false,
      executable: manifest.executable,
      experimentalVK: false,
      fileSizes: manifest.fileSizes,
      focusCanvas: true,
      gdextensionLibs: [],
      godotPoolSize: 4,
    });

    await engine.startGame({
      canvas: canvasEl,
      onProgress: (current: number, total: number) => {
        if (current > 0 && total > 0) {
          const ratio = 0.1 + 0.85 * (current / total);
          setProgress(ratio);
        }
      },
    });

    setProgress(1, '캠프 준비 완료!');
    // Fallback hide in case Godot ready callback fires slightly later
    setTimeout(hideSplash, 250);
  } catch (err) {
    const msg = err instanceof Error ? err.message : '알 수 없는 오류가 발생했습니다.';
    showError(msg);
  }
}

void boot();
