import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: 20,
  duration: '45s',
};

export default function () {
  const res = http.get('http://localhost:8080/events');
  check(res, {
    'status is 200': (r) => r.status === 200,
  });
  sleep(0.2);
}
