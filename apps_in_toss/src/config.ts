import type { DeviceOrientation } from '@apps-in-toss/web-framework';

export const APP_CONFIG = {
  /** 토스 콘솔의 appName과 맞춰 주세요 */
  appName: 'frost-camp',
  /** 로딩 화면에 표시할 게임 이름 */
  displayTitle: '얼음 위의 작은 상점',
  subtitle: 'FrostCamp',
  /** 게임물 연령 등급 (게임위 심의 또는 스토어 자체등급분류 결과에 맞춰 수정) */
  ageRating: '전체이용가',
  /** 등급분류 번호를 받으면 여기에 입력 (예: "CC-NP-261130-001") */
  ageRatingCode: '',
  /** 기본 화면 방향: 가로형 쿼터뷰 게임 */
  preferredOrientation: 'landscape' as DeviceOrientation,
  /**
   * 토스 게임센터 리더보드 점수 계산 방식:
   * - 'score': 빨리 탈출할수록 높은 점수 (기본값: max(100, 3600 - 초))
   * - 'seconds': 탈출 소요 시간(초)을 그대로 제출 (콘솔에서 오름차순 리더보드 설정 시)
   */
  leaderboardMode: 'score' as 'score' | 'seconds',
  /** 저장소 동기화 대상 키 */
  syncStorageKeys: ['frost_audio', 'records_frost', 'save_b64_frost'] as readonly string[],
};
