import assert from 'node:assert/strict';
import test from 'node:test';
import { registerAuthRoutes } from './auth-routes.js';

test('registers all authentication endpoints through the auth route module', () => {
  const registered = [];
  const middleware = () => {};
  const app = Object.fromEntries(['get', 'post'].map((method) => [
    method,
    (path, ...handlers) => registered.push({ method: method.toUpperCase(), path, handlers }),
  ]));
  const dependencies = new Proxy({ app }, {
    get(target, key) {
      return target[key] ?? middleware;
    },
  });

  registerAuthRoutes(dependencies);

  assert.deepEqual(
    registered.map(({ method, path }) => `${method} ${path}`),
    [
      'POST /api/auth/register',
      'GET /api/auth/verify-email',
      'POST /api/auth/login',
      'GET /api/auth/me',
      'POST /api/auth/forgot-password',
      'POST /api/auth/reset-password',
      'POST /api/auth/logout',
      'POST /api/auth/change-password',
    ],
  );
  assert.equal(registered.find((route) => route.path === '/api/auth/login').handlers[0], middleware);
});
