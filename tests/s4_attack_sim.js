import http from 'k6/http';
import { check } from 'k6';

// S4 보안 사고 재현용: 단일 클라이언트에서 예약 API로 비정상 요청 폭주 모의
export const options = {
  vus: 10,
  duration: '15s',
};

export default function () {
  const payload = JSON.stringify({ event_id: 1, student_id: 'bot_sim_user' });
  const params = { headers: { 'Content-Type': 'application/json' } };
  const res = http.post('http://localhost:8080/reserve', payload, params);
  check(res, {
    'allowed (201)': (r) => r.status === 201,
    'blocked (429)': (r) => r.status === 429,
  });
}
