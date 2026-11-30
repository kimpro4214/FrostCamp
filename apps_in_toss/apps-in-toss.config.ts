import { defineConfig } from '@apps-in-toss/web-framework/config';

/**
 * 앱인토스(Apps in Toss) Web Framework v3 설정.
 *
 * 출시 전 체크:
 * - appName: 앱인토스 개발자 콘솔에 등록한 앱 이름(영문 소문자·하이픈)과 일치시키세요.
 * - 게임 미니앱 유형(네비게이션 바 게임 레이아웃 등)은 앱인토스 콘솔의 앱 설정에서 지정합니다.
 */
export default defineConfig({
  appName: 'frost-camp',
  permissions: [],
  navigationBar: {
    withBackButton: false,
    withHomeButton: false,
    withTitle: false,
    transparentBackground: true,
    theme: 'dark',
  },
  webView: {
    allowsInlineMediaPlayback: true,
    bounces: false,
    pullToRefreshEnabled: false,
    overScrollMode: 'never',
    mediaPlaybackRequiresUserAction: false,
    allowsBackForwardNavigationGestures: false,
  },
  webBundleDir: 'dist',
});
